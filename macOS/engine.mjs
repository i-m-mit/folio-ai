// One private task per process. No HTTP, no listening socket, no user-installed runtime.
import fs from 'node:fs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {createHash} from 'node:crypto';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {parseBook,pdfSections} from './books.js';
import {lessonParts,estimate} from './dist/plan.js';
import {workingLabel} from './dist/progress.js';
import {buildLesson} from './lessons.js';
import {recordPodcast,writePodcast} from './podcast.js';
import {questionBank,quizSize,drawQuestions,applyComprehension} from './dist/quiz.js';

const [action,models,job] = process.argv.slice(2);
const read = path => JSON.parse(fs.readFileSync(path,'utf8'));
function save(path,data) {
  fs.writeFileSync(path+'.tmp',JSON.stringify(data));
  fs.renameSync(path+'.tmp',path);
}
const progress = text => fs.writeFileSync('progress',text);
const run = promisify(execFile);
const parent = process.ppid;
// A quit or crash must not let an orphan start another paid section.
function checkParent() { if(process.ppid!==parent) process.exit(1); }
setInterval(checkParent,500).unref();

async function generate(request) {
  const {mode,depth,voice,host,duo,natural,model}=request.options;
  const path=job+'/state.json';
  const c=fs.existsSync(path)?read(path):request.chapter;
  const checkpoint=()=>{checkParent();save(path,c)};
  const voices=duo?[host,voice]:[voice];
  const config={format:duo?'duo':'solo',engine:natural?'natural':'system',revoice:!!request.chapter.dialogue};
  const report=()=>progress(workingLabel(config,c));
  const timer=setInterval(report,400);
  try {
    if(!c.script) {
      if(mode==='ai') {
        const key=fs.readFileSync(0,'utf8').trim();
        if(!key) throw Error('Add an OpenAI key in Settings to continue.');
        process.env.OPENAI_API_KEY=key;
        process.env.FOLIO_MODEL=model;
      }
      report();
      c.script=await buildLesson(c,mode,depth,checkpoint);
      delete process.env.OPENAI_API_KEY;
      delete c.text;
      checkpoint();
    }
    if(duo && !config.revoice) {
      report();
      await writePodcast(c,checkpoint);
    }
    report();
    if(natural) {
      const {installed,renderNatural}=await import('./neural.js');
      if(!installed) throw Error('Install natural voices in Settings, then retry.');
      const info=await renderNatural(c,voices,'episode',turn=>{c.recorded=turn});
      c.dialogue?.forEach((topic,i)=>topic.start=info.starts[i]);
    } else if(duo) {
      await recordPodcast(c,voices,'episode');
    } else {
      fs.writeFileSync('speech.txt',c.script.replace(/\[\[|\]\]|\0/g,''));
      await run('/usr/bin/say',['-v',voice,'-r','158','-o','episode.aiff','-f','speech.txt'],
        {timeout:Math.max(120000,c.script.length*12)});
      await run('/usr/bin/afconvert',['-f','m4af','-d','aac','-b','64000','episode.aiff','episode.m4a'],{timeout:300000});
    }
    return {script:c.script,dialogue:c.dialogue,notes:c.notes,fallbacks:c.fallbacks};
  } finally { clearInterval(timer) }
}

async function quiz({script,device,previous,single}) {
  const bank=questionBank(script);
  let questions=drawQuestions(bank,previous,single?1:quizSize(bank));
  if(!questions.length && !single) questions=drawQuestions(bank,[],quizSize(bank));
  if(!questions.length) throw Error('Not enough distinct passages for another question.');
  if(device) {
    try {
      const task=run('./teacher',['--quiz'],{timeout:60000});
      task.child.stdin.on('error',()=>{});
      task.child.stdin.end(JSON.stringify(questions.map(q=>q.quote)));
      return applyComprehension(questions,JSON.parse((await task).stdout),previous);
    } catch { /* Keep the local recall questions. */ }
  }
  return questions;
}

async function install({folder}) {
  const manifest=read(new URL('./voice-files.json',import.meta.url));
  const revision='1939ad2a8e416c0acfeecc08a694d14ef25f2231';
  const base='https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/'+revision;
  const target=models+'/kokoro';
  const staging=target+'.installing';
  fs.mkdirSync(staging+'/onnx',{recursive:true});
  fs.mkdirSync(staging+'/voices',{recursive:true});
  let count=0;
  for(const [name,hash] of Object.entries(manifest)) {
    progress((folder?'Importing':'Downloading')+' voices · '+(++count)+' of '+Object.keys(manifest).length);
    const file=staging+'/'+name;
    if(folder) fs.copyFileSync(folder+'/'+name,file);
    else {
      const response=await fetch(base+'/'+name,{signal:AbortSignal.timeout(900000)});
      if(!response.ok) throw Error('Voice download failed ('+response.status+'). Try again.');
      await pipeline(Readable.fromWeb(response.body),fs.createWriteStream(file));
    }
    const digest=createHash('sha256');
    for await(const chunk of fs.createReadStream(file)) digest.update(chunk);
    if(digest.digest('hex')!==hash) throw Error('Voice verification failed for '+name+'.');
  }
  if(fs.existsSync(target)) throw Error('Remove the existing voice pack first.');
  fs.renameSync(staging,target);
  return true;
}

async function main(input) {
  if(action==='pdf') {
    const {title,pages,outline}=input;
    const chapters=await pdfSections({numPages:pages.length,getOutline:()=>outline},pages,title);
    if(!chapters.length) throw Error('No readable text found. Scanned PDFs need OCR first.');
    if(chapters.length>500) throw Error('Split this PDF into smaller files.');
    return {title,chapters};
  }
  if(action==='import') return parseBook(fs.readFileSync(input.path),input.path);
  if(action==='plan') {
    let minutes=0, sections=0;
    for(const chapter of input.chapters) {
      const parts=lessonParts(chapter.text,input.depth,input.mode);
      sections+=parts.length;
      minutes+=estimate(parts,input.mode,input.depth);
    }
    return {sections,minutes};
  }
  if(action==='install') return install(input);
  if(action==='quiz') return quiz(input);
  if(action==='generate') return generate(input);
  throw Error('Unknown studio task.');
}
try {
  save('result.json',await main(read('input.json')));
} catch(error) {
  fs.writeFileSync('error',String(error.message).slice(0,450));
  process.exitCode=1;
}
