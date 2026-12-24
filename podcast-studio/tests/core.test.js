import {test} from 'node:test';
import assert from 'node:assert/strict';
import {splitText,parseBook,pdfSections} from '../books.js';
import {localLesson,aiLesson,highlights} from '../lessons.js';

test('mixed headings and opening material',()=>{
  const sections=splitText('Foreword\r\nChapter One: Land\r\nA forest.\r\nCHAPTER II\r\nThe sea.','Example');
  assert.deepEqual(sections.map(s=>s.text),['Foreword','A forest.','The sea.']);
});
test('numbered headings continue an explicit chapter sequence',()=>{
  const sections=splitText('Chapter 1: Arrival\nFirst scene.\n2. The Crossing\nSecond scene.\n3. Homecoming\nLast scene.','Book');
  assert.deepEqual(sections.map(s=>s.text),['First scene.','Second scene.','Last scene.']);
});
test('PDF import extracts text and releases the loading task without masking errors',async()=>{
  // Exercise the installed PDF.js worker, not just the bookmark mocks below.
  const stream='BT /F1 12 Tf 40 700 Td (Rain falls.) Tj ET';
  const objects=[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length '+stream.length+' >>\nstream\n'+stream+'\nendstream'
  ];
  let pdf='%PDF-1.4\n',xref='xref\n0 6\n0000000000 65535 f \n';
  objects.forEach((body,i)=>{
    xref+=String(pdf.length).padStart(10,'0')+' 00000 n \n';
    pdf+=(i+1)+' 0 obj\n'+body+'\nendobj\n';
  });
  pdf+=xref+'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n'+pdf.length+'\n%%EOF\n';
  await assert.rejects(parseBook(Buffer.from('not a PDF'),'broken.pdf'),{name:'InvalidPDFException'});
  const book=await parseBook(Buffer.from(pdf),'Rain.pdf');
  assert.deepEqual(book.chapters,[{title:'Rain',text:'Rain falls.'}]);
});
test('PDF Parts contain chapters, not one episode per Part or subsection',async()=>{
  const pages=Array.from({length:613},(_,i)=>'Page '+(i+1));
  const mark=(title,page,items=[])=>({title,dest:[page-1],items});
  const starts=[25,49,91,133,173,221,243,295,343,411,461,511];
  const chapters=starts.map((page,i)=>mark('Chapter '+(i+1),page,[mark('Topic',page+1)]));
  const doc={numPages:pages.length,getOutline:async()=>[
    mark('Preface',15,[mark('Acknowledgments',20)]),
    mark('Part I',23,chapters.slice(0,4)),
    mark('Part II',167,chapters.slice(4,9)),
    mark('Part III',407,chapters.slice(9)),
    mark('Glossary',575),mark('Index',581),mark('About the Author',613),mark('Colophon',613)
  ]};
  const sections=await pdfSections(doc,pages,'Book');
  const selected=sections.filter(c=>!c.optional);
  assert.deepEqual(selected.map(c=>c.startPage),starts);
  assert.deepEqual(selected.map(c=>c.endPage),[48,90,132,166,220,242,294,342,406,460,510,574]);
  assert.equal(sections.map(c=>c.text).join('\n'),pages.join('\n'));
});
test('PDF chapters survive broken parents, shared pages and named destinations',async()=>{
  const doc={numPages:3,getOutline:async()=>[
    {title:'Part I',dest:[0],items:[{title:'Chapter 1',dest:[0]}]},
    {title:'Wrapper',dest:'broken',items:[{title:'Chapter 2',dest:'two'}]},
    {title:'Index',dest:[99]}
  ],getDestination:async name=>{
    if(name==='broken') throw Error('Invalid destination');
    return [{num:42}];
  },getPageIndex:async ref=>ref.num===42?2:-1};
  const sections=await pdfSections(doc,['A','B','C'],'Book');
  assert.deepEqual(sections.map(c=>[c.title,c.text]),[['Chapter 1','A\nB'],['Chapter 2','C']]);
});
test('without usable bookmarks PDF headings still split the book',async()=>{
  const sections=await pdfSections({getOutline:async()=>null},['Chapter 1\nOne.','Chapter 2\nTwo.'],'Book');
  assert.deepEqual(sections.map(c=>c.text),['One.','Two.']);
});
test('no chapter markers keeps the entire text',()=>{
  assert.deepEqual(splitText('A single lesson.','Story'),[{title:'Story',text:'A single lesson.'}]);
});
test('empty and unsupported books fail clearly',async()=>{
  await assert.rejects(parseBook(Buffer.from(' '),'empty.txt'),/No readable/);
  await assert.rejects(parseBook(Buffer.from('test'),'test.doc'),/Choose/);
});
test('local review includes a cloze and answer',()=>{
  const script=localLesson({title:'Gravity',text:'Gravity attracts objects toward one another. Gravity keeps planets in orbit.'},'brief');
  assert.match(script,/missing word is gravity/);
  assert.match(script,/blank/);
});
test('passages from the whole chapter are sampled in order',()=>{
  const text=Array.from({length:100},(_,i)=>'Water flows through the river in section '+i+'.').join(' ');
  const {points}=highlights(text,6);
  assert.equal(points.length,6);
  assert.match(points.at(-1),/section (8[3-9]|9[0-9])/);
});
test('OpenAI mode uses source data and returns only spoken text (mocked)',async t=>{
  t.mock.method(globalThis,'fetch',async(url,opts)=>{
    const request=JSON.parse(opts.body);
    assert.equal(request.store,false);
    assert.equal(JSON.parse(request.input).source,'Test passage');
    return Response.json({status:'completed',output:[{content:[{type:'output_text',text:'Test lesson'}]}]});
  });
  assert.equal(await aiLesson({text:'Test passage',title:'Example'},'brief'),'Test lesson');
});

import {lessonParts} from '../dist/plan.js';
import {buildLesson} from '../lessons.js';

test('Deep dive covers the start, middle and end without a chapter-level cap',async()=>{
  const text=Array.from({length:2400},(_,i)=>'Concept '+i+' explains a different behavior in the system.').join(' ');
  for(const mode of ['device','local','ai']){
    const sections=lessonParts(text,'deep',mode);
    assert.equal(sections.join(' '),text);
    assert.ok(sections.length>10);
    assert.ok(sections.every(s=>s.length<=(mode==='ai'?12000:5200)));
    assert.equal(lessonParts(text,'brief',mode).length,1);
    const script=await buildLesson({title:'Topic',text},mode,'deep',()=>{},async c=>c.text);
    assert.match(script,/Concept 0 .*Concept 1200 .*Concept 2399 /s);
  }
});
test('only skips a late, clearly marked reference list',()=>{
  const content='Systems store records. '.repeat(600).trim();
  const text=content+'\nReferences\n\n[ 1 ] Source citation.';
  assert.equal(lessonParts(text,'deep','device').join(' '),content);
  assert.ok(lessonParts(content+'\nReferences\nThese are useful.','deep','device').at(-1).includes('useful'));
});
test('interrupted lessons resume at the first unfinished passage',async()=>{
  const chapter={text:'An important fact. '.repeat(1000),title:'Title'};
  const seen=[];
  await assert.rejects(buildLesson(chapter,'device','deep',()=>{},async c=>{
    if(c.index===1)throw Error('interrupted');
    seen.push(c.index);return 'A';
  }));
  const script=await buildLesson(chapter,'device','deep',()=>{},async c=>{seen.push(c.index);return 'B'});
  assert.equal(seen.length,chapter.total);
  assert.deepEqual(seen,Array.from({length:chapter.total},(_,i)=>i));
  assert.ok(script.includes('A\n\nB'));
});

import {transcriptParts,writePodcast,header,pcm,polish} from '../podcast.js';
import {podcastEdition,copyRecordingInput} from '../edition.js';

test('a conversation uses every saved transcript section in sequence, with continuity',async()=>{
  const c={title:'One',total:3,script:['One.',...Array.from({length:14},(_,i)=>'Idea '+i)].join('\n\n')};
  assert.equal(transcriptParts(c).length,3);
  const inputs=[];
  const writer=async context=>{
    inputs.push(context);
    return {topic:'Topic',lines:['Question '+inputs.length,'Answer '+inputs.length]};
  };
  let saved=0;
  await writePodcast(c,()=>saved++,writer);
  assert.equal(saved,3);
  assert.equal(inputs.map(x=>x.source).join('\n\n'),c.script.slice(6));
  assert.equal(inputs[1].previous,'Answer 1');
  assert.equal(inputs[2].opening,'Question 1');
  assert.equal(inputs[2].last,true);
  await writePodcast(c,()=>saved++,writer);
  assert.equal(saved,3);
});

test('declined topics become complete transcript readings and later topics resume normally',async()=>{
  const notes=['Intro','First paragraph.\n\nSecond paragraph.','More details.','Conclusion.'];
  const opening={topic:'Start',lines:['Opening question?','Opening answer.']};
  const c={title:'Chapter',notes,script:notes.join('\n\n'),dialogue:[opening]};
  const inputs=[],checkpoints=[];
  await writePodcast(c,()=>checkpoints.push(c.dialogue.length),async context=>{
    inputs.push(context);
    return context.last?{topic:'Close',lines:['Question?','Answer.']}:null;
  });
  assert.deepEqual(checkpoints,[2,3,4]);
  assert.equal(c.dialogue[0],opening);
  for(const i of [1,2]){
    assert.equal(c.dialogue[i].transcript,true);
    assert.equal(c.dialogue[i].lines[1],notes[i]);
    assert.equal(inputs[i].previous,undefined);
  }
  assert.equal(inputs.at(-1).opening,'Opening question?');
  assert.equal(c.dialogue[3].topic,'Close');
  await writePodcast(c,()=>assert.fail('duplicate checkpoint'),async()=>assert.fail('duplicate generation'));
  const copy={};
  assert.ok(copyRecordingInput(copy,{...c,status:'ready'}));
  assert.deepEqual(copy.dialogue,c.dialogue);
});

test('unrelated writer errors do not silently substitute a reading',async()=>{
  const c={notes:['An introduction.']};
  await assert.rejects(writePodcast(c,()=>assert.fail(),async()=>{throw Error('offline')}),/offline/);
  assert.deepEqual(c.dialogue,[]);
});

test('long transcripts retain their final topic, including nonstandard paragraphs',()=>{
  const script='A sentence about the first concept. '.repeat(300)+'End marker.';
  const parts=transcriptParts({script});
  assert.equal(parts.join(' '),script);
  assert.ok(parts.every(p=>p.length<=3500));
});

test('two-host edition keeps original recordings and waits for pending transcripts',()=>{
  const b={id:'original',title:'Original',voice:'Rishi',chapters:[{title:'Ready',script:'Source',status:'ready'},{title:'Pending',status:'queued'}]};
  const edition=podcastEdition(b,'Samantha');
  assert.notEqual(edition.id,b.id);
  assert.equal(edition.source,b.id);
  assert.deepEqual(edition.chapters.map(c=>c.status),['queued','waiting']);
  assert.equal(b.chapters[0].status,'ready');
  assert.equal(edition.chapters[0].script,'Source');
});

test('PCM joiner strips WAV headers and rejects invalid clips',()=>{
  const data=Buffer.alloc(1200,23);
  assert.deepEqual(pcm(Buffer.concat([header(data.length),data])),data);
  assert.throws(()=>pcm(Buffer.alloc(10)));
  assert.throws(()=>pcm(header(60)));
});

test('editor removes recycled sentences and repairs runaway turns',()=>{
  const line='This example has already been explained in detail.';
  const result=polish([line,'Answer. '.repeat(150),line+' Another idea.'],'One\n\nMechanism.\n\nExample.\n\nTradeoff.');
  assert.deepEqual(result,[line,'Mechanism.','Another idea.']);
});

import {chapterProgress,workingLabel,waitingLabels} from '../dist/progress.js';

test('transcript readings count as two turns in both source and waiting editions',async()=>{
  const c={script:'The lesson.',status:'working',topics:2,recorded:7,
    dialogue:[{lines:Array(6).fill('Dialogue.')},{transcript:true,lines:['Intro.','Reading.']}]};
  const source={format:'duo',chapters:[chapterProgress(c)]};
  const book={source:'source',chapters:[{status:'waiting'}]};
  assert.equal(workingLabel(source,c),'Recording dialogue · 7 of 8 turns');
  assert.deepEqual(await waitingLabels(book,async()=>source),['Two-host edition · Recording dialogue · 7 of 8 turns']);
});
