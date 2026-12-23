import {chromium} from 'playwright-core';
import assert from 'node:assert/strict';

const url=process.env.FOLIO_URL||'http://127.0.0.1:3478';
const browser=await chromium.launch({channel:'chrome',headless:true});
try{
  const page=await browser.newPage({viewport:{width:375,height:812}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  const prompt=page.locator('.quiz h3');
  const start=async()=>{
    await page.click('.quiz-bar button');
    await prompt.waitFor({timeout:70000});
    return prompt.innerText();
  };
  await page.goto(url+'/#book/sample-2');
  const first=await start();
  console.log('First question:',first);
  assert.ok(await page.locator('.quiz').evaluate(el=>el.scrollWidth<=el.clientWidth));
  const device=await page.locator('.quiz').innerText();
  if(device.includes('On-device question'))assert.ok(first.endsWith('?'));
  // Exercise the offline fallback deterministically, even on supported Macs.
  await page.route('**/quiz',route=>route.fulfill({json:[]}));
  await page.click('.replace');
  assert.notEqual(await prompt.innerText(),first);
  await page.click('.new-set');
  const questions=[];
  let correct=0;
  for(let i=0;i<5;i++){
    questions.push(await prompt.innerText());
    await page.locator('.choice').first().click();
    assert.equal(await page.locator('.choice:disabled').count(),4);
    assert.equal(await page.locator('.choice.right').count(),1);
    if(await page.locator('.choice').first().evaluate(el=>el.classList.contains('right')))correct++;
    assert.match(await page.innerText('.feedback'),/From the transcript/);
    await page.click('.next');
    if(i===0){
      await page.keyboard.press('Escape');
      await start();
      assert.match(await page.innerText('.quiz'),/Question 2 of 5/);
    }
  }
  assert.match(await page.innerText('.quiz-score'),new RegExp(correct*20+'%'));
  await page.click('.retry');
  assert.equal(await prompt.innerText(),questions[0]);
  assert.match(await page.innerText('.quiz'),/0 correct/);
  await page.click('.new-set');
  assert.ok(!questions.includes(await prompt.innerText()));
  await page.reload();
  assert.match(await page.innerText('.quiz-bar'),new RegExp('Last score: '+correct+'/5'));
  await page.goto(url+'/#book/sample-0');
  await page.waitForSelector('.quiz-bar');
  assert.doesNotMatch(await page.innerText('.quiz-bar'),/Last score/);
  assert.deepEqual(errors,[]);
  console.log('Quiz checks passed');
}finally{await browser.close()}
