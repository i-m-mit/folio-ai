// Both the review screen and generation queue use exactly the same section plan.
export function lessonParts(text,depth,mode){
  if(depth!=='deep') return [text];
  // Skip a trailing citation list, not prose that merely mentions references.
  const bibliography=/\n\s*(?:References|Bibliography)\s*\n\s*\[\s*1\s*\]/i.exec(text);
  if(bibliography && bibliography.index>text.length*.55) text=text.slice(0,bibliography.index);
  text=text.replace(/(\p{L})[‐\u00ad-]\s*\n\s*(\p{Ll})/gu,'$1$2')
    .replace(/^\s*(?:\d+ *\| *Chapter [^\n]+|[^\n]{1,105} *\| *\d+) *$/gm,'')
    .replace(/\s+/g,' ').trim();
  const limit=mode==='ai'?12000:5200;
  const parts=[];
  let start=0;
  while(text.length-start>limit){
    const remaining=text.length-start;
    const target=Math.min(limit,Math.ceil(remaining/Math.ceil(remaining/limit))+180);
    const fragment=text.slice(start,start+target);
    const endings=fragment.matchAll(/[.!?][”"']? (?=[A-Z“"‘0-9])/g);
    let cut=0;
    for(const match of endings) cut=match.index+match[0].length;
    if(cut<target*.68) cut=fragment.lastIndexOf(' ')+1;
    if(cut<target*.6) cut=target;
    parts.push(fragment.slice(0,cut).trim());
    start+=cut;
  }
  if(start<text.length) parts.push(text.slice(start).trim());
  return parts.filter(Boolean);
}

export function estimate(parts,mode,depth){
  const rate=mode==='ai'?(depth==='deep'?650:280):mode==='device'?(depth==='deep'?215:150):depth==='deep'?235:160;
  return parts.reduce((n,p)=>n+Math.min(rate,60+p.length/8),0)/158;
}
