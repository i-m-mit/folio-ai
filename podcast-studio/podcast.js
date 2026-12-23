import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import fs from 'node:fs';
const run=promisify(execFile);

// New lessons retain their original section boundaries. Older Folio Deep Dives
// used four paragraphs per section and six for the closing knowledge check.
export function transcriptParts(c){
  if(c.notes?.length) return c.notes.flatMap(splitLongNote);
  const paragraphs=c.script.trim().split(/\n\s*\n/);
  if(c.total>1 && paragraphs[0]===c.title+'.' && paragraphs.length===1+4*(c.total-1)+6){
    return Array.from({length:c.total},(_,i)=>paragraphs.slice(1+i*4,i===c.total-1?undefined:5+i*4).join('\n\n'));
  }
  // Keep every paragraph, even for imported or irregularly formatted transcripts.
  const parts=[];
  for(const paragraph of paragraphs){
    const previous=parts.at(-1);
    if(previous && previous.length+paragraph.length<2100) parts[parts.length-1]+='\n\n'+paragraph;
    else parts.push(...splitLongNote(paragraph));
  }
  return parts;
}

function splitLongNote(note){
  const result=[];
  while(note.length>3500){
    const cut=Math.max(note.lastIndexOf('. ',3400)+1,note.lastIndexOf('\n',3400));
    const boundary=cut>1700?cut:3400;
    result.push(note.slice(0,boundary).trim());
    note=note.slice(boundary).trim();
  }
  if(note) result.push(note);
  return result;
}

// A small model can accidentally paste a whole lesson into a single turn.
// For a run-on answer keep its relevant source paragraph, not a truncated sentence.
export function polish(lines,source){
  const paragraphs=source.split(/\n\s*\n/);
  const seen=new Set();
  return lines.map((line,i)=>{
    if(paragraphs.length>=4 && line.split(/\s+/).length>125 && [1,2,5].includes(i)){
      line=paragraphs[i===1?1:i===2?2:paragraphs.length-1];
    }
    line=line.replace(/\s+,$/,'').replace(/^(?:The (?:passage|text|lesson) (?:says|shows|explains) (?:that )?)/i,'');
    const sentences=line.split(/(?<=[.!?])\s+/);
    const fresh=sentences.filter(s=>{
      const key=s.toLowerCase();
      if(s.length>35 && seen.has(key)) return false;
      seen.add(key);return true;
    });
    return fresh.join(' ')||line;
  });
}

function writeExchange({title,source,previous,opening,first,last}){
  const args=[];
  if(first) args.push('--first');
  if(last) args.push('--last');
  return new Promise((resolve,reject)=>{
    const child=execFile('./dialogue',args,{timeout:180000},(error,out)=>{
      // The Swift writer reserves exit 2 for a declined passage.
      if(error?.code===2) return resolve(null);
      if(error) return reject(Error('The on-device scriptwriter could not finish this topic. Retry to continue.'));
      try{
        const lines=JSON.parse(out).map(s=>s.replace(/^(?:host|expert|speaker [12])\s*:\s*/i,'').replace(/\s+/g,' ').trim());
        if(lines.length!==7 || lines.some(s=>!s)) throw Error();
        resolve({topic:lines[0],lines:polish(lines.slice(1),source)});
      }catch{reject(Error('The scriptwriter returned an incomplete exchange. Retry this episode.'))}
    });
    child.stdin.on('error',()=>{});
    const notes=source.split(/\n\s*\n/);
    const currentMaterial=notes.length===4?
      {problem:notes[0],mechanism:notes[1],example:notes[2],tradeoff:notes[3]}:source;
    child.stdin.end(JSON.stringify({title,previous,opening,currentMaterial}));
  });
}

export async function writePodcast(c,save,writer=writeExchange){
  const parts=transcriptParts(c);
  c.dialogue ||= [];
  c.topics=parts.length;
  for(let i=c.dialogue.length;i<parts.length;i++){
    const prior=c.dialogue.at(-1);
    const context={title:c.title,previous:prior?.transcript?undefined:prior?.lines.at(-1)?.slice(-450),
      opening:i===parts.length-1&&!c.dialogue[0]?.transcript?c.dialogue[0]?.lines[0]:undefined,first:i===0,last:i===parts.length-1};
    let result;
    try{result=await writer({...context,source:parts[i]})}
    catch(error){
      if(writer!==writeExchange) throw error;
      // Retry without the optional continuity context before surfacing an error.
      result=await writer({...context,previous:undefined,opening:undefined,source:parts[i]});
    }
    // Keep the original wording and the one-checkpoint-per-topic mapping.
    if(result===null){
      result={topic:'Transcript reading · Topic '+(i+1),transcript:true,
        lines:[prior?.transcript?'Continuing with the original lesson.':'Let’s hear this part of the original lesson.',parts[i]]};
    }
    c.dialogue.push(result);
    save();
  }
  return c.dialogue;
}

export function pcm(wav){
  if(wav.toString('ascii',0,4)!=='RIFF'||wav.toString('ascii',8,12)!=='WAVE') throw Error('Invalid voice recording.');
  let valid=false;
  for(let off=12;off+8<=wav.length;){
    const tag=wav.toString('ascii',off,off+4),size=wav.readUInt32LE(off+4);
    off+=8;
    if(tag==='fmt ') valid=wav.readUInt16LE(off)===1 && wav.readUInt16LE(off+2)===1 && wav.readUInt32LE(off+4)===22050 && wav.readUInt16LE(off+14)===16;
    if(tag==='data' && valid && size && off+size<=wav.length) return wav.subarray(off,off+size);
    off+=size+(size%2);
  }
  throw Error('No compatible speech audio.');
}
export function header(bytes,rate=22050){
  const h=Buffer.alloc(44);
  h.write('RIFF');h.writeUInt32LE(bytes+36,4);h.write('WAVEfmt ',8);
  h.writeUInt32LE(16,16);h.writeUInt16LE(1,20);h.writeUInt16LE(1,22);
  h.writeUInt32LE(rate,24);h.writeUInt32LE(rate*2,28);h.writeUInt16LE(2,32);h.writeUInt16LE(16,34);
  h.write('data',36);h.writeUInt32LE(bytes,40);
  return h;
}
export async function recordPodcast(c,voices,base){
  const wav=base+'.wav',clip=base+'-turn.wav',txt=base+'-turn.txt';
  const fd=fs.openSync(wav,'w');
  let bytes=0;
  function append(data){fs.writeFileSync(fd,data);bytes+=data.length}
  try{
    fs.writeFileSync(fd,header(0));
    c.recorded=0;
    for(const exchange of c.dialogue){
      exchange.start=bytes/44100;
      for(const [i,line] of exchange.lines.entries()){
        fs.writeFileSync(txt,line.replace(/\[\[|\]\]|\0/g,''));
        await run('/usr/bin/say',['-v',voices[i%2],'-r',i%2?'158':'168','-o',clip,'--data-format=LEI16@22050','-f',txt],{timeout:90000});
        append(pcm(fs.readFileSync(clip)));
        fs.unlinkSync(clip);
        append(Buffer.alloc(i===exchange.lines.length-1?18522:7056));
        c.recorded++;
      }
    }
    fs.writeSync(fd,header(bytes),0,44,0);
    await run('/usr/bin/afconvert',['-f','m4af','-d','aac','-b','64000',wav,base+'.m4a'],{timeout:300000});
    delete c.recorded;
  }finally{
    fs.closeSync(fd);
    for(const file of [wav,clip,txt]) fs.rmSync(file,{force:true});
  }
}
