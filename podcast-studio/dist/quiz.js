// Keep the evidence with each question so feedback can quote the actual lesson.
const skip=/^(welcome to folio|today we.re exploring|as you listen|listen for the central idea|here are the key passages|now, consider this passage|to wrap up, consider|let.s check your|take a moment|the missing word|pause and recall|before you move on|chapter \d+\b|here.s a quick test)/i;
const common=new Set(('about above across after again against almost along already also always another anything around because been before being between both calls called came chapter come could different does doing down each even every everyone example first from gives going have having here into just keep know last lesson like look made make makes many might more most much must need next often once only other over part passage people really same should some something still such take than that their them then there these they thing things think this those through time under very want well were what when where which while will with without would your').split(' '));
function shuffle(values){
  const a=[...values];
  for(let i=a.length-1;i>0;i--){
    const j=Math.floor(Math.random()*(i+1));
    [a[i],a[j]]=[a[j],a[i]];
  }
  return a;
}

export function questionBank(script){
  const freq=new Map(), rows=[];
  const seen=new Set();
  for(const raw of script.split(/(?<=[.!?])\s+|\n+/)){
    const quote=raw.trim().replace(/\s+/g,' ');
    if(quote.length<14 || quote.length>320 || skip.test(quote) || /\?|\bblank\b|here.s the question/i.test(quote) || seen.has(quote))continue;
    seen.add(quote);
    const words=quote.match(/[a-z]+(?:[-’'][a-z]+)*/gi)||[];
    if(words.length<3)continue;
    const terms=new Set();
    for(const word of words){
      if(!/^[a-z-]+$/i.test(word) || (word.length<3 && !/^[A-Z]{2,}$/.test(word)))continue;
      if(/^(and|are|but|can|did|for|get|had|has|her|him|his|how|its|may|new|not|now|one|our|out|she|the|too|two|was|way|who|why|you)$/i.test(word))continue;
      const term=word.toLowerCase();
      if(!common.has(term))terms.add(term);
    }
    for(const term of terms)freq.set(term,(freq.get(term)||0)+1);
    if(terms.size)rows.push({quote,terms});
  }
  const vocabulary=[...freq.keys()].sort((a,b)=>freq.get(b)-freq.get(a));
  const bank=[],prompts=new Set();
  for(const {quote,terms} of rows){
    const distractors=vocabulary.slice(0,100).filter(t=>!terms.has(t)).slice(0,40);
    if(distractors.length<2 && vocabulary.length<3)continue;
    const ranked=[...terms].sort((a,b)=>freq.get(b)-freq.get(a)||b.length-a.length);
    for(const answer of ranked.slice(0,3)){
      const prompt=quote.replace(new RegExp('\\b'+answer+'\\b','gi'),'____');
      if(prompts.has(prompt))continue;
      prompts.add(prompt);
      const alternatives=distractors.length>=2?distractors:vocabulary.filter(t=>t!==answer);
      bank.push({quote,prompt,answer,distractors:alternatives,rank:ranked.indexOf(answer)});
    }
  }
  return bank;
}

// Reserve alternatives for regeneration, even with very short transcripts.
export function quizSize(bank){
  return Math.min(5,Math.max(1,Math.floor(bank.length/2)),new Set(bank.map(q=>q.quote)).size);
}

// Pick from distinct passages spread across the chapter before reusing evidence.
export function drawQuestions(bank,previous=[],count=5,history=[]){
  const used=new Set(previous.map(q=>q.id));
  const seen=new Set(history.map(q=>q.id));
  const quotes=new Set([...history,...previous].map(q=>q.quote));
  const answers=new Set(previous.map(q=>q.answer));
  const byQuote=new Map();
  for(const q of bank){
    if(used.has(q.prompt))continue;
    if(!byQuote.has(q.quote))byQuote.set(q.quote,[]);
    byQuote.get(q.quote).push(q);
  }
  const result=[];
  const passages=[...byQuote.keys()];
  const size=Math.min(count,passages.length);
  const fresh=passages.filter(s=>!quotes.has(s));
  const pool=fresh.length>=size?fresh:passages;
  for(let i=0;i<size;i++){
    const section=pool.slice(Math.floor(i*pool.length/size),Math.floor((i+1)*pool.length/size));
    const group=shuffle(section.flatMap(s=>byQuote.get(s)));
    const cost=q=>q.rank+Number(answers.has(q.answer))*4+Number(quotes.has(q.quote))*10+
      Number(q.quote.length<45)*2+Number(seen.has(q.prompt))*20;
    const q=group.sort((a,b)=>cost(a)-cost(b))[0];
    quotes.add(q.quote);answers.add(q.answer);
    const options=shuffle([q.answer,...shuffle(q.distractors).slice(0,3)]);
    result.push({id:q.prompt,prompt:q.prompt,quote:q.quote,answer:q.answer,options});
  }
  return result;
}

export function applyComprehension(questions,generated,previous=[]){
  const prompts=new Set(previous.map(q=>q.prompt.toLowerCase()));
  return questions.map((q,i)=>{
    const fields=generated?.[i];
    if(!Array.isArray(fields)||fields.length!==5||fields.some(s=>typeof s!=='string'||!s.trim()||s.length>240))return q;
    const [prompt,answer,...others]=fields.map(s=>s.trim());
    const options=[answer,...others];
    const normalized=options.map(s=>s.toLowerCase().replace(/[.!]+$/,''));
    if(!prompt.endsWith('?')||prompts.has(prompt.toLowerCase())||new Set(normalized).size!==4)return q;
    prompts.add(prompt.toLowerCase());
    return {...q,prompt,answer,options:shuffle(options),generated:true};
  });
}

export function scoreQuiz(questions,answers){
  const correct=questions.filter((q,i)=>q.answer===answers[i]).length;
  return {correct,total:questions.length,percent:questions.length?Math.round(100*correct/questions.length):0};
}
