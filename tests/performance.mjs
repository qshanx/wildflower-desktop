// Run with node tests/performance.mjs [themes directory] [repetitions].
// The isolated Chromium context never reads the user's actual garden.
import {chromium} from 'playwright';
import {resolve,basename} from 'node:path';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';

const root=resolve(process.argv[2]||'themes'), repetitions=Number(process.argv[3]||3);
const hash=async file=>createHash('sha256').update(await readFile(resolve(root,file))).digest('hex');
const browser=await chromium.launch();
try {
  const host=await browser.newBrowserCDPSession();
  const cpu=async()=> (await host.send('SystemInfo.getProcessInfo')).processInfo.reduce((t,p)=>t+p.cpuTime,0);
  const cases=[
    ['pond-garden/flower-meadow.html',14,360],
    ['pond-garden/flower-meadow.html',22,360],
    ['pond-garden/flower-meadow.html',14,0],
    ['rain-window/rain-window.html',14,0],
    ['rain-window/rain-window.html?pink=1',14,0]
  ];
  console.log(JSON.stringify({benchmark:4,browser:browser.version(),platform:process.platform,arch:process.arch,
    pond:await hash(cases[0][0]),rain:await hash(cases[3][0]),repetitions}));
  for(let round=1;round<=repetitions;round++)for(const width of [1920,3840])for(const [file,hour,count] of cases){
    const page=await browser.newPage({viewport:{width,height:width*9/16},timezoneId:'Asia/Shanghai'});
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    await page.route('https://theme.test/**',r=>{
      const name=basename(new URL(r.request().url()).pathname);
      return r.fulfill({path:resolve(root,file.split('/')[0],name),headers:{
        'Cross-Origin-Opener-Policy':'same-origin','Cross-Origin-Embedder-Policy':'require-corp'
      }});
    });
    await page.addInitScript(({hour})=>{
      let seed=44981;
      Math.random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
      const time=new Date(2026,10,15,hour).getTime();
      Date.now=()=>time;
    },{hour});
    await page.goto('https://theme.test/'+file);
    await page.waitForFunction(()=>window.meadowDiagnostics?.().ready);
    const dimensions=await page.evaluate(count=>{
      meadowDesktop('wallpaper',true);
      const canvas=document.querySelector('canvas');
      if(typeof gardenLayout==='function'){
        // A fixed set of mature flowers, including both close and isolated neighbours.
        const plants=[];
        while(plants.length<count){
          const x=Math.random(),y=Math.random();
          if(!shore(x,y)||plants.some(p=>Math.hypot((p.x-x)*1.6,p.y-y)<.019))continue;
          plants.push({id:'plant-'+plants.length,x,y,at:Date.now()-21600000,duration:18000000,kind:plants.length%3});
        }
        localStorage.setItem('pond-garden-v2',JSON.stringify({flowers:plants,vase:[]}));
      }
      return [canvas.width,canvas.height];
    },count);
    if(count){
      await page.reload();
      await page.waitForFunction(()=>window.meadowDiagnostics?.().ready);
      await page.evaluate(()=>meadowDesktop('wallpaper',true));
    }
    assert.equal(await page.evaluate(()=>meadowDiagnostics().flowerCount),count);
    // Rain schedules callbacks more often than it paints. Count actual frames.
    await page.evaluate(()=>{
      const paint=draw;
      window.stopRecording=()=>{draw=paint;};
      window.frameTimes=[];
      draw=t=>{
        const previous=meadowDiagnostics().frameCount;
        paint(t);
        if(meadowDiagnostics().frameCount!==previous)frameTimes.push(t);
      };
    });
    await page.waitForTimeout(300);
    await page.evaluate(()=>{frameTimes.length=0;});
    const read=()=>page.evaluate(()=>({n:meadowDiagnostics().frameCount,t:performance.now()}));
    const first=await read(),startCpu=await cpu();
    await page.waitForTimeout(2000);
    const cpuTime=await cpu()-startCpu,last=await read();
    const fps=(last.n-first.n)*1000/(last.t-first.t);
    assert.ok(fps>0);
    const frameP95Ms=await page.evaluate(()=>{
      stopRecording();
      const gaps=frameTimes.slice(1).map((t,i)=>t-frameTimes[i]).sort((a,b)=>a-b);
      return gaps[Math.ceil(gaps.length*.95)-1];
    });
    assert.ok(frameP95Ms>0);
    await page.evaluate(()=>meadowDesktop('visible',false));
    const paused=await read();
    await page.waitForTimeout(250);
    assert.equal((await read()).n,paused.n);
    const timing=await page.evaluate(({count,hour})=>{
      const pond=typeof gardenLayout==='function';
      const contexts=Array.from(document.querySelectorAll('canvas'),el=>el.getContext('2d'));
      const time=(n,fn)=>{
        const start=performance.now();
        for(let i=0;i<n;i++)fn(i);
        return (performance.now()-start)/n;
      };
      const result={highResolution:crossOriginIsolated};
      // Draw synchronously at controlled timestamps. Include a pixel read to flush the canvas.
      requestAnimationFrame=()=>0;
      meadowDesktop('visible',true);
      const t=performance.now()+100;
      if(!pond&&pink){
        meadowDesktop('windowsDown',innerWidth*.22,innerHeight*.40);
        for(let i=0;i<15;i++)meadowDesktop('drag',innerWidth*(i%2?.22:.66),innerHeight*(.4+i*.015));
        meadowDesktop('up');
        result.wipeCount=meadowDiagnostics().wipeCount;
      }
      let frame=0;
      const paint=()=>{
        draw(t+frame++*80);
        for(const context of contexts)context.getImageData(0,0,1,1);
      };
      for(let i=0;i<6;i++)paint();
      result.drawMs=Array.from({length:5},()=>time(10,paint));
      if(pond&&count&&hour===14){
        const plants=data.flowers;
        const batch=()=>{
          data.flowers=plants.slice(0,-40);
          gardenLayout();
          const cost=time(40,i=>{data.flowers.push(plants[count-40+i]);gardenLayout();});
          if(gardenLayout().length!==count)throw Error('Incorrect plant count');
          return cost;
        };
        batch();
        result.appendLayoutMs=Array.from({length:7},batch);
        result.loadLayoutMs=time(30,()=>{data.flowers=plants.slice();gardenLayout();});
      }
      return result;
    },{count,hour});
    assert.deepEqual(errors,[]);
    console.log(JSON.stringify({round,file,width,hour,count,dimensions,fps,frameP95Ms,cpuMsPerFrame:cpuTime*1000/(last.n-first.n),...timing}));
    await page.close();
  }
} finally {await browser.close();}
