import test from 'node:test';
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
const catalog=JSON.parse(await readFile('library/catalog.json','utf8'));

test('catalog uses verified media and unique IDs',async()=>{
  assert.equal(new Set(catalog.map(t=>t.id)).size,catalog.length);
  for(const item of catalog){
    assert.match(item.id,/^[a-z][a-z0-9-]{0,39}$/);
    assert.ok((await readFile('library/'+item.id+'-cover.jpg')).length);
    if(item.id==='pond')continue;
    assert.match(item.path,/^[a-z0-9-]+\/[a-z0-9-]+\.(jpg|mp4)$/);
    if(item.preview)assert.ok((await readFile('library/'+item.id+'-preview.mp4')).length);
    const media=await readFile('themes/'+item.path);
    assert.equal(createHash('sha256').update(media).digest('hex'),item.sha);
  }
});

test('library preview leaves the garden alone and accepts only supported media',async()=>{
  const browser=await chromium.launch();
  try{
    const page=await browser.newPage({viewport:{width:1080,height:705}});
    page.setDefaultTimeout(7000);
    const next={...catalog.find(t=>t.id==='rain'),version:2};
    await page.route('https://raw.githubusercontent.com/**',r=>r.request().resourceType()==='media'?r.abort():r.fulfill({
      json:[next,{...next,id:'bad',path:'../bad.js'}],headers:{'access-control-allow-origin':'*'}
    }));
    await page.route('https://library.wildflower.local/**',r=>{
      const file=new URL(r.request().url()).pathname.slice(1);
      const folder=/^pond-|^flower-meadow/.test(file)&&!file.includes('cover')?'themes/pond-garden':
        /^(rain-window.html|window.jpg|pink-window.jpg)$/.test(file)?'themes/rain-window':'library';
      return r.fulfill({path:folder+'/'+file});
    });
    await page.addInitScript(catalog=>{
      if(window.parent!==window)return;
      localStorage.setItem('pond-garden-v2','original');
      const state={version:'test',catalog,base:['pond','rain','pink'],local:[],favorites:[],speeds:{},
        installed:{pond:1,rain:1,pink:1},active:'pond',updater:true,auto:true};
      window.webkit={messageHandlers:{library:{postMessage({action,item,value}){
        if(action==='auto')state.auto=value;
        if(action==='check')window.checkedUpdate=true;
        window.mockState=state;
        if(action==='favorite')state.favorites=[item.id];
        window.libraryState(state);
      }}}};
    },catalog);
    await page.goto('https://library.wildflower.local/index.html');
    await page.getByRole('button',{name:'更新',exact:true}).waitFor();
    assert.equal(await page.locator('article').count(),catalog.length);
    await page.getByRole('button',{name:'自然视频',exact:true}).click();
    await page.getByRole('searchbox').fill('天池');
    assert.deepEqual(await page.locator('article h2').allTextContents(),['天池晨风','冬天的天池']);
    for(const id of ['tianchi','tianchi-winter']){
      const card=page.locator('article[data-id="'+id+'"]');
      assert.equal(await card.locator('img').getAttribute('src'),id+'-cover.jpg');
      const media=await card.evaluate(article=>{
        article.querySelector('.cover').click();
        const video=document.querySelector('#screen video');
        return [video.dataset.id,video.src,video.muted,video.loop];
      });
      const item=catalog.find(t=>t.id===id);
      assert.deepEqual(media,[id,'https://raw.githubusercontent.com/qshanx/wildflower-desktop/main/themes/'+item.path,true,true]);
      await page.getByText('关闭',{exact:true}).click();
    }
    await page.getByRole('searchbox').fill('');
    await page.getByRole('button',{name:'全部',exact:true}).click();
    await page.locator('article').first().getByText('预览').click();
    const frame=await (await page.locator("#screen iframe").elementHandle()).contentFrame();
    await frame.waitForFunction(()=>window.meadowDiagnostics?.().ready);
    await frame.evaluate(()=>window.meadowDesktop('flush'));
    assert.equal(await page.evaluate(()=>localStorage.getItem('pond-garden-v2')),'original');
    await page.getByText('关闭',{exact:true}).click();
    await page.locator('.star').first().click();
    await page.getByText('我的收藏').click();
    assert.equal(await page.locator('article').count(),1);
    await page.getByText('我的壁纸').click();
    assert.equal(await page.locator('article').count(),3);
    await page.getByRole('searchbox').fill('粉暮');
    assert.equal(await page.locator('article').count(),1);
    assert.equal(await page.getByText('更新中心').count(),0);
    assert.equal(await page.locator('#downloadUpdate').innerText(),'↓ 壁纸更新');
    await page.getByRole('checkbox').uncheck();
    await page.getByRole('checkbox').check();
    await page.evaluate(()=>window.libraryState({...window.mockState,availableVersion:'0.1.19'}));
    await page.getByText('↓ 更新到 0.1.19').click();
    assert.equal(await page.evaluate(()=>window.checkedUpdate),true);
    await page.locator('#settings').click();
    await page.getByRole('button',{name:'检查更新'}).waitFor();
    assert.equal(await page.getByRole('checkbox').isChecked(),true);
    await page.getByText('壁纸与存档',{exact:true}).waitFor();
    assert.match(await page.locator('article').innerText(),/雨夜窗台/);
  }finally{await browser.close()}
});

test('offline Mac videos stay local on errors and removal leaves the Windows route intact',async()=>{
  const browser=await chromium.launch();
  try{
    const page=await browser.newPage();
    const requests=[];
    await page.route('https://raw.githubusercontent.com/**',route=>{
      requests.push(route.request().url());
      return route.abort();
    });
    await page.route('https://media.wildflower.local/**',route=>route.abort());
    await page.addInitScript(()=>{
      const item={id:'offline-test',name:'Offline',description:'',kind:'video',version:1,path:'offline-test/test.mp4'};
      const state={catalog:[],local:[item],base:[],installed:{[item.id]:1},favorites:[],speeds:{}};
      window.webkit={messageHandlers:{library:{postMessage({action}){
        if(action==='ready')window.libraryState(state);
        if(action==='remove')window.libraryState({...state,local:[],installed:{}});
      }}}};
      window.windowsPreview=()=>{
        delete window.webkit;
        window.chrome??={};window.chrome.webview={postMessage(){}};
        window.libraryState(state);
      };
    });
    await page.goto(new URL('../library/index.html',import.meta.url).href);
    const preview=()=>page.evaluate(()=>{
      const cover=document.querySelector('.cover');
      cover.click();
      const v=document.querySelector('#screen video');
      const result=[v.src,v.poster];
      v.dispatchEvent(new Event('error'));
      return [...result,v.isConnected];
    });
    assert.deepEqual(await preview(),['wallpaper-media://offline-test/tianchi.mp4','wallpaper-media://offline-test/tianchi.jpg',false]);
    assert.match(await page.locator('#screen').textContent(),/无法读取本地视频/);
    await page.getByText('移除下载').click();
    await page.getByRole('button',{name:'移除',exact:true}).click();
    await page.locator('article').waitFor({state:'detached'});
    assert.equal(requests.some(url=>url.includes('offline-test')),false);
    await page.evaluate(()=>window.windowsPreview());
    assert.deepEqual(await preview(),['https://media.wildflower.local/offline-test/tianchi.mp4','',true]);
  }finally{await browser.close()}
});

test('preview shares the download, shows throughput and keeps cached video out of My Wallpapers',async()=>{
  const browser=await chromium.launch()
  try{
    const page=await browser.newPage({viewport:{width:640,height:640}})
    const item=catalog.find(t=>t.id==='moonrise')
    const network=[]
    await page.route('https://raw.githubusercontent.com/**',route=>{
      network.push(route.request().url())
      return route.abort()
    })
    await page.addInitScript(item=>{
      window.calls=[]
      window.webkit={messageHandlers:{library:{postMessage({action}){
        window.calls.push(action)
        if(action==='ready')window.libraryState({catalog:[item],base:[],local:[],favorites:[],installed:{},speeds:{},sharedDownloads:true})
      }}}}
    },item)
    await page.goto(new URL('../library/index.html',import.meta.url).href)
    await page.locator('.cover').click()
    assert.deepEqual(await page.evaluate(()=>window.calls),['ready','preview'])
    await page.evaluate(sha=>{
      window.wallpaperProgress(sha,1000000,4000000,500000)
    },item.sha)
    const progress=await page.locator('#viewer [role=status]').innerText()
    assert.match(progress,/25%.*500 KB\/s.*6 秒/)
    await page.locator('#viewer').getByText('下载',{exact:true}).click()
    assert.deepEqual(await page.evaluate(()=>window.calls),['ready','preview','download'])
    await page.evaluate(sha=>window.wallpaperProgress(sha,2000000,4000000,1000000),item.sha)
    assert.match(await page.locator('#state').innerText(),/50%.*1\.0 MB\/s.*2 秒/)
    assert.equal(network.some(u=>u.endsWith('.mp4')),false)
    await page.getByText('我的壁纸',{exact:true}).click()
    assert.equal(await page.locator('article').count(),0)
    await page.evaluate(item=>{
      const original={...item,sha:item.originalSha,version:1}
      window.libraryState({catalog:[item],base:[],local:[original],favorites:[],installed:{moonrise:1},speeds:{},sharedDownloads:true})
    },item)
    assert.equal(await page.locator('article .primary').innerText(),'应用到桌面')
  }finally{await browser.close()}
})
