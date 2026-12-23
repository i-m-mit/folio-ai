import {lessonParts,estimate} from './plan.js';
import {showScript} from './script-view.js';
import {addQuiz} from './quiz-view.js';
import {workingLabel,waitingLabels} from './progress.js';
function duration(minutes){
  const m=Math.max(1,Math.round(minutes));
  return m<60?m+' min':Math.floor(m/60)+' h '+m%60+' min';
}
const $=s=>document.querySelector(s);
const main=$('#main'),dialog=$('#dialog');
const supportsAAC=!!document.createElement('audio').canPlayType('audio/mp4; codecs="mp4a.40.2"');
const voices={
  natural:['Heart · US','Michael · US','Bella · US','George · UK'],
  system:['Samantha · US','Daniel · UK','Karen · Australia','Rishi · India']
};
function voiceOptions(engine){
  return voices[engine].map(v=>`<option value="${v.split(' ')[0]}">${v}</option>`).join('');
}
function previewButtons(){
  return `<div class="voice-previews"><span>Preview AI voices</span>${voices.natural.map(v=>`<button type="button" data-voice="${v.split(' ')[0]}">${icon('play')}${v.split(' ')[0]}</button>`).join('')}</div>`;
}
const audition=new Audio();
function stopPreview(){
  audition.pause();
  document.querySelectorAll('[data-voice]').forEach(btn=>{
    btn.setAttribute('aria-pressed','false');
    btn.innerHTML=icon('play')+btn.dataset.voice;
  });
}
audition.onended=stopPreview;
dialog.addEventListener('close',stopPreview);
document.addEventListener('click',async e=>{
  const btn=e.target.closest('[data-voice]');
  if(!btn)return;
  const active=btn.getAttribute('aria-pressed')==='true';
  stopPreview();
  if(active)return;
  document.querySelectorAll('audio').forEach(a=>a.pause());
  audition.src='/voices/'+btn.dataset.voice+'.wav';
  btn.setAttribute('aria-pressed','true');
  btn.innerHTML=icon('pause')+btn.dataset.voice;
  try{await audition.play()}catch(err){if(err.name!=='AbortError'){stopPreview();notify('Voice preview unavailable.')}}
});
const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const icon=name=>`<i style="--icon:url(/icons/${name}.svg)" aria-hidden="true"></i>`;
document.querySelectorAll('[data-icon]').forEach(el=>el.outerHTML=icon(el.dataset.icon));
let library,draft,poll,toastTimer,revision=0;
function notify(text){
  clearTimeout(toastTimer);
  $('#toast').textContent=text;
  $('#toast').hidden=false;
  toastTimer=setTimeout(()=>$('#toast').hidden=true,6500);
}
async function api(path,method='GET',data,signal){
  const file=data instanceof File;
  const response=await fetch('/api/'+path,{method,signal,headers:{'X-Folio':'1','Content-Type':file?'application/octet-stream':'application/json'},body:file?data:JSON.stringify(data)});
  const result=await response.json();
  if(!response.ok) throw Error(result.error||'Request failed.');
  return result;
}
function modal(title,body){
  dialog.innerHTML=`<div class="row"><h2>${title}</h2><button aria-label="Close">${icon('x')}</button></div>${body}`;
  dialog.querySelector('button').onclick=()=>dialog.close();
  dialog.showModal();
}
$('#help').onclick=()=>modal('How it works',`
<p><b>1. Upload a book.</b> Use a text-based PDF, DRM-free EPUB or UTF-8 TXT in English. Scanned pages need OCR first.</p>
<p><b>2. Review the chapters.</b> Check the detected breaks, split or merge sections, and choose a voice and length.</p>
<p><b>3. Create and listen.</b> On-device lessons use Apple Intelligence when available. Local highlights pick passages and add recall practice. Optional OpenAI lessons use the paid OpenAI API. Check AI-generated explanations against the book.</p>
<p><b>4. Take a quiz.</b> Test yourself on a chapter transcript, replace an unanswered question or try a new set. Quizzes run locally.</p>
<p>Find transcripts and downloadable M4A episodes in My library. Books stay on this Mac unless you choose OpenAI lessons. Only upload books you have the right to use.</p>`);
function cover(i){
  const colors=['#29483f','#ba4728','#234966'],gold=['#ead090','#ffdb9d','#d8e5cf'][i];
  const art=[
    '<circle cx="37" cy="56" r="21" fill="none"/><path d="M21 76h32m-29-4h26M27 68V46h19v22M24 43h25L36 35zM31 47v20m5-20v20m5-20v20M24 69h25" fill="none" stroke-width="1.6"/>',
    '<circle cx="40" cy="47" r="13"/><path d="M0 75L23 45l10 15 10-6 8 7 13-13 12 15v34H0Z" fill="#542921" stroke="none"/><path d="M0 67l22-11 8 8 11-4 10 4 20-10M0 75l28-8 12 6 30-12" fill="none"/>',
    '<g fill="none"><path d="M26 83Q31 53 50 32M31 68Q10 63 17 45Q32 48 31 68M36 57Q22 48 30 36Q41 40 36 57M32 69Q48 53 58 62Q47 76 32 69M41 48Q55 34 61 42Q55 54 41 48M29 77Q42 70 51 78Q41 86 29 77" stroke-width="1.6"/></g>'
  ][i];
  return `<span class="cover"><svg viewBox="0 0 70 96" aria-hidden="true"><rect width="70" height="96" fill="${colors[i]}"/><g stroke="${gold}" fill="${gold}" stroke-width=".7">${art}<path d="M13 7H61M13 88H61"/><text x="37" y="19" font-size="${i===2?6:7}" stroke="none" font-family="Georgia" text-anchor="middle">${['MEDITATIONS','THE ART','ON THE ORIGIN'][i]}</text><text x="37" y="27" font-size="7" stroke="none" font-family="Georgia" text-anchor="middle">${['✦','OF WAR','OF SPECIES'][i]}</text></g></svg></span>`;
}
function home(){
  main.innerHTML=`<section class="hero"><div><h1>Turn your books<br>into <em>podcasts.</em></h1>
  <p>Upload a book and turn each chapter into an educational podcast episode you can listen to anywhere.</p></div>
  <img src="/hero.png" alt="Green headphones resting on an open book"></section>
  <section class="drop"><span class="round">${icon('cloud-upload')}</span><div><h3>Drop your book here</h3><p>PDF, EPUB or TXT &nbsp;·&nbsp; Up to 50 MB</p></div>
  <button class="btn">${icon('upload')} Choose file</button></section>
  <input type="file" hidden accept=".txt,.pdf,.epub" id="file">
  <section class="samples"><h2>Try a sample</h2><div class="grid">${library.samples.map((s,i)=>`<a class="card" href="#book/sample-${i}" aria-label="Listen to ${esc(s.title)}">${cover(i)}<span><strong>${esc(s.title)}</strong><small>${esc(s.author)}</small></span><span class="play"></span></a>`).join('')}</div></section>`;
  const zone=$('.drop'),input=$('#file');
  zone.onclick=()=>input.click();
  input.onchange=()=>upload(input.files[0]);
  zone.ondragover=e=>{e.preventDefault();zone.classList.add('over')};
  zone.ondragleave=()=>zone.classList.remove('over');
  zone.ondrop=e=>{e.preventDefault();zone.classList.remove('over');upload(e.dataTransfer.files[0])};
}
async function upload(file){
  if(!file) return;
  const ver=revision;
  try{
    if(file.size>50*1024*1024) throw Error('Choose a file up to 50 MB.');
    $('.drop').innerHTML='<h3 role="status">Reading your book and finding chapters…</h3>';
    const parsed=await api('parse?name='+encodeURIComponent(file.name),'POST',file);
    if(ver!==revision) return;
    draft={...parsed,mode:library.device?'device':'local',engine:library.natural?'natural':'system',voice:library.natural?'Michael':'Samantha',depth:'deep',format:library.studio?'duo':'solo',host:library.natural?'Heart':'Daniel'};
    draft.chapters.forEach(c=>c.checked=!c.optional);
    location.hash='review';
  }catch(e){if(ver===revision){home();notify(e.message)}}
}
function review(){
  main.innerHTML=`<div class="page"><a class="plain" style="width:fit-content" href="#create">${icon('chevron-left')} Choose another book</a>
  <h1>Review your book</h1><p>Each selected chapter becomes one episode. Check the breaks before generating.</p>
  <div class="box"><label>Podcast title<input maxlength="240" id="title" value="${esc(draft.title)}"></label>
  <div class="fields pair">
  <label>Episode format<select id="format"><option value="duo" ${library.studio?'':'disabled'}>Two hosts${library.studio?'':' (Apple Intelligence required)'}</option><option value="solo">Solo lesson</option></select></label>
  <label>Voice engine<select id="engine"><option value="natural" ${library.natural?'':'disabled'}>Natural · Kokoro${library.natural?'':' (not installed)'}</option><option value="system">Mac system · Faster</option></select></label></div>
  <div class="fields pair voices">
  <label id="hostField">Host<select id="host"></select></label>
  <label><span id="voiceLabel">Expert</span><select id="voice">${voiceOptions(draft.engine)}</select></label>
  </div>
  ${previewButtons()}
  <div class="fields pair"><label>Lesson style<select id="mode">${library.device?'<option value="device">On-device lesson</option>':''}<option value="local">Local highlights</option><option value="ai" ${library.ai?'':'disabled'}>OpenAI lesson${library.ai?'':' (key required)'}</option></select></label>
  <label>Length<select id="depth"><option value="brief">Quick summary</option><option value="deep">Deep dive</option></select></label></div>
  <p class="meta" id="notice"></p><div class="plan" aria-live="polite" id="plan"></div></div>
  <div class="row"><h2>${draft.chapters.some(c=>c.optional)?'Sections':'Chapters'} (${draft.chapters.length})</h2><button id="all"></button></div>
  ${draft.chapters.some(c=>c.optional)?'<p class="meta">Part introductions and reference or opening pages are optional. Select any you want to include. Page numbers refer to the PDF.</p>':''}
  <section id="chapters"></section>
  <div class="row bottom"><strong id="count"></strong><button class="btn" id="generate">${icon('audio-lines')} Create podcast</button></div></div>`;
  $('#host').innerHTML=$('#voice').innerHTML;
  for(const name of ['mode','voice','depth','title','host','format','engine']){
    const field=$('#'+name);field.value=draft[name];
    field.oninput=()=>{
      const previous=draft[name];draft[name]=field.value;
      if(name==='engine'){
        stopPreview();
        $('#host').innerHTML=$('#voice').innerHTML=voiceOptions(draft.engine);
        $('#host').value=draft.host=library.natural&&draft.engine==='natural'?'Heart':'Daniel';
        $('#voice').value=draft.voice=draft.engine==='natural'?'Michael':'Samantha';
      }
      if(draft.voice===draft.host){
        const other=name==='voice'?'host':'voice';
        draft[other]=previous;$('#'+other).value=previous;
      }
      update();
    };
  }
  $('#all').onclick=()=>{const checked=!draft.chapters.every(c=>c.checked);draft.chapters.forEach(c=>c.checked=checked);renderChapters()};
  $('#generate').onclick=async e=>{
    const btn=e.currentTarget;btn.disabled=true;btn.textContent='Creating…';
    try{
      const {id}=await api('books','POST',{...draft,chapters:draft.chapters.filter(c=>c.checked)});
      draft=null;location.hash='book/'+id;
    }catch(err){notify(err.message);btn.disabled=false;btn.textContent='Create podcast'}
  };
  renderChapters();
}
function update(){
  const duo=draft.format==='duo';
  $('#hostField').hidden=!duo;
  $('.voice-previews').hidden=draft.engine!=='natural';
  $('#voiceLabel').textContent=duo?'Expert':'Narrator';
  const selected=draft.chapters.filter(c=>c.checked);
  $('#count').textContent=selected.length+' episode'+(selected.length===1?'':'s')+' selected';
  let minutes=0,sections=0;
  for(const c of selected){
    const parts=lessonParts(c.text,draft.depth,draft.mode);
    sections+=parts.length;
    minutes+=estimate(parts,draft.mode,draft.depth);
  }
  const deep=draft.depth==='deep';
  $('#plan').innerHTML=selected.length?'<strong>Estimated listening time: '+duration(minutes)+'</strong><p class="meta">'+
    (deep?'Covers '+sections+' section'+(sections===1?'':'s')+' in order, combined into one episode per chapter.':'One short summary per chapter. Long chapters use selected passages.')+
    (duo?' Apple Intelligence then writes and records a conversation for each chapter.':'')+
    (draft.mode==='ai'?' Approximately '+sections+' paid API requests.':'')+' Actual length varies.</p>':'Select at least one chapter.';
  $('#all').textContent=selected.length===draft.chapters.length?'Deselect all':'Select all';
  $('#generate').disabled=!selected.length||!draft.title.trim()||selected.some(c=>!c.title.trim()||!c.text.trim());
  $('#notice').textContent=draft.mode==='device'?'Apple Intelligence explains the chapter and asks a review question on this Mac. No text is sent externally.':draft.mode==='ai'?'OpenAI lessons send selected chapter text to OpenAI for explanations and examples. API charges apply.':'Key passages and recall questions, narrated on this Mac. No text is sent externally.';
  $('#notice').style.color=draft.mode==='ai'?'':'var(--muted)';
}
function renderChapters(){
  $('#chapters').innerHTML=draft.chapters.map((c,i)=>`<div class="chapter"><div class="row">
    <input type="checkbox" aria-label="Include chapter ${i+1}" ${c.checked?'checked':''}>
    <input type="text" maxlength="240" aria-label="Chapter ${i+1} title" value="${esc(c.title)}">
    <small>${c.startPage?'PDF '+c.startPage+(c.endPage!==c.startPage?'–'+c.endPage:'')+' · ':''}${c.text.split(/\s+/).length.toLocaleString()} words</small>
    <button class="plain">Edit text ${icon('chevron-down')}</button></div><div class="editor"></div></div>`).join('');
  document.querySelectorAll('.chapter').forEach((el,i)=>{
    const c=draft.chapters[i];
    el.querySelector('input').onchange=e=>{c.checked=e.target.checked;update()};
    el.querySelector('[type=text]').oninput=e=>{c.title=e.target.value;update()};
    const area=el.querySelector('.editor');
    el.querySelector('button').onclick=()=>{
      if(area.firstChild){area.replaceChildren();return}
      area.innerHTML=`<textarea rows="9" aria-label="Chapter text"></textarea><p class="meta">Place the cursor where the next episode should begin.</p><div class="actions"><button class="merge" ${i?'':'disabled'}>Merge with previous</button><button class="split">Split at cursor</button></div>`;
      const t=area.querySelector('textarea');t.value=c.text;
      t.oninput=()=>{c.text=t.value;delete c.startPage;delete c.endPage;el.querySelector('small').textContent=c.text.trim().split(/\s+/).length.toLocaleString()+' words';update()};
      area.querySelector('.merge').onclick=()=>{
        const prev=draft.chapters[i-1];
        prev.text+='\n\n'+c.title+'\n'+c.text;
        prev.checked ||= c.checked;
        delete prev.startPage;delete prev.endPage;
        draft.chapters.splice(i,1);review();
      };
      area.querySelector('.split').onclick=()=>{
        const before=c.text.slice(0,t.selectionStart).trim(),after=c.text.slice(t.selectionStart).trim();
        if(!before||!after) return notify('Place the cursor between two passages.');
        c.text=before;delete c.startPage;delete c.endPage;
        draft.chapters.splice(i+1,0,{title:'Chapter '+(i+2),text:after,checked:c.checked});review();
      };
    };
  });
  update();
}
function collection(){
  main.innerHTML=`<div class="page"><h1>My library</h1>${library.books.length?'<p>Saved on this Mac</p>':'<div class="empty"><p>Your podcasts will appear here.</p><a class="btn" href="#create">Upload a book</a></div>'}
  ${library.books.map(b=>`<a class="listitem" href="#book/${b.id}"><span class="round">${icon('book-open')}</span><span><strong>${esc(b.title)}</strong><small>${b.ready} of ${b.count} episodes ready · ${new Date(b.created).toLocaleDateString()}</small></span><span class="play"></span></a>`).join('')}</div>`;
}
async function player(id,ver){
  const path='books/'+encodeURIComponent(id);
  const b=await api(path);
  if(ver!==revision)return;
  const waiting=await waitingLabels(b,source=>api('books/'+encodeURIComponent(source)+'?progress=1')).catch(()=>[]);
  if(ver!==revision)return;
  const duo=b.format==='duo';
  const edition=library.books.find(other=>other.source===b.id&&!other.revoice);
  const natural=library.books.find(other=>other.source===b.id&&other.revoice);
  if(!$('#episodes')){
    main.innerHTML=`<div class="page"><div class="row"><a class="plain" href="${b.sample?'#create':'#library'}">${icon('chevron-left')}${b.sample?'Create':'My library'}</a>
    ${b.sample?'':'<button class="plain danger" id="delete">Delete podcast</button>'}</div>
    <h1>${esc(b.title)}</h1><p>${b.sample?'Sample lesson':b.mode==='device'?'On-device lessons':b.mode==='ai'?'OpenAI lessons':'Local highlights'} · ${duo?'Hosted by '+esc(b.host)+' &amp; '+esc(b.voice):'Narrated by '+esc(b.voice)} · <span id="progress"></span></p>
    <div class="edition-links">
    ${b.source&&library.books.some(other=>other.id===b.source)?'<a class="edition" href="#book/'+b.source+'">'+(b.revoice?'Compare original voices':'Open original lessons')+'</a>':''}
    ${duo?'':edition?'<a class="edition" href="#book/'+edition.id+'">Open two-host edition</a>':library.studio?'<button class="edition" id="convert">Write a two-host edition</button>':''}
    ${b.engine==='natural'?'<span class="natural-label">Natural voices · On this Mac</span>':natural?'<a class="edition" href="#book/'+natural.id+'">Listen with natural voices</a>':library.natural?'<button class="edition" id="revoice">Try natural voices</button>':''}
    </div>
    <div id="queue"></div><div id="resume"></div><section class="box" id="episodes">${b.chapters.map(()=>'<article class="episode"></article>').join('')}</section></div>`;
    if($('#revoice')) $('#revoice').onclick=()=>{
      modal('Natural voices',`<p>Keep the same script and record a separate version on this Mac. Your original audio stays available.</p>
        ${previewButtons()}
        <div class="fields pair">${duo?'<label>Host<select id="newHost">'+voiceOptions('natural')+'</select></label>':''}
        <label>${duo?'Expert':'Narrator'}<select id="newVoice">${voiceOptions('natural')}</select></label></div>
        <button class="btn" id="render">Record new edition</button>`);
      if(duo){
        $('#newVoice').value='Michael';
        const validate=()=>$('#render').disabled=$('#newHost').value===$('#newVoice').value;
        $('#newHost').onchange=$('#newVoice').onchange=validate;
      }
      $('#render').onclick=async e=>{
        e.currentTarget.disabled=true;
        try{
          const result=await api(path+'/natural','POST',{host:$('#newHost')?.value,voice:$('#newVoice').value});
          dialog.close();location.hash='book/'+result.id;
        }catch(err){dialog.close();notify(err.message)}
      };
    };
    if($('#convert')) $('#convert').onclick=()=>{
      modal('Write a two-host edition?', '<p>Apple Intelligence will adapt each transcript into a conversation on this Mac. The original recordings stay in your library. Unfinished chapters will follow as they become ready.</p><button class="btn" id="write">Write scripts and record</button>');
      $('#write').onclick=async e=>{
        e.currentTarget.disabled=true;
        try{const edition=await api(path+'/conversation','POST');dialog.close();location.hash='book/'+edition.id}
        catch(err){dialog.close();notify(err.message)}
      };
    };
    if(!b.sample) $('#delete').onclick=()=>{
      modal('Delete podcast?','<p>This removes all saved audio, chapter text and transcripts for this podcast from your Mac.</p><button class="btn" id="confirm">Delete permanently</button>');
      $('#confirm').onclick=async()=>{
        dialog.close();
        try{await api(path,'DELETE')}catch(e){return notify(e.message)}
        try{b.chapters.forEach((_,i)=>localStorage.removeItem('folio:quiz:'+path+'/'+i))}catch{}
        location.hash='library';
      };
    };
  }
  const ready=b.chapters.filter(c=>c.status==='ready').length;
  $('#progress').textContent=ready+' of '+b.chapters.length+' ready';
  const seconds=b.chapters.reduce((sum,c)=>sum+(c.seconds||0),0);
  if(seconds) $('#progress').textContent+=' · '+duration(seconds/60)+' of audio ready';
  if(b.chapters.some(c=>['queued','waiting'].includes(c.status)) && !b.sample){
    if(!$('#stop')){
      $('#queue').innerHTML='<button class="plain" style="margin-top:15px" id="stop">Stop after current episode</button>';
      $('#stop').onclick=async()=>{try{await api(path+'/stop','POST');refresh()}catch(e){notify(e.message)}};
    }
  }else $('#queue').replaceChildren();
  const failed=b.chapters.flatMap((c,i)=>c.status==='failed'?[i]:[]);
  if(failed.length>1 && !b.chapters.some(c=>c.status==='queued'||c.status==='working')){
    $('#resume').innerHTML='<button class="btn" style="margin-top:15px">Resume '+failed.length+' unfinished episodes</button>';
    $('#resume button').onclick=async e=>{
      e.currentTarget.disabled=true;
      try{
        for(const i of failed) await api(path+'/'+i+'/retry','POST');
      }catch(e){notify(e.message)}
      refresh();
    };
  }else $('#resume').replaceChildren();
  document.querySelectorAll('.episode').forEach((el,i)=>{
    const c=b.chapters[i],src='/api/'+path+'/'+i+'/audio';
    const state=[c.status,c.current,!!c.script,c.dialogue?.length,c.recorded,waiting[i]].join(':');
    if(el.dataset.status===state)return;
    el.dataset.status=state;
    const quiz=el.querySelector('.quiz-bar');
    const progress=c.status==='working'?workingLabel(b,c):c.status==='waiting'?
      waiting[i]||'Waiting for the source edition…':'Queued';
    el.innerHTML=`<div class="row"><strong>${i+1}. ${esc(c.title)}</strong>${c.status==='ready'?`<a class="plain" href="${src}" download="${esc(b.title+' - '+(i+1)+' - '+c.title)}.m4a">${icon('download')} M4A</a>`:''}</div>`+
    (c.status==='ready'?`<audio controls preload="${supportsAAC?'metadata':'none'}" src="${src}${supportsAAC?'':'?format=wav'}"></audio>`:c.status==='failed'?`<p class="danger">${esc(c.error)}</p><button>Retry episode</button>`:`<p>${esc(progress)}</p>`)+
    (c.fallbacks?.length?'<p class="meta">Local highlights used for section(s) '+c.fallbacks.join(', ')+', where on-device AI was unavailable.</p>':'')+
    (c.dialogue?.some(t=>t.transcript)?'<p class="meta">The hosts read the original transcript for topic(s) '+c.dialogue.flatMap((t,k)=>t.transcript?[k+1]:[]).join(', ')+', where Apple Intelligence declined to write dialogue.</p>':'')+
    (c.script?`<details><summary>${duo?'Source transcript':'Transcript'}</summary><p>${esc(c.script)}</p></details>`:'');
    if(duo && c.status==='ready') showScript(el,b,c,esc,icon);
    if(quiz&&c.script)el.querySelector('details').before(quiz);
    else if(c.script)addQuiz(el,c,path+'/'+i,library.deviceQuiz,{modal,dialog,api,esc,icon});
    if(c.status==='failed')el.querySelector('button').onclick=async()=>{try{await api(path+'/'+i+'/retry','POST');refresh()}catch(e){notify(e.message)}};
    if(c.status==='ready')el.querySelector('audio').onplay=e=>document.querySelectorAll('audio').forEach(a=>{if(a!==e.target)a.pause()});
  });
  function refresh(){if(ver===revision){clearTimeout(poll);player(id,ver).catch(e=>notify(e.message))}}
  if(b.chapters.some(c=>['working','queued','waiting'].includes(c.status))) poll=setTimeout(refresh,1400);
}
async function route(){
  stopPreview();
  const ver=++revision;clearTimeout(poll);window.scrollTo(0,0);main.replaceChildren();dialog.close();
  const hash=location.hash.slice(1)||'create';
  const lib=hash==='library'||(hash.startsWith('book/')&&!hash.includes('sample-'));
  document.querySelectorAll('nav a').forEach(a=>a.classList.toggle('active',a.hash===(lib?'#library':'#create')));
  try{
    library=await api('library');
    if(ver!==revision)return;
    if(hash==='review'&&draft)review();
    else if(hash==='library')collection();
    else if(hash.startsWith('book/'))await player(hash.slice(5),ver);
    else home();
  }catch(e){main.innerHTML='<div class="page"><p>'+esc(e.message)+'</p><a href="#create">Back to Create</a></div>'}
}
window.onhashchange=route;
route();
