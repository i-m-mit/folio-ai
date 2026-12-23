import {randomUUID} from 'node:crypto';

export function podcastEdition(original,host){
  const chapters=original.chapters.map(c=>{
    const chapter={title:c.title,total:c.total};
    if(c.script) return {...chapter,script:c.script,notes:c.notes,status:'queued'};
    return {...chapter,status:'waiting'};
  });
  return {id:randomUUID(),created:Date.now(),source:original.id,format:'duo',
    title:original.title.slice(0,215)+' · Two hosts',voice:original.voice,host,
    depth:original.depth,mode:original.mode,chapters};
}

// Reuse the final spoken text, never generate a second script or send it to a model.
export function copyRecordingInput(target,source){
  if(source?.status!=='ready'||!source.script) return false;
  target.script=source.script;
  if(source.dialogue) target.dialogue=source.dialogue.map(({topic,lines,transcript})=>({topic,lines:[...lines],...(transcript?{transcript:true}:{})}));
  target.total=source.total;
  target.topics=source.topics;
  return true;
}

export function naturalEdition(original,host,voice){
  const chapters=original.chapters.map(c=>{
    const chapter={title:c.title};
    chapter.status=copyRecordingInput(chapter,c)?'queued':'waiting';
    return chapter;
  });
  return {id:randomUUID(),created:Date.now(),source:original.id,revoice:true,engine:'natural',
    format:original.format||'solo',title:original.title.slice(0,215)+' · Natural voices',
    voice,host:original.format==='duo'?host:undefined,depth:original.depth,mode:original.mode,chapters};
}
