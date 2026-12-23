import {test} from 'node:test';
import assert from 'node:assert/strict';
import samples from '../samples.js';
import {localLesson} from '../lessons.js';
import {questionBank,quizSize,drawQuestions,applyComprehension,scoreQuiz} from '../dist/quiz.js';

test('sample quizzes offer a full second set and a single replacement',()=>{
  for(const {script} of samples){
    const bank=questionBank(script);
    const first=drawQuestions(bank);
    const second=drawQuestions(bank,first);
    assert.equal(quizSize(bank),5);
    assert.equal(new Set([...first,...second].map(q=>q.quote)).size,10);
    assert.equal(first.length,5);
    assert.equal(second.length,5);
    assert.equal(new Set([...first,...second].map(q=>q.prompt)).size,10);
    const [swap]=drawQuestions(bank,first,1);
    assert.ok(!first.some(q=>q.prompt===swap.prompt));
    for(const q of [...first,...second,swap]){
      assert.ok(script.includes(q.quote));
      assert.equal(q.prompt.replaceAll('____',q.answer).toLowerCase(),q.quote.toLowerCase());
      assert.equal(new Set(q.options).size,4);
      assert.ok(q.options.includes(q.answer));
    }
  }
});

test('one sentence supports replacement without immediately recycling earlier blanks',()=>{
  const bank=questionBank('Ice melts into water.');
  assert.equal(quizSize(bank),1);
  const first=drawQuestions(bank);
  const second=drawQuestions(bank,first);
  const third=drawQuestions(bank,second,1,first);
  assert.equal(new Set([...first,...second,...third].map(q=>q.prompt)).size,3);
  assert.equal(quizSize([]),0);
});

test('local highlights quiz ignores narration, recall hints and repeated sentences',()=>{
  const text='Warm water evaporates and moves upward into the air. Cooling air causes water vapor to condense and form droplets.';
  const bank=questionBank(localLesson({title:'Weather',text},'brief'));
  assert.deepEqual([...new Set(bank.map(q=>q.quote))],text.split(/(?<=\.) /));
  assert.deepEqual(questionBank(localLesson({title:'Weather',text:'Hi.'},'brief')),[]);
  assert.deepEqual(drawQuestions([]),[]);
});

test('on-device questions keep evidence; malformed and repeated output falls back to recall',()=>{
  const qs=drawQuestions(questionBank(samples[0].script));
  const row=['What was shared?','Reason','Food','Water','Shelter'];
  const result=applyComprehension(qs,[row,row,['Question?','A','a.','B','C'],[],null]);
  assert.equal(result[0].quote,qs[0].quote);
  assert.equal(result[0].answer,'Reason');
  assert.deepEqual(result[0].options.toSorted(),row.slice(1).sort());
  assert.deepEqual(result.slice(1),qs.slice(1));
  assert.deepEqual(applyComprehension(qs,[row],result),qs);
});

test('score is computed from the current answers, including shorter quizzes',()=>{
  const qs=[{answer:'A'},{answer:'B'},{answer:'C'}];
  assert.deepEqual(scoreQuiz(qs,['A','A','C']),{correct:2,total:3,percent:67});
  assert.equal(scoreQuiz(qs,['A','B','C']).percent,100);
  assert.equal(scoreQuiz(qs,[]).correct,0);
});
