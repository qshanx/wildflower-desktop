import {chromium} from 'playwright';
import {createHash} from 'node:crypto';
import {deepStrictEqual,ok} from 'node:assert';
import {readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
const file=join(process.env.RUNNER_TEMP,'synthetic-garden.json');
const stage=process.argv[2];
try {
 const browser=await chromium.connectOverCDP('http://127.0.0.1:9367',{timeout:10000});
 const page=browser.contexts().flatMap(c=>c.pages()).find(p=>p.url().startsWith('https://pond.wildflower.local/'));
 ok(page,'garden page missing');
 const saved=await page.evaluate(()=>JSON.parse(localStorage.getItem('pond-garden-v2')));
 ok(saved?.flowers?.length,'missing saved flowers');
 for(const f of saved.flowers) ok(['id','kind','x','y','at','duration'].every(k=>f[k]!=null),'missing field');
 const digest=createHash('sha256').update(JSON.stringify(saved)).digest('hex');
 console.log('Garden',stage,'count',saved.flowers.length,'SHA256',digest);
 if(stage==='baseline') writeFileSync(file,JSON.stringify(saved));
 else {
  const old=JSON.parse(readFileSync(file));
  if(stage==='added'||stage==='pending'){
   deepStrictEqual(saved.flowers.slice(0,old.flowers.length),old.flowers);
   ok(saved.flowers.length===old.flowers.length+1);
   if(stage==='pending') ok(new Set(saved.flowers.map(f=>f.kind)).size===2,'two different seeds required');
   writeFileSync(file,JSON.stringify(saved));
  }else deepStrictEqual(saved,old);
 }
 await browser.close();
 console.log('Verified',stage);
} catch(e){console.error('Garden verification failed:',e.name,e.message.slice(0,85));process.exit(1)}
