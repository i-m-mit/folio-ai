// Poll earlier editions without transferring their transcripts and dialogue.
export function chapterProgress(c){
  const {status,current,total,topics,recorded}=c;
  return {status,current,total,topics,recorded,script:!!c.script,
    written:c.dialogue?.length,turns:c.dialogue?.reduce((n,t)=>n+t.lines.length,0)};
}

export function workingLabel(book,chapter){
  const c=typeof chapter.script==='boolean'?chapter:chapterProgress(chapter);
  if(!c.script) return c.total>1 && c.current ? 'Writing section '+c.current+' of '+c.total+'…':'Creating lesson…';
  const duo=book.format==='duo';
  if(duo && !book.revoice && (!c.topics || (c.written||0)<c.topics)){
    return c.topics?'Writing conversation · '+(c.written||0)+' of '+c.topics+' topics complete':'Preparing podcast script…';
  }
  const recording=book.engine==='natural'?'Recording natural voices':duo?'Recording dialogue':'Recording audio';
  return duo && c.turns ? recording+' · '+(c.recorded||0)+' of '+c.turns+' turns':recording+'…';
}

export async function waitingLabels(book,load){
  const labels=[];
  let pending=book.chapters.flatMap((c,i)=>c.status==='waiting'?[i]:[]);
  const seen=new Set([book.id]);
  let id=book.source;
  while(pending.length && id && !seen.has(id)){
    seen.add(id);
    const source=await load(id);
    const name=source.revoice?'Natural voices':source.format==='duo'?'Two-host edition':'Original lesson';
    pending=pending.filter(i=>{
      const c=source.chapters[i];
      if(!c || c.status==='waiting') return true;
      const detail=c.status==='working'?workingLabel(source,c):
        c.status==='failed'?'Retry this chapter in the source edition':
        c.status==='ready'?'Ready · Preparing next edition…':'Queued';
      labels[i]=name+' · '+detail;
      return false;
    });
    id=source.source;
  }
  return labels;
}
