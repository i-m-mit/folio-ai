function stamp(seconds){
  return Math.floor(seconds/60)+':'+String(Math.floor(seconds%60)).padStart(2,'0');
}

export function showScript(el,b,c,esc,icon){
  const speaker=i=>i%2?b.voice:b.host;
  const audio=el.querySelector('audio');
  const wrapper=document.createElement('details');
  wrapper.className='dialogue';
  wrapper.innerHTML=`<summary>Podcast script · ${c.dialogue.length} topics</summary>
    <div class="script-body">
    <div class="row"><span class="meta">Host: ${esc(b.host)} · Expert: ${esc(b.voice)}</span><button class="plain export">${icon('download')} Script</button></div>
    ${c.dialogue.map(({topic,lines,start},k)=>`<section class="exchange">
      <h3>${audio?`<button class="time" data-index="${k}" aria-label="Play from ${stamp(start)}">${icon('play')}${stamp(start)}</button>`:''}${esc(topic)}</h3>
      ${lines.map((line,i)=>`<div class="turn"><b>${esc(speaker(i))}</b><p>${esc(line)}</p></div>`).join('')}
    </section>`).join('')}</div>`;
  el.querySelector('details').before(wrapper);
  wrapper.querySelectorAll('.time').forEach(button=>button.onclick=async()=>{
    audio.currentTime=c.dialogue[button.dataset.index].start;
    try{await audio.play()}catch{audio.focus()}
  });
  wrapper.querySelector('.export').onclick=()=>{
    const script=c.dialogue.map(({topic,lines,start})=>[
      '['+stamp(start)+'] '+topic,...lines.map((line,i)=>speaker(i)+': '+line)
    ].join('\n\n')).join('\n\n');
    const a=document.createElement('a');
    a.download=c.title+' — Podcast script.txt';
    a.href=URL.createObjectURL(new Blob([c.title+'\n\n'+script],{type:'text/plain;charset=utf-8'}));
    a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);
  };
}
