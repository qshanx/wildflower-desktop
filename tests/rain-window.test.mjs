import {test} from 'node:test';
import assert from 'node:assert/strict';
import {chromium} from 'playwright';

for(const pink of [false,true]) test((pink?'pink':'blue')+' rain draws, responds to desktop input and pauses', async () => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto(new URL('../themes/rain-window/rain-window.html'+(pink?'?pink=1':''), import.meta.url).href);
    await page.waitForFunction(() => meadowDiagnostics().frameCount > 2);
    assert.equal(await page.title(),pink?'粉暮窗台':'雨夜窗台');
    assert.equal(await page.evaluate(() => meadowDesktop('flush')), true);
    await page.evaluate(() => meadowDesktop('wallpaper', true));
    assert.equal(await page.evaluate(() => meadowDesktop('windowsDown', innerWidth/2, innerHeight/2)), true);
    await page.evaluate(() => meadowDesktop('up'));
    assert.equal(await page.evaluate(() => meadowDiagnostics().splashCount), 1);
    await page.evaluate(() => meadowDesktop('visible', false));
    const frame = await page.evaluate(() => meadowDiagnostics().frameCount);
    await page.waitForTimeout(150);
    assert.equal(await page.evaluate(() => meadowDiagnostics().frameCount), frame);
    await page.evaluate(() => meadowDesktop('visible', true));
    await page.waitForFunction(n => meadowDiagnostics().frameCount > n, frame);
    await page.emulateMedia({reducedMotion:'reduce'});
    await page.waitForTimeout(100);
    assert.equal(await page.evaluate(() => meadowDesktop('windowsDown', innerWidth/2, innerHeight/2)), false);
  } finally { await browser.close(); }
});

test('pink glass drag clears the fog, then the fog returns', async () => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage({viewport:{width:960,height:540}});
    await page.goto(new URL('../themes/rain-window/rain-window.html?pink=1', import.meta.url).href);
    await page.waitForFunction(() => meadowDiagnostics().ready);
    const alpha = () => {
      const c=document.querySelector('#fog');
      return c.getContext('2d').getImageData(480,250,1,1).data[3];
    };
    const before=await page.evaluate(alpha);
    assert.ok(before>0);
    await page.mouse.move(405,250);
    await page.mouse.down();
    await page.mouse.move(560,250,{steps:12});
    await page.mouse.up();
    await page.waitForFunction(alpha=>document.querySelector('#fog').getContext('2d').getImageData(480,250,1,1).data[3]<alpha/2,before);
    assert.equal(await page.evaluate(() => meadowDiagnostics().splashCount),0);
    await page.waitForFunction(() => meadowDiagnostics().wipeCount===0,undefined,{timeout:7000});
    assert.equal(await page.evaluate(alpha),before);
    await page.mouse.click(480,250,{button:'right'});
    await page.mouse.move(480,500);
    await page.mouse.down();
    await page.mouse.move(480,250,{steps:8});
    await page.mouse.up();
    assert.deepEqual(await page.evaluate(() => {
      const {splashCount,wipeCount}=meadowDiagnostics();
      return [splashCount,wipeCount];
    }),[0,0]);
    // The desktop host can throttle all intermediate drag events on a quick sweep.
    const result = await page.evaluate(() => {
      meadowDesktop('wallpaper',true);
      meadowDesktop('windowsDown',405,250);
      meadowDesktop('up',560,250);
      return meadowDiagnostics();
    });
    assert.ok(result.wipeCount>0);
    assert.equal(result.splashCount,0);
  } finally { await browser.close(); }
});

test('pink fog keeps fresh strokes, restores evicted points and clears on resize', async () => {
  const browser=await chromium.launch();
  try {
    const page=await browser.newPage({viewport:{width:960,height:540}});
    await page.clock.install({time:new Date('2026-01-01T00:00:00Z')});
    await page.clock.pauseAt(new Date('2026-01-01T00:01:00Z'));
    await page.goto(new URL('../themes/rain-window/rain-window.html?pink=1',import.meta.url).href);
    const sample=async()=>{
      await page.clock.runFor(120);
      return page.evaluate(()=>{
        const layer=document.querySelector('#fog').getContext('2d');
        return [200,600].map(x=>layer.getImageData(x,230,1,1).data[3]);
      });
    };
    const swipe=(start,end,count=1)=>page.evaluate(([x1,x2,n])=>{
      for(let i=0;i<n;i++){
        meadowDesktop('windowsDown',x1,230);
        meadowDesktop('up',x2,230);
      }
    },[start,end,count]);
    const [fog]=await sample();
    assert.ok(fog>0);
    await swipe(150,250);
    assert.deepEqual(await sample(),[0,fog]);
    await swipe(550,650);
    assert.deepEqual(await sample(),[0,0]);
    await swipe(450,800,11);
    assert.deepEqual(await sample(),[fog,0]);
    assert.equal(await page.evaluate(()=>meadowDiagnostics().wipeCount),220);
    await page.setViewportSize({width:1024,height:576});
    await page.waitForFunction(()=>meadowDiagnostics().width===1024);
    assert.deepEqual(await sample(),[fog,fog]);
    assert.equal(await page.evaluate(()=>meadowDiagnostics().wipeCount),0);
  } finally {await browser.close();}
});

test('trimmed rain and fog keep the full-size pixel scale and glass boundary on resize', async () => {
  const browser=await chromium.launch();
  try {
    const page=await browser.newPage({viewport:{width:3840,height:2160}});
    await page.goto(new URL('../themes/rain-window/rain-window.html?pink=1',import.meta.url).href);
    await page.waitForFunction(()=>meadowDiagnostics().ready);
    for(const [width,height] of [[3840,2160],[1920,1080],[1511,971],[900,1200]]){
      await page.setViewportSize({width,height});
      await page.waitForFunction(([w,h])=>meadowDiagnostics().width===w&&meadowDiagnostics().height===h,[width,height]);
      const layers=await page.evaluate(()=>[...document.querySelectorAll('canvas')].map(layer=>{
        const rect=layer.getBoundingClientRect();
        return [rect.width,rect.height,layer.width,layer.height];
      }));
      assert.equal(layers.length,2);
      assert.deepEqual(layers[0],layers[1]);
      const [right,bottom,bw,bh]=layers[0];
      const scale=Math.min(1,Math.sqrt(921600/(width*height)));
      assert.equal(bw*width,Math.round(width*scale)*right);
      assert.equal(bh*height,Math.round(height*scale)*bottom);
      const photoScale=Math.max(width/1672,height/941);
      assert.ok(right>=Math.min(width,width/2+1672*photoScale*.462));
      assert.ok(bottom>=Math.min(height,height/2+941*photoScale*.364));
      if(width===3840)assert.ok(bw*bh<921600*.85);
    }
  }finally{await browser.close();}
});
