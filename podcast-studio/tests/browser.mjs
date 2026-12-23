import { chromium } from 'playwright-core';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync,writeFileSync,mkdirSync,rmSync} from 'node:fs';
import os from 'node:os';
import path from 'node:path';
const url='http://127.0.0.1:3478';
const temp=mkdtempSync(path.join(os.tmpdir(),'folio-'));
const browser=await chromium.launch({channel:'chrome',headless:true});
try{
  const page=await browser.newPage({viewport:{width:1360,height:900}});
  page.on('pageerror',e=>console.error(e));
  page.on('response',r=>{if(r.status()>=400)console.error(r.status(),r.url())});
  const source='Chapter 1: Water\nWarm water evaporates and moves upward into the air. Cooling air causes water vapor to condense and form droplets.\nChapter 2: Rain\nDroplets in a cloud join together until they fall as rain. Rain replenishes lakes and underground reservoirs.';
  await page.setContent('<pre>'+source+'</pre>');
  const pdf=await page.pdf();
  mkdirSync(temp+'/META-INF');
  writeFileSync(temp+'/META-INF/container.xml','<container><rootfiles><rootfile full-path="book.opf"/></rootfiles></container>');
  writeFileSync(temp+'/book.opf','<package><manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="b" href="b.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>');
  for(const letter of ['a','b'])writeFileSync(temp+'/'+letter+'.xhtml','<html><body><h1>Title '+letter+'</h1><p>Let’s learn something today.</p></body></html>');
  const epub=execFileSync('/usr/bin/zip',['-q','-','-r','.'],{cwd:temp});
  for (const [name,buffer] of [['test.pdf',pdf],['test.epub',epub]]){
    const res=await page.request.post(url+'/api/parse?name='+name,{headers:{'X-Folio':'1','Content-Type':'application/octet-stream'},data:buffer});
    const data=await res.json();console.log(name,data);assert.equal(data.chapters.length,2);
    if(name.endsWith('epub'))assert.equal(data.chapters[0].title,'Title b');
  }
  await page.goto(url);await page.waitForSelector('.card');await page.evaluate(()=>document.fonts.ready);
  await page.screenshot({path:'home.png'});
  await page.setViewportSize({width:390,height:844});await page.screenshot({path:'mobile.png',fullPage:true});
  await page.setInputFiles('#file',{name:'Water Cycle.txt',mimeType:'text/plain',buffer:Buffer.from(source)});
  await page.waitForSelector('.chapter');assert.equal(await page.locator('.chapter').count(),2);
  await page.locator('.chapter [type=text]').first().fill('Evaporation');
  await page.locator('#format').selectOption('solo');
  console.log('Selected lesson mode:', await page.locator('#mode').inputValue());
  await page.click('#generate');
  await page.waitForSelector('article:nth-child(2) audio',{timeout:120000});
  assert.equal(await page.locator('audio').count(),2);
  assert.match(await page.locator('article strong').first().textContent(),/Evaporation/);
  assert.match(await page.locator('details p').first().textContent(),/water|evaporat/i);
  if (await page.locator('#progress').evaluate(e=>e.parentElement.textContent.includes('On-device'))) assert.match(await page.locator('details p').first().textContent(),/check your understanding[^]*The key takeaway/);
  await page.evaluate(async()=>{const audio=document.querySelector('audio');await audio.play();audio.pause()});
  console.log('Audio duration',await page.locator('audio').first().evaluate(a=>a.duration));
  const pending=page.waitForEvent('download');await page.locator('[download]').first().click();const download=await pending;
  assert.equal(await download.failure(),null);console.log(download.suggestedFilename());
  await page.reload();await page.waitForSelector('audio');
  await page.click('#delete');await page.click('#confirm');await page.waitForURL('**/#library');
  console.log('Browser checks passed');
}finally{await browser.close();rmSync(temp,{recursive:true,force:true})}
