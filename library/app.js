'use strict'
const $=id=>document.getElementById(id)
const pages=['壁纸商店','我的壁纸','我的收藏','软件设置']
const icons=['M3 10h18L18 4H6z M5 11v9h14v-9 M10 20v-6h4v6','M3 5h18v14H3z M3 17l6-6 4 4 3-3 5 5 M15 9h1','M12 21 4 13C-2 5 7 1 12 7c5-6 14-2 8 6Z','M10 2h4l.6 2.6 2 .9 2.3-1.4 2.8 3-1.5 2.2.8 2 2.2.7v3l-2.6.6-.9 1.8 1 2.2-2.7 2.4-2.4-1.5-2 .7L13 23h-3l-.7-2.7-2-.9-2.2 1.2-2.5-2.7 1.4-2.4-.8-2L1 13V10l2.6-.7.9-2L3.2 5.2 6 2.8 8.3 4 10 3.6Z M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0']
const raw='https://raw.githubusercontent.com/qshanx/wildflower-desktop/main/'
let directoryStatus='正在检查壁纸更新…'
let s,tab=0,filter='全部',busy='',remote=[],timer,hover
let transfer='',transferText=''
const search=document.querySelector('input[type=search]')
function send(action,item={},value=null){
 const msg={action,item,value}
 if(window.webkit?.messageHandlers?.library)window.webkit.messageHandlers.library.postMessage(msg)
 else window.chrome.webview.postMessage(msg)
}
function node(tag,text,cls){
 const el=document.createElement(tag);if(text!=null)el.textContent=text;if(cls)el.className=cls;return el
}
function button(text,fn,cls){
 const el=node('button',text,cls);el.onclick=fn;return el
}
function go(i){tab=i;filter='全部';search.value='';render()}
const nav=pages.map((title,i)=>{
 const b=i===3?$('settings'):button(title,()=>go(i))
 b.insertAdjacentHTML('afterbegin','<svg width="18" height="18" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round" d="'+icons[i]+'"/></svg>')
 if(i!==3)document.querySelector('nav').append(b)
 else b.onclick=()=>go(i)
 return b
})
const category=t=>({pond:'互动养成',rain:'雨景',pink:'雨景',video:'自然视频'})[t.kind]
const installed=t=>s.installed[t.id]>0
const upgrade=t=>installed(t)&&s.installed[t.id]<t.version&&
 !(t.originalSha&&s.local.some(x=>x.id===t.id&&x.sha===t.originalSha))
function catalog(){
 const map=new Map(s.local.map(t=>[t.id,t]))
 for(const t of [...s.catalog,...remote])if((map.get(t.id)?.version||0)<t.version)map.set(t.id,t)
 return [...map.values()].sort((a,b)=>{
  const rank=id=>s.catalog.findIndex(t=>t.id===id)
  return (rank(a.id)<0?999:rank(a.id))-(rank(b.id)<0?999:rank(b.id))
 })
}
function status(text){$('state').textContent=text}
function working(action,t,value){
 if(busy)return
 transfer=action==='download'?t.sha:''
 transferText=transfer?'正在连接下载源…':''
 busy=t.id||action;render();send(action,t,value)
}
function action(t){
 const isActive=t.id===s.active
 const b=button(busy===t.id?'处理中…':upgrade(t)?'更新':!installed(t)?'下载':isActive?'使用中':'应用到桌面',()=>{
   $('viewer').close()
   working(upgrade(t)||!installed(t)?'download':'apply',t)
 },isActive&&!upgrade(t)?'on':'primary')
 b.disabled=!!busy||isActive&&!upgrade(t)
 return b
}
function stopHover(){clearTimeout(timer);hover?.remove();hover=null}
const macVideo=t=>t.kind==='video'&&window.webkit?.messageHandlers?.library&&s.local.some(x=>x.id===t.id&&x.kind==='video')
const mediaRoot=t=>'wallpaper-media://'+t.id+'/'
function coverURL(t){
 if(s.catalog.some(item=>item.id===t.id))return t.id+'-cover.jpg'
 if(macVideo(t))return mediaRoot(t)+'tianchi.jpg'
 return raw+'library/'+t.id+'-cover.jpg'
}
function media(t,mini){
 const video=t.kind==='video'
 const el=node(video?'video':'iframe')
 if(video){
  el.muted=true;el.loop=true;el.autoplay=true;el.playsInline=true;el.controls=!mini
  el.dataset.id=t.id
  const local=macVideo(t)
  const online=local?[...s.catalog,...remote].find(x=>x.id===t.id&&x.kind==='video'&&x.sha===t.sha):t
  const fallback=online&&raw+'themes/'+online.path
  if(!installed(t)&&s.sharedDownloads&&t.sha){
   el.poster=coverURL(t)
   el.dataset.cache=t.sha
   if(s.catalog.some(x=>x.id===t.id&&x.sha===t.sha&&x.preview))el.src=t.id+'-preview.mp4'
   $('buffer').hidden=false
   $('buffer').textContent='正在加载预览，下载时会复用已加载的内容…'
   send('preview',t)
  }else if(local){
   el.poster=coverURL(t)
   el.src=mediaRoot(t)+'tianchi.mp4'
  }else if(installed(t)&&!window.webkit?.messageHandlers?.library){
   el.src=(s.local.some(x=>x.id===t.id)?'https://media.wildflower.local/'+t.id+'/':'https://builtin.wildflower.local/')+'tianchi.mp4'
  }else el.src=fallback
  el.playbackRate=s.speeds[t.id]||1
  el.onerror=()=>{
   if(el.dataset.cache&&el.src.endsWith('-preview.mp4'))return
   if(!el.dataset.cache&&fallback&&el.src!==fallback){el.src=fallback;return}
   el.remove()
   if(!mini)$('screen').append(node('p',fallback?'视频预览暂不可用，请检查网络。':'无法读取本地视频，请检查壁纸文件。'))
  }
 }else{
  el.sandbox='allow-scripts allow-same-origin'
  el.src=t.kind==='pond'?'flower-meadow.html?preview=1':'rain-window.html?preview=1'+(t.kind==='pink'?'&pink=1':'')+(t.id!==t.kind?'&photo='+encodeURIComponent(raw+'themes/'+t.path):'')
 }
 el.title=t.name+'预览'
 return el
}
function view(t){
 if(busy)return
 stopHover()
 $('buffer').hidden=true
 const controls=$('actions')
 controls.replaceChildren(node('b',t.name))
 if(t.kind==='video'){
  const speed=node('select');speed.ariaLabel='播放速度'
  for(const v of [.5,.75,1,1.25,1.5])speed.add(new Option(v+' 倍速',v,false,(s.speeds[t.id]||1)===v))
  speed.onchange=()=>{const v=+speed.value;$('screen').querySelector('video').playbackRate=v;send('speed',t,v)}
  controls.append(speed)
 }
 if(s.local.some(x=>x.id===t.id)&&t.id!==s.active){
  controls.append(button('移除下载',()=>{
   $('confirm').returnValue=''
   $('confirm').onclose=()=>{if($('confirm').returnValue==='remove'){$('viewer').close();working('remove',t)}}
   $('confirm').showModal()
  }))
 }
 controls.append(button('关闭',()=>$('viewer').close(),'outline'),action(t))
 $('screen').replaceChildren(media(t,false));$('viewer').showModal()
}
$('viewer').onclose=()=>{if(!$('viewer').open)$('screen').replaceChildren()}
function pendingVideo(sha){
 const video=$('screen').querySelector('video')
 return $('viewer').open&&video?.dataset.cache===sha?video:null
}
window.wallpaperPreview=(sha,ready)=>{
 const video=pendingVideo(sha)
 if(!video)return
 if(!ready){
  $('buffer').textContent='高清资源加载中断，点「下载」可重试。'
  return
 }
 $('buffer').hidden=true
 const position=video.currentTime,rate=video.playbackRate,paused=video.paused
 video.addEventListener('loadedmetadata',()=>{
  if(position>0)video.currentTime=Math.min(position,video.duration)
  video.playbackRate=rate
  if(paused&&position>0)video.pause()
 },{once:true})
 video.src=window.webkit?.messageHandlers?.library?'wallpaper-media://preview/'+sha+'.mp4':
  'https://media.wildflower.local/.downloads/'+sha+'.mp4'
}
window.wallpaperProgress=(sha,received,total,speed)=>{
 const video=pendingVideo(sha)
 if(!video&&transfer!==sha)return
 const percent=total>0?Math.min(100,Math.floor(received*100/total))+'%':(received/1e6).toFixed(1)+' MB'
 const parts=[percent]
 if(speed>0){
  parts.push(speed>=1e6?(speed/1e6).toFixed(1)+' MB/s':Math.max(1,Math.round(speed/1000))+' KB/s')
  if(total>received){
   const seconds=Math.ceil((total-received)/speed)
   parts.push('约剩 '+(seconds>=60?Math.floor(seconds/60)+' 分 ':'')+seconds%60+' 秒')
  }
 }
 const text=total>0&&received>=total?'正在校验文件…':parts.join(' · ')
 if(video)$('buffer').textContent='加载高清资源 · '+text
 if(transfer===sha){
  transferText='正在下载 · '+text
  window.libraryProgress(transferText,percent)
 }
}
function card(t){
 const el=node('article'),cover=button('',()=>view(t),'cover')
 el.dataset.id=t.id
 const img=node('img');img.alt=t.name;img.loading='lazy'
 img.src=coverURL(t)
 if(macVideo(t))img.onerror=()=>{
  img.onerror=null
  if(remote.some(x=>x.id===t.id))img.src=raw+'library/'+t.id+'-cover.jpg'
  else img.replaceWith(node('b',t.name))
 }
 cover.append(img,node('span',category(t)))
 cover.onmouseenter=()=>{
  stopHover()
  if(!matchMedia('(prefers-reduced-motion: reduce)').matches&&(t.kind!=='video'||installed(t)&&!window.webkit?.messageHandlers?.library))
    timer=setTimeout(()=>{hover=media(t,true);cover.append(hover)},420)
 }
 cover.onmouseleave=stopHover
 const body=node('div',null,'body'),top=node('div',null,'row'),bottom=node('div',null,'row')
 const saved=s.favorites.includes(t.id)
 const star=button(saved?'♥':'♡',()=>send('favorite',t),saved?'star saved':'star')
 star.disabled=!!busy;star.title=saved?'取消收藏':'收藏';star.ariaLabel=star.title+t.name
 top.append(node('h2',t.name),star)
 const info=busy===t.id?'校验后安装':upgrade(t)?'有新版本':s.base.includes(t.id)&&!s.local.some(x=>x.id===t.id)?'内置':installed(t)?'已下载':t.kind==='video'?'视频':'图片'
 bottom.append(node('small',info),button('预览',()=>view(t),'outline'),action(t))
 body.append(top,node('p',t.description),bottom);el.append(cover,body);return el
}
function render(){
 stopHover()
 const all=catalog(),updates=all.filter(upgrade)
 nav.forEach((b,i)=>b.classList.toggle('on',i===tab))
 const auto=$('autoUpdate'),download=$('downloadUpdate')
 auto.checked=!!s.auto
 auto.disabled=!s.updater
 auto.onchange=()=>send('auto',{},auto.checked)
 download.hidden=!(s.availableVersion||s.pending||updates.length)
 download.textContent=s.availableVersion?'↓ 更新到 '+s.availableVersion:s.pending?'↓ 安装更新':'↓ 壁纸更新'
 download.onclick=()=>s.availableVersion?send('check'):s.pending?send('install'):go(3)
 $('tips').replaceChildren();$('grid').replaceChildren();$('panel').replaceChildren();$('filters').replaceChildren()
 $('version').textContent='v'+s.version
 document.querySelector('h1').textContent=pages[tab]
 search.hidden=tab>2;$('refresh').hidden=tab===3
 $('stop').hidden=!s.active
 status(transferText||s.message||(s.active?'正在使用 · '+all.find(t=>t.id===s.active)?.name:'选择壁纸预览，喜欢就应用到桌面。'))
 if(tab===3){
  const box=node('div',null,'box'),row=node('div',null,'row')
  row.append(node('h2','窗外 '+s.version))
  const check=button('检查更新',()=>{send('check');refresh()},'outline')
  check.disabled=!!busy||!s.updater;row.append(check)
  if(s.pending)row.append(button('安装更新',()=>send('install'),'primary'))
  box.append(row,node('p',s.updater?s.update||'程序更新与壁纸下载分开管理。':'此构建未包含程序更新器。'))
  $('panel').append(box)
  const walls=node('div',null,'box'),wallRow=node('div',null,'row')
  wallRow.append(node('h2','壁纸更新'),button('刷新目录',refresh,'outline'))
  walls.append(wallRow,node('p',updates.length?'选择要更新的壁纸。':directoryStatus))
  const tips=node('div',null,'box')
  tips.append(node('h2','壁纸与存档'),node('p','在视频预览中调整播放速度。池塘的画质和生长速度在花园右下角设置。移除下载不清除存档。'))
  $('panel').append(walls)
  $('grid').append(...updates.map(card))
  $('tips').append(tips)
  return
 }
 for(const f of ['全部','互动养成','雨景','自然视频'])$('filters').append(button(f,()=>{filter=f;render()},filter===f?'on':''))
 const list=all.filter(t=>(!tab||(tab===1?installed(t):s.favorites.includes(t.id)))&&(filter==='全部'||filter===category(t))&&(t.name+t.description).includes(search.value.trim()))
 $('grid').append(...list.map(card))
 if(!list.length)$('grid').append(node('p',tab===2?'还没有匹配的收藏，点壁纸旁的爱心即可收藏。':'没有匹配的壁纸。'))
}
async function refresh(){
 directoryStatus='正在检查壁纸更新…'
 if(tab===3)render()
 try{
  const r=await fetch(raw+'library/catalog.json',{cache:'no-store',signal:AbortSignal.timeout(10000)})
  if(!r.ok)throw Error()
  const arr=await r.json()
  remote=arr.filter(t=>/^[a-z][a-z0-9-]{0,39}$/.test(t.id)&&['rain','pink','video'].includes(t.kind)&&Number.isSafeInteger(t.version)&&typeof t.name==='string'&&typeof t.description==='string'&&/^[a-z0-9-]+\/[a-z0-9-]+\.(jpg|mp4)$/.test(t.path)&&/^[a-f0-9]{64}$/.test(t.sha))
  directoryStatus='暂无待更新的壁纸。'
  render()
 }catch{
  directoryStatus='在线目录暂不可用，仍可使用本地壁纸。'
  if(tab===3)render()
  else if(!busy)status(directoryStatus)
 }
}
document.addEventListener('visibilitychange',()=>{
 if(document.hidden){stopHover();$('viewer').close()}
})
window.libraryState=state=>{const first=!s;s=state;busy='';transfer='';transferText='';render();if(first)refresh()}
window.libraryProgress=(text,short=text)=>{
 status(text)
 const target=[...document.querySelectorAll('article')].find(el=>el.dataset.id===busy)
 if(target)target.querySelector('small').textContent=short
}
search.oninput=render;$('stop').onclick=()=>working('stop',{});$('refresh').onclick=refresh
send('ready')
