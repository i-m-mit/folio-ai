import fs from 'node:fs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {header} from './podcast.js';
const run=promisify(execFile);
const rate=24000;
const root='models/kokoro/';
export const neuralVoices={Heart:'af_heart',Michael:'am_michael',Bella:'af_bella',George:'bm_george'};
export const installed=['onnx/model.onnx','tokenizer.json',...Object.values(neuralVoices).map(v=>'voices/'+v+'.bin')].every(f=>fs.existsSync(root+f));

const sentences=new Intl.Segmenter('en',{granularity:'sentence'});
export function phrases(input){
  const text=input.replace(/[’‘]/g,"'").replace(/[“”]/g,'"').replace(/\s+/g,' ')
    .replace(/(?<=\d),(?=\d)/g,'').replace(/(\d+)\.(\d+)/g,(_,a,b)=>a+' point '+[...b].join(' '))
    .replace(/\b(API|SQL|CPU|HTTP|TCP|SSD|DNS|URL|XML|GPU|HTML|PDF|AWS|RPC|UUID|JSON)\b/g,s=>s==='JSON'?'Jason':s.split('').join(' '))
    .replace(/\s*—\s*/g,', ').trim();
  const chunks=[];
  let part='';
  for(const {segment} of sentences.segment(text)){
    let next=segment.trim();
    if(part.length+next.length>230 && part){chunks.push(part);part=''}
    while(next.length>245){
      const cut=next.lastIndexOf(', ',220)+1;
      const end=cut>110?cut:Math.max(100,next.lastIndexOf(' ',220));
      chunks.push(next.slice(0,end).trim());next=next.slice(end).trim();
    }
    part=(part+' '+next).trim();
  }
  if(part) chunks.push(part);
  return chunks;
}

// Keep the punctuation that eSpeak normally removes: it controls intonation.
async function tokens(text,accent,phonemize,vocab){
  const pieces=text.split(/([;:,.!?…"()]+\s*)/);
  const phones=[];
  for(const [i,piece] of pieces.entries()){
    if(!piece) continue;
    if(i%2){phones.push(piece);continue}
    const sounds=await phonemize(piece,accent);
    phones.push(sounds.join(' '));
  }
  const ipa=phones.join('').replace(/ʲ/g,'j').replace(/r/g,'ɹ').replace(/x/g,'k').replace(/ɬ/g,'l').trim();
  return [...ipa].map(ch=>vocab[ch]).filter(n=>n!==undefined);
}

let loaded;
async function load(){
  const {default:ort}=await import('onnxruntime-node');
  const {phonemize}=await import('phonemizer');
  const vocab=JSON.parse(fs.readFileSync(root+'tokenizer.json')).model.vocab;
  const session=await ort.InferenceSession.create(root+'onnx/model.onnx',{
    intraOpNumThreads:4,interOpNumThreads:1,enableCpuMemArena:false
  });
  const styles=new Map();
  return async function* speak(text,name,speed){
    const voice=neuralVoices[name];
    if(!voice) throw Error('Unknown neural voice.');
    const ids=await tokens(text,voice[0]==='b'?'en':'en-us',phonemize,vocab);
    if(!ids.length)return;
    if(ids.length>485){
      // Long acronyms and strings of digits can expand far beyond the text length.
      const mid=Math.floor(text.length/2);
      if(!mid) throw Error('Speech input is too long.');
      const pivot=text.lastIndexOf(' ',mid);
      const cut=pivot>mid/2?pivot:mid;
      yield* speak(text.slice(0,cut),name,speed);
      yield* speak(text.slice(cut).trim(),name,speed);
      return;
    }
    if(!styles.has(voice)){
      const file=fs.readFileSync(root+'voices/'+voice+'.bin');
      styles.set(voice,new Float32Array(file.buffer,file.byteOffset,file.length/4));
    }
    const style=styles.get(voice).subarray(ids.length*256,(ids.length+1)*256);
    const result=await session.run({
      input_ids:new ort.Tensor('int64',BigInt64Array.from([0,...ids,0],BigInt),[1,ids.length+2]),
      style:new ort.Tensor('float32',style,[1,256]),
      speed:new ort.Tensor('float32',Float32Array.of(speed),[1])
    });
    yield result.waveform.data;
  };
}

// Match loudness gently across voices and retain a short breath at both ends.
export function shape(samples){
  let first=0,last=samples.length-1;
  while(first<last && Math.abs(samples[first])<.004)first++;
  while(last>first && Math.abs(samples[last])<.004)last--;
  if(last-first<1200) throw Error('Natural voice returned no usable speech.');
  const data=samples.subarray(Math.max(0,first-720),last+1920);
  let energy=0,peak=0;
  for(const v of data){energy+=v*v;peak=Math.max(peak,Math.abs(v))}
  const gain=Math.min(2.5,.095/Math.sqrt(energy/data.length),.96/peak);
  const out=Buffer.alloc(data.length*2);
  for(let i=0;i<data.length;i++){
    const fade=Math.min(1,i/96,(data.length-1-i)/144);
    out.writeInt16LE(Math.round(data[i]*gain*fade*32767),2*i);
  }
  return out;
}

export async function renderNatural(chapter,voices,base,progress=()=>{}){
  const speak=await (loaded ||= load());
  const exchanges=chapter.dialogue||[{lines:[chapter.script]}];
  const starts=[];
  let bytes=0,done=0;
  const wav=base+'.render.wav',file=base+'.render.m4a';
  const fd=fs.openSync(wav,'w');
  function append(buffer){fs.writeFileSync(fd,buffer);bytes+=buffer.length}
  try{
    fs.writeFileSync(fd,header(0,rate));
    for(const exchange of exchanges){
      starts.push(bytes/(2*rate));
      for(const [i,line] of exchange.lines.entries()){
        const voice=voices[i%voices.length];
        const chunks=phrases(line);
        for(const [k,chunk] of chunks.entries()){
          const speed=voices.length===1?.99:i%2===0?1.02:.98;
          for await(const data of speak(chunk,voice,speed)) append(shape(data));
          const end=k===chunks.length-1;
          const silence=!end?(/[.!?]$/.test(chunk)?190:90):i===exchange.lines.length-1?480:/\?$/.test(chunk)?225:175;
          append(Buffer.alloc(2*rate*silence/1000));
        }
        progress(++done);
      }
    }
    fs.writeSync(fd,header(bytes,rate),0,44,0);
    await run('/usr/bin/afconvert',['-f','m4af','-d','aac','-b','64000',wav,file],{timeout:300000});
    fs.renameSync(file,base+'.m4a');
    return {seconds:bytes/(2*rate),starts};
  }finally{
    fs.closeSync(fd);
    fs.rmSync(wav,{force:true});fs.rmSync(file,{force:true});
  }
}

export async function narrateNatural(chapter,voices,base){
  const {fork}=await import('node:child_process');
  const audio=await new Promise((resolve,reject)=>{
    const worker=fork(new URL('./voice-worker.js',import.meta.url),[],{stdio:['ignore','ignore','ignore','ipc'],execArgv:[]});
    worker.on('error',reject);
    worker.on('exit',()=>reject(Error('Natural voice rendering stopped. Retry the episode.')));
    worker.on('message',msg=>{
      if(msg.turn) chapter.recorded=msg.turn;
      if(msg.audio) resolve(msg.audio);
      if(msg.error) reject(Error('Natural voices: '+msg.error));
    });
    worker.send({chapter:{dialogue:chapter.dialogue,script:chapter.script},voices,base});
  });
  chapter.dialogue?.forEach((topic,i)=>topic.start=audio.starts[i]);
  chapter.seconds=audio.seconds;
  delete chapter.recorded;
}
