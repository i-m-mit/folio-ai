import express from 'express';
import fs from 'node:fs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {parseBook} from './books.js';
import {buildLesson} from './lessons.js';
import {chapterProgress} from './dist/progress.js';
import {writePodcast,recordPodcast} from './podcast.js';
import {podcastEdition,naturalEdition,copyRecordingInput} from './edition.js';
import {installed,neuralVoices,narrateNatural} from './neural.js';
import samples from './samples.js';

process.chdir(fileURLToPath(new URL('.',import.meta.url)));
const run=promisify(execFile);
const app=express(), port=Number(process.env.PORT||3478);
const voices=['Samantha','Daniel','Karen','Rishi'];
const storage='library';
let device=false;
try {
  if(!fs.existsSync('teacher') || fs.statSync('teacher').mtimeMs < fs.statSync('teacher.swift').mtimeMs)
    await run('/usr/bin/swiftc',['-parse-as-library','teacher.swift','-o','teacher'],{timeout:90000});
  await run('./teacher',['--check'],{timeout:15000});
  device=true;
} catch { console.log('On-device AI unavailable. Local highlights are still available.') }
let studio=false;
if(device) try{
  if(!fs.existsSync('dialogue') || fs.statSync('dialogue').mtimeMs < fs.statSync('dialogue.swift').mtimeMs)
    await run('/usr/bin/swiftc',['-parse-as-library','dialogue.swift','-o','dialogue'],{timeout:90000});
  studio=true;
}catch{console.log('Two-host writing unavailable.')}
fs.mkdirSync(storage,{recursive:true,mode:0o700});
const books=new Map();
const folder=b=>storage+'/'+b.id;
function save(b){
  const file=folder(b)+'/book.json';
  fs.writeFileSync(file+'.tmp',JSON.stringify(b));
  fs.renameSync(file+'.tmp',file);
}
for(const id of fs.readdirSync(storage)){
  const file=storage+'/'+id+'/book.json';
  if(!fs.existsSync(file)) continue;
  const b=JSON.parse(fs.readFileSync(file));
  // Never resume a paid request without user action.
  for(const c of b.chapters) if(['queued','working'].includes(c.status) && b.mode==='ai' && !c.script && !b.source){
    c.status='failed';c.error='Generation interrupted. Retry to resume.';
  }
  books.set(id,b);
}
const waiting=[];
let busy=false;
async function narrate(script,voice,base){
  const tmp=base+'.txt', raw=base+'.aiff';
  try{
    fs.writeFileSync(tmp,script.replace(/\[\[|\]\]/g,'').replaceAll('\0',''));
    await run('/usr/bin/say',['-v',voice,'-r','158','-o',raw,'-f',tmp],{timeout:Math.max(120000,script.length*12)});
    if(fs.statSync(raw).size<5000) throw Error('No speech generated.');
    await run('/usr/bin/afconvert',['-f','m4af','-d','aac','-b','64000',raw,base+'.m4a'],{timeout:Math.max(60000,script.length*3)});
  }catch{throw Error('Speech failed. Check that the selected macOS voice is installed.')}
  finally{for(const file of [tmp,raw]) fs.rmSync(file,{force:true})}
}
async function processQueue(){
  if(busy) return;
  busy=true;
  while(waiting.length){
    const [b,i]=waiting.shift();
    const c=b.chapters[i];
    if(!books.has(b.id) || c.status!=='queued') continue;
    c.status='working';
    try{
      c.script ||= await buildLesson(c,b.mode,b.depth,()=>save(b));
      save(b);
      if(b.format==='duo' && !b.revoice) await writePodcast(c,()=>save(b));
      if(b.engine==='natural'){
        if(!installed) throw Error('Install natural voices using npm run voices and restart Folio.');
        await narrateNatural(c,b.format==='duo'?[b.host,b.voice]:[b.voice],folder(b)+'/'+i);
      }else if(b.format==='duo') await recordPodcast(c,[b.host,b.voice],folder(b)+'/'+i);
      else await narrate(c.script,b.voice,folder(b)+'/'+i);
      const info=await run('/usr/bin/afinfo',[folder(b)+'/'+i+'.m4a']).catch(()=>null);
      c.seconds=Number(/estimated duration: ([\d.]+)/.exec(info?.stdout)?.[1])||c.seconds;
      c.status='ready';
      delete c.text;
    }catch(e){c.status='failed';c.error=e.message}
    save(b);
    for(const edition of books.values()){
      if(edition.source===b.id && edition.chapters[i]?.status==='waiting'){
        queue(edition,i,true);
        save(edition);
      }
    }
  }
  busy=false;
}
function queue(b,i,priority=false){
  const c=b.chapters[i];
  delete c.error;
  if(b.source && !c.script){
    const source=books.get(b.source)?.chapters[i];
    if(b.revoice && copyRecordingInput(c,source)){
      // Audio-only edition: the dialog and the original timestamps stay independent.
    }else if(!b.revoice && source?.script){
      c.script=source.script;
      c.total=source.total;
      c.notes=source.notes;
    }else if(!source || source.status==='failed'){
      c.status='failed';c.error='Finish the original lesson first, then retry this conversation.';
      return;
    }else{c.status='waiting';return}
  }
  c.status='queued';
  if(priority) waiting.unshift([b,i]);else waiting.push([b,i]);
}
for(const b of books.values()) b.chapters.forEach((c,i)=>{
  if(['working','queued','waiting'].includes(c.status)) queue(b,i);
});
waiting.sort(([a,i],[b,j])=>i-j);

app.use((req,res,next)=>{
  const host=req.get('host');
  if(!['localhost:'+port,'127.0.0.1:'+port].includes(host) ||
    (req.get('origin') && req.get('origin')!=='http://'+host) ||
    (req.method!=='GET' && req.method!=='HEAD' && req.get('x-folio')!=='1')) return res.sendStatus(403);
  res.set('Content-Security-Policy',"default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; object-src 'none'");
  next();
});
app.use(express.static('dist'));
for(const font of ['dm-sans','fraunces']) app.use('/fonts',express.static('node_modules/@fontsource/'+font+'/files'));
app.use('/icons',express.static('node_modules/lucide-static/icons'));
app.get('/api/library',(req,res)=>res.json({device,studio,deviceQuiz:device,natural:installed,ai:!!process.env.OPENAI_API_KEY,books:[...books.values()].filter(b=>!b.sample).sort((a,b)=>b.created-a.created).map(b=>({
  id:b.id,title:b.title,source:b.source,format:b.format,revoice:b.revoice,created:b.created,count:b.chapters.length,ready:b.chapters.filter(c=>c.status==='ready').length
})),samples:samples.map(({title,author})=>({title,author}))}));
app.post('/api/parse',express.raw({type:'application/octet-stream',limit:'50mb'}),async(req,res)=>{
  if(!req.body?.length) return res.status(400).json({error:'Choose a non-empty file.'});
  try{res.json(await parseBook(req.body,String(req.query.name)))}
  catch(e){res.status(400).json({error:'Could not read book. '+e.message.slice(0,180)})}
});
app.use(express.json({limit:'32mb'}));
app.post('/api/books',(req,res)=>{
  const {title,voice,depth,mode,chapters,format='solo',host,engine='system'}=req.body||{};
  const available=engine==='system'?voices:engine==='natural'&&installed?Object.keys(neuralVoices):[];
  const valid=s=>typeof s==='string' && s.trim() && s.length<=240;
  if(!['solo','duo'].includes(format)||(format==='duo' && (!studio||!available.includes(host)||host===voice))||!valid(title)||!available.includes(voice)||!['brief','deep'].includes(depth)||!['local','ai','device'].includes(mode)||(mode==='device'&&!device)||
    (mode==='ai' && !process.env.OPENAI_API_KEY)|| !Array.isArray(chapters)||!chapters.length||chapters.length>500||
    chapters.some(c=>!valid(c?.title)||typeof c.text!=='string'||!c.text.trim())||chapters.reduce((n,c)=>n+c.text.length,0)>5000000)
    return res.status(400).json({error:'Check the title, chapter names and text. Maximum 500 chapters and 5 million characters.'});
  const b={id:randomUUID(),created:Date.now(),title,voice,depth,mode,format,engine,host:format==='duo'?host:undefined,chapters:chapters.map(({title,text})=>({title,text}))};
  fs.mkdirSync(folder(b));books.set(b.id,b);
  b.chapters.forEach((c,i)=>queue(b,i));save(b);res.json({id:b.id});processQueue();
});
app.use('/api/books/:id',(req,res,next)=>{
  req.book=books.get(req.params.id);
  if(!req.book) return res.status(404).json({error:'Podcast not found.'});
  next();
});
function createEdition(b,res){
  fs.mkdirSync(folder(b));books.set(b.id,b);
  for(let i=b.chapters.length-1;i>=0;i--) queue(b,i,true);
  save(b);res.json({id:b.id});processQueue();
}
app.post('/api/books/:id/natural',(req,res)=>{
  const original=req.book;
  const {host,voice}=req.body||{};
  const valid=name=>Object.hasOwn(neuralVoices,name);
  if(!installed||original.engine==='natural'||!valid(voice)||(original.format==='duo'&&(!valid(host)||voice===host)))
    return res.status(400).json({error:'Choose distinct natural voices.'});
  const existing=[...books.values()].find(b=>b.source===original.id&&b.revoice&&b.voice===voice&&b.host===(original.format==='duo'?host:undefined));
  if(existing) return res.json({id:existing.id});
  createEdition(naturalEdition(original,host,voice),res);
});
app.post('/api/books/:id/conversation',(req,res)=>{
  const original=req.book;
  if(!studio || original.format==='duo') return res.status(400).json({error:'On-device scriptwriting is unavailable.'});
  const existing=[...books.values()].find(b=>b.source===original.id&&!b.revoice);
  if(existing) return res.json({id:existing.id});
  const b=podcastEdition(original,original.voice==='Samantha'?'Daniel':'Samantha');
  if(original.engine==='natural'){
    b.engine='natural';b.host=b.voice==='Heart'?'Michael':'Heart';
  }
  createEdition(b,res);
});
app.get('/api/books/:id',(req,res)=>{
  const b=req.book;
  if(req.query.progress==='1'){
    const {id,source,format,engine,revoice}=b;
    return res.json({id,source,format,engine,revoice,chapters:b.chapters.map(chapterProgress)});
  }
  res.json({...b,chapters:b.chapters.map(({text,segments,notes,...rest})=>rest)});
});
app.post('/api/books/:id/:index/quiz',async(req,res)=>{
  const i=Number(req.params.index);
  const script=Number.isInteger(i)&&req.book.chapters[i]?.script;
  if(!device||!script)return res.status(409).json({error:'On-device quiz unavailable.'});
  const excerpts=req.body?.excerpts;
  const lesson=script.replace(/\s+/g,' ');
  if(!Array.isArray(excerpts)||!excerpts.length||excerpts.length>5||
    excerpts.some(s=>typeof s!=='string'||!s.trim()||s.length>320||!lesson.includes(s)))
    return res.status(400).json({error:'Choose up to five excerpts from this lesson.'});
  const job=run('./teacher',['--quiz'],{timeout:60000});
  res.on('close',()=>{if(!res.writableEnded) job.child.kill()});
  job.child.stdin.on('error',()=>{});
  job.child.stdin.end(JSON.stringify(excerpts));
  try{res.json(JSON.parse((await job).stdout))}
  catch{res.json([])} // The player retains its local recall questions.
});
// Some embedded browsers lack AAC support. Decode only the episode they play,
// reusing the WAV across range requests and removing it after inactivity.
const previews=new Map();
async function preview(base){
  const file=base+'-preview.wav';
  let job=previews.get(file);
  if(!job){
    job={ready:run('/usr/bin/afconvert',['-f','WAVE','-d','LEI16',base+'.m4a',file],{timeout:90000})};
    previews.set(file,job);
  }
  clearTimeout(job.cleanup);
  try{await job.ready}
  finally{
    clearTimeout(job.cleanup);
    job.cleanup=setTimeout(()=>{
      previews.delete(file);fs.rmSync(file,{force:true});
    },600000).unref();
  }
  return file;
}
app.get('/api/books/:id/:index/audio',async(req,res)=>{
  const i=Number(req.params.index);
  if(!Number.isInteger(i)||req.book.chapters[i]?.status!=='ready') return res.sendStatus(404);
  const base=folder(req.book)+'/'+i;
  res.sendFile(req.query.format==='wav'?await preview(base):base+'.m4a',{root:process.cwd()});
});
app.post('/api/books/:id/:index/retry',(req,res)=>{
  const b=req.book,i=Number(req.params.index);
  if(!Number.isInteger(i)||b.chapters[i]?.status!=='failed') return res.sendStatus(409);
  queue(b,i);save(b);res.json({ok:true});processQueue();
});
app.post('/api/books/:id/stop',(req,res)=>{
  const b=req.book;
  for(const c of b.chapters) if(['queued','waiting'].includes(c.status)){
    c.status='failed';c.error='Stopped before generation.';
  }
  for(const other of books.values()) if(other.source===b.id){
    other.chapters.forEach((c,i)=>{if(c.status==='waiting' && b.chapters[i].status==='failed') queue(other,i)});
    save(other);
  }
  save(b);res.json({ok:true});
});
app.delete('/api/books/:id',(req,res)=>{
  const b=req.book;
  if(b.sample||b.chapters.some(c=>c.status==='working')) return res.status(409).json({error:'Wait until the current episode finishes.'});
  if([...books.values()].some(other=>other.source===b.id && other.chapters.some(c=>!c.script)))
    return res.status(409).json({error:'A two-host edition still needs these lessons. Finish or remove that edition first.'});
  fs.rmSync(folder(b),{recursive:true});books.delete(b.id);res.json({ok:true});
});
app.use((err,req,res,next)=>res.status(err.status||500).json({error:err.status===413?'File is too large.':'Request failed. Please check the file and try again.'}));
samples.forEach((s,i)=>{
  const id='sample-'+i;
  if(books.get(id)?.chapters[0].status==='ready' && fs.existsSync(storage+'/'+id+'/0.m4a')) return;
  const b={id,sample:true,title:s.title,voice:voices[i],chapters:[{title:s.chapter,script:s.script}]};
  books.set(id,b);fs.mkdirSync(folder(b),{recursive:true});queue(b,0);
});
app.listen(port,'127.0.0.1',()=>{console.log('Folio: http://127.0.0.1:'+port);processQueue()});
