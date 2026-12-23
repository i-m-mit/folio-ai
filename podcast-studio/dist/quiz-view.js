import {questionBank,quizSize,drawQuestions,applyComprehension,scoreQuiz} from './quiz.js';

export function addQuiz(el,chapter,path,device,{modal,dialog,api,esc,icon}){
  const key='folio:quiz:'+path;
  let last,bank,questions=[],answers=[],index=0,history=[];
  try{last=JSON.parse(localStorage.getItem(key))}catch{}
  const bar=document.createElement('div');
  bar.className='quiz-bar row';
  bar.innerHTML='<button>'+icon('list-checks')+'<span></span></button><small></small>';
  el.querySelector('details').before(bar);
  const launch=bar.querySelector('button');
  function update(){
    launch.querySelector('span').textContent=!questions.length?'Take quiz':index===questions.length?'Quiz results':'Resume quiz';
    if(last)bar.querySelector('small').textContent='Last score: '+last.correct+'/'+last.total+' · '+last.percent+'%';
  }
  update();
  launch.onclick=()=>{
    el.querySelector('audio')?.pause();
    modal('Chapter quiz','<div class="quiz"></div>');
    const panel=dialog.querySelector('.quiz');
    let pending;
    dialog.addEventListener('close',()=>pending?.abort(),{once:true});
    bank??=questionBank(chapter.script);
    const size=quizSize(bank);
    function show(body){
      panel.innerHTML='<p class="meta">'+esc(chapter.title)+'</p>'+body;
      dialog.scrollTop=0;
      panel.querySelector('[tabindex]')?.focus({preventScroll:true});
    }
    async function generate(single=false){
      const drawn=drawQuestions(bank,questions,single?1:size,history);
      const finish=next=>{
        history=history.concat(single?[questions[index]]:questions).slice(-30);
        if(single)questions[index]=next[0];
        else{questions=next;answers=[];index=0}
        render();
      };
      if(!device)return finish(drawn);
      show('<p role="status" tabindex="-1">Writing questions on this Mac…</p><button>Use instant recall questions instead</button>');
      const controller=pending=new AbortController();
      panel.querySelector('button').onclick=()=>{controller.abort();finish(drawn)};
      let generated;
      try{
        generated=await api(path+'/quiz','POST',{excerpts:drawn.map(q=>q.quote)},controller.signal);
      }catch{/* Offline recall works even if the device model is unavailable. */}
      if(!controller.signal.aborted&&dialog.open&&panel.isConnected)
        finish(applyComprehension(drawn,generated,[...history,...questions]));
    }
    function render(){
      update();
      const score=scoreQuiz(questions,answers);
      const canReplace=bank.length>questions.length;
      const refresh=canReplace?'<button class="new-set">'+icon('refresh-cw')+'New questions</button>':'';
      if(index===questions.length){
        show(`<div class="quiz-score" tabindex="-1"><h2>${score.percent}%</h2>${score.correct} of ${score.total} correct</div>
          <div class="row quiz-actions">${refresh}<button class="btn retry">Try again</button></div>
          ${questions.map((q,i)=>`<details><summary>${i+1}. ${answers[i]===q.answer?'Correct':'Incorrect'} · ${esc(q.prompt)}</summary>
          <p>Your answer: ${esc(answers[i])}<br>Correct answer: ${esc(q.answer)}</p></details>`).join('')}`);
        panel.querySelector('.retry').onclick=()=>{index=0;answers=[];render()};
      }else{
        const q=questions[index],picked=answers[index];
        const correct=picked===q.answer;
        show(`<div class="row meta"><span>Question ${index+1} of ${questions.length}</span><span>${score.correct} correct</span></div>
          <progress value="${answers.length}" max="${questions.length}" aria-label="Questions answered"></progress>
          <div class="meta">${q.generated?'On-device question':'Which word completes the transcript?'}</div>
          <h3 tabindex="-1">${esc(q.prompt)}</h3>
          ${q.options.map((option,i)=>{
            const status=!picked?'':option===q.answer?'right':option===picked?'wrong':'';
            return `<button class="choice ${status}" ${picked?'disabled':''}><span>${'ABCD'[i]}</span>${esc(option)}${status?icon(status==='right'?'check':'x'):''}</button>`;
          }).join('')}
          ${picked?`<div role="status" class="feedback" tabindex="-1"><b>${correct?'Correct':'Incorrect · '+esc(q.answer)}</b><p>From the transcript: “${esc(q.quote)}”</p></div>
            <button class="btn next">${index+1===questions.length?'See score':'Next question'}</button>`:
            canReplace?`<div class="row quiz-actions"><button class="replace">${icon('refresh-cw')}Replace question</button>${index===0&&questions.length>1?refresh:''}</div>`:''}`);
        if(picked){
          panel.querySelector('.next').onclick=()=>{index++;render()};
          panel.querySelector('.next').focus();
        }else{
          panel.querySelectorAll('.choice').forEach((btn,i)=>btn.onclick=()=>{
            answers.push(q.options[i]);
            if(answers.length===questions.length){
              last=scoreQuiz(questions,answers);
              try{localStorage.setItem(key,JSON.stringify(last))}catch{}
            }
            render();
          });
          const replace=panel.querySelector('.replace');
          if(replace)replace.onclick=()=>generate(true);
        }
      }
      const fresh=panel.querySelector('.new-set');
      if(fresh)fresh.onclick=()=>generate();
    }
    if(!size)show('<p role="status">This transcript is too short for a quiz. Try another chapter.</p>');
    else if(questions.length)render();
    else generate();
  };
}
