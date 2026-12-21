;(async()=>{
  const winter='tianchi-winter', summer='tianchi';
  const pause=ms=>new Promise(r=>setTimeout(r,ms));
  const report=value=>send('qa',{},value);
  const wait=async (f,description,n=200)=>{
    while(!f() && n-->0) await pause(200);
    if(!f())throw Error(description+' '+(s?.message||''));
  }
  const card=id=>document.querySelector('article[data-id="'+id+'"]');
  const primary=id=>card(id)?.querySelector('.primary');
  const preview=async id=>{
    card(id).querySelector('.cover').click();
    await wait(()=>document.querySelector('#screen video')?.currentTime>.22,'preview '+id,95);
    const v=document.querySelector('#screen video');
    if(v.dataset.id!==id||!v.muted||!v.loop||v.videoWidth!==1672||v.videoHeight!==940||Math.abs(v.duration-20)>.1)throw Error('wrong preview');
    if(!v.currentSrc.startsWith('data:video')&&!v.currentSrc.startsWith('https://media.wildflower.local/')&&!v.currentSrc.startsWith('https://builtin.wildflower.local/')) throw Error('local preview required');
    v.currentTime=19.65;
    await wait(()=>v.currentTime<1.6,'preview loop '+id,40);
    $('viewer').close();
    await pause(350);
    report('PREVIEW '+id+' muted loop');
  };
  const install=async id=>{
    if(!s.installed[id]){
      primary(id).click();
      await wait(()=>!busy,'download '+id);
      if(!s.installed[id])throw Error('no install '+id+' '+s.message);
      report('INSTALLED '+id);
    }
  };
  const apply=async id=>{
    primary(id).click();
    await wait(()=>!busy&&s.active===id,'apply '+id,95);
    if(!card(id).querySelector('.on')) throw Error('badge '+id);
    if(id===winter&&s.message.includes('天池晨风'))throw Error('summer label');
    report('ACTIVE '+id);
    await pause(id==='pond'?2500:8500);
  };
  await wait(()=>s?.installed?.pond&&card(winter)&&card(summer),'load');
  await pause(900);
  await apply('pond');
  await install(summer);
  await preview(summer);
  await apply(summer);
  await install(winter);
  await preview(winter);
  await apply(winter);
  await apply(summer);
  card(winter).querySelector('.cover').click();
  ;[...$('actions').querySelectorAll('button')].find(b=>b.textContent==='移除下载').click();
  $('confirm').querySelector('button[value=remove]').click();
  await wait(()=>!busy&&!s.installed[winter],'remove winter');
  if(!s.installed[summer]||s.active!==summer)throw Error('summer lost');
  report('REMOVE winter kept summer');
  await apply('pond');
  $('stop').click();
  await wait(()=>!busy&&!s.active,'stop');
  report('PASS');
})().catch(e=>send('qa',{},'FAIL '+String(e).split("：")[0].slice(0,68)));
