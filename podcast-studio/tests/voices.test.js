import test from 'node:test';
import assert from 'node:assert/strict';
import {phrases,shape} from '../neural.js';
import {naturalEdition,copyRecordingInput} from '../edition.js';
import {header} from '../podcast.js';

test('split long spoken text without losing its end',()=>{
  const paragraph='A source sentence containing quite a few words, followed by another detail. '.repeat(200)+'Last point.';
  const pieces=phrases(paragraph);
  assert.equal(pieces.join(' '),paragraph);
  assert.ok(pieces.every(p=>p.length<=245));
  assert.equal(phrases('API latency is 2.5 seconds for 1,000 calls.')[0],'A P I latency is 2 point 5 seconds for 1000 calls.');
});
test('trim outer silence without clipping speech or deleting internal pauses',()=>{
  const input=new Float32Array(24000);
  input.fill(.6,4000,6000);input.fill(-.6,12000,15000);
  const bytes=shape(input);
  assert.ok(bytes.length<input.length*2 && bytes.length>22000);
  assert.equal(bytes.readInt16LE(0),0);
  assert.equal(bytes.readInt16LE(bytes.length-2),0);
  assert.throws(()=>shape(new Float32Array(1400)));
  const wav=header(bytes.length,24000);
  assert.equal(wav.readUInt32LE(24),24000);
  assert.equal(wav.readUInt32LE(28),48000);
});
test('natural editions copy all turns but have their own timing and voice choices',()=>{
  const original={id:'original',title:'Course',format:'duo',host:'Samantha',voice:'Rishi',
    chapters:[{title:'A',status:'ready',script:'Notes',dialogue:[{topic:'Intro',lines:['Why?','Because.'],start:10}]},
      {title:'B',status:'working',script:'Unfinished notes'}]};
  const next=naturalEdition(original,'Heart','Michael');
  assert.equal(next.source,original.id);
  assert.equal(next.chapters[0].dialogue[0].start,undefined);
  assert.deepEqual(next.chapters[0].dialogue[0].lines,original.chapters[0].dialogue[0].lines);
  next.chapters[0].dialogue[0].start=14;
  assert.equal(original.chapters[0].dialogue[0].start,10);
  assert.equal(next.chapters[1].status,'waiting');
  assert.equal(copyRecordingInput(next.chapters[1],original.chapters[1]),false);
  assert.equal(copyRecordingInput(next.chapters[1],original.chapters[0]),true);
});
