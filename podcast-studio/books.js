import path from 'node:path';
import {promisify} from 'node:util';
import {parseDocument, DomUtils} from 'htmlparser2';
import yauzl from 'yauzl';

const clean = text => text.replace(/\r\n?/g,'\n').replace(/[ \t]+/g,' ').replace(/\n{3,}/g,'\n\n').trim();
const heading = /^(?:chapter|lesson|unit|part|book)\s+(?:\d+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty)\b.{0,95}$/i;
export function splitText(raw, title) {
  const text = clean(raw);
  const lines = text.split('\n').map(s=>s.trim());
  const starts = [];
  let previousNumber;
  const isHeading=s=>heading.test(s) && !/\.{3,}|[?!.,;]$/.test(s);
  const explicit = lines.some(isHeading);
  for(const [i,s] of lines.entries()){
    const numbered = /^(\d{1,3})[.)] +[A-Z].{1,85}[^.]$/.exec(s);
    const markdown=/^#{1,2} .{1,110}$/.test(s);
    if(isHeading(s) || (markdown && (!explicit || isHeading(s.replace(/^#+ /,''))))){
      previousNumber=Number(/^(?:#+ )?chapter\s+(\d+)/i.exec(s)?.[1]);
    }else if(numbered && (!explicit || Number(numbered[1])===previousNumber+1)){
      previousNumber=Number(numbered[1]);
    }else continue;
    starts.push(i);
  }
  if(starts.length>1 || explicit){
    const parts = starts.map((i,k)=>({title:lines[i].replace(/^#+ /,''),text:clean(lines.slice(i+1,starts[k+1]).join('\n'))})).filter(c=>c.text);
    const pre = clean(lines.slice(0,starts[0]).join('\n'));
    if (pre.length) parts.unshift({title:'Opening pages',text:pre});
    if (parts.length) return parts;
  }
  return text ? [{title,text}] : [];
}

// Keep chapter-level bookmarks, not every topic beneath them. A PDF can
// wrap these in Parts or in arbitrary containers without destinations.
async function bookmarkIndex(doc,item){
  try {
    const dest=typeof item.dest==='string' ? await doc.getDestination(item.dest) : item.dest;
    if(dest?.[0]==null) return;
    const index=Number.isInteger(dest[0]) ? dest[0] : await doc.getPageIndex(dest[0]);
    if(Number.isInteger(index) && index>=0 && index<doc.numPages) return index;
  } catch { /* Broken parent destinations must not hide valid children. */ }
}

export async function pdfSections(doc,pages,bookTitle){
  const marks=new Map();
  async function visit(items,level=0,underPart=false){
    let foundChapter=false;
    for(const item of items){
      const title=item.title?.trim()||'';
      const part=/^(?:part|book|volume)\s+(?:\d+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten)\b/i.test(title);
      const chapter=/^chapter\s+\w+/i.test(title);
      const children=item.items||[];
      const nested=!chapter && children.length>0 && await visit(children,level+1,part);
      foundChapter ||= nested;
      if(!title || (level>0 && !chapter && !part && !underPart)) continue;
      const index=await bookmarkIndex(doc,item);
      if(index===undefined) continue;
      const isChapter=chapter || (underPart && !part && !nested);
      foundChapter ||= isChapter;
      const extra=(part && nested) || /^(?:copyright|table of contents|contents|preface|glossary|index|about the author|colophon)$/i.test(title);
      // A Part and its first chapter can start on the same page.
      if(!marks.has(index) || (isChapter && !marks.get(index).isChapter))
        marks.set(index,{title:title.slice(0,240),isChapter,extra});
    }
    return foundChapter;
  }
  await visit(await doc.getOutline()||[]);
  if(marks.size<2) return splitText(pages.join('\n'),bookTitle);
  if(!marks.has(0)) marks.set(0,{title:'Opening pages',extra:true});
  const indices=[...marks.keys()].sort((a,b)=>a-b);
  const sections=indices.map((i,k)=>{
    const endPage=indices[k+1]??pages.length;
    return {...marks.get(i),startPage:i+1,endPage,text:clean(pages.slice(i,endPage).join('\n'))};
  }).filter(c=>c.text);
  const hasChapters=sections.filter(c=>c.isChapter).length>=2;
  return sections.map(({extra,isChapter,...section})=>({
    ...section,optional:Boolean(hasChapters && extra && !isChapter)
  }));
}

async function pdf(buffer,title) {
  // PDF.js 6 uses this API even in its legacy build. Node 20 lacks it.
  if (!Promise.withResolvers) {
    Object.defineProperty(Promise,'withResolvers',{configurable:true,writable:true,value:function(){
      let resolve,reject;
      const promise=new this((res,rej)=>{resolve=res;reject=rej});
      return {promise,resolve,reject};
    }});
  }
  const {getDocument} = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const task = getDocument({data:new Uint8Array(buffer),isEvalSupported:false,verbosity:0});
  try {
    const doc = await task.promise;
    if (doc.numPages>2000) throw Error('Please split PDFs larger than 2,000 pages.');
    const pages = [];
    let size=0;
    for(let i=1;i<=doc.numPages;i++){
      const page=await doc.getPage(i);
      const {items}=await page.getTextContent();
      let content='', y;
      for(const item of items){
        if(!item.str) continue;
        const next=item.transform[5];
        if(y!==undefined && Math.abs(y-next)>4) content+='\n';
        content+=item.str+(item.hasEOL?'\n':' ');
        y=next;
      }
      pages.push(content.replace(/- *\n+([a-z])/g,'$1'));
      size+=content.length;
      if(size>5000000) throw Error('Please split this book into smaller files.');
      page.cleanup();
    }
    return await pdfSections(doc,pages,title);
  } finally {await task.destroy()}
}

async function epub(buffer) {
  const zip=await promisify(yauzl.fromBuffer)(buffer,{lazyEntries:true});
  const files=new Map();
  let total=0;
  try {
    await new Promise((resolve,reject)=>{
      zip.on('end',resolve).on('error',reject).on('entry',entry=>{
        if(/\.(xml|opf|xhtml|html|htm)$/i.test(entry.fileName)){
          total+=entry.uncompressedSize;
          if(total>25000000 || files.size>=5000) return reject(Error('EPUB text is too large.'));
          files.set(entry.fileName,entry);
        }
        zip.readEntry();
      });
      zip.readEntry();
    });
    async function read(name){
      const entry=files.get(name);
      if(!entry) throw Error('Missing EPUB content. Use a DRM-free EPUB.');
      const stream=await promisify(zip.openReadStream.bind(zip))(entry);
      const chunks=[];
      for await (const chunk of stream) chunks.push(chunk);
      return parseDocument(Buffer.concat(chunks).toString(),{xmlMode:true});
    }
    const tags=(doc,name)=>DomUtils.getElementsByTagName(name,doc.children,true);
    const root=tags(await read('META-INF/container.xml'),'rootfile')[0]?.attribs['full-path'];
    const opf=await read(root);
    const manifest=new Map(tags(opf,'item').map(({attribs:a})=>[a.id,a]));
    const parts=[],seen=new Set();
    for(const ref of tags(opf,'itemref')){
      const a=manifest.get(ref.attribs.idref);
      if(!a || !/html/.test(a['media-type']) || a.properties?.includes('nav')) continue;
      const file=path.posix.join(path.posix.dirname(root),decodeURIComponent(a.href.split('#')[0]));
      if(seen.has(file)) continue;
      seen.add(file);
      const doc=await read(file);
      const body=tags(doc,'body')[0]||doc;
      const label=tags(body,'h1')[0]||tags(body,'h2')[0]||tags(doc,'title')[0];
      const name=label && clean(DomUtils.textContent(label));
      function extract(node){
        if(node.type==='text') return node.data;
        if(['script','style','nav'].includes(node.name)) return '';
        const s=(node.children||[]).map(extract).join('');
        return /^(p|h[1-6]|div|li|br|section)$/.test(node.name)?'\n'+s+'\n':s;
      }
      const content=clean(extract(body));
      if(content) parts.push(...splitText(content,name||'Section '+(parts.length+1)));
    }
    return parts;
  } finally {zip.close()}
}

export async function parseBook(buffer,filename){
  const ext=path.extname(filename).toLowerCase();
  const title=path.basename(filename,path.extname(filename)).replace(/[_]+/g,' ').slice(0,180);
  let chapters;
  if(ext==='.txt') chapters=splitText(buffer.toString('utf8'),title);
  else if(ext==='.pdf') chapters=await pdf(buffer,title);
  else if(ext==='.epub') chapters=await epub(buffer);
  else throw Error('Choose a PDF, EPUB or TXT file.');
  if(!chapters.length) throw Error('No readable text found. For scans, run OCR before uploading.');
  if(chapters.length>500 || chapters.reduce((n,c)=>n+c.text.length,0)>5000000) throw Error('Please split this book into smaller files.');
  return {title,chapters};
}
