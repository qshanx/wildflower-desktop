import {readdirSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {deepStrictEqual,ok} from 'node:assert';
import {readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
const file=join(process.env.RUNNER_TEMP,'synthetic-garden.json');
const stage=process.argv[2];
try {
 const root=join(process.env.LOCALAPPDATA,'WildflowerDesktopData','WebView2');
 const logs=readdirSync(root,{recursive:true}).filter(x=>x.replaceAll('\\','/').endsWith('.log') && x.replaceAll('\\','/').includes('Local Storage/leveldb/'));
 let saved, seq=-1;
 for(const path of logs){
  const blob=readFileSync(join(root,path));
  let partial=[];
  for(let pos=0;pos+7<=blob.length;){
   if(32768-pos%32768<7){pos+=32768-pos%32768;continue}
   const len=blob.readUInt16LE(pos+4),type=blob[pos+6];
   if(!type){pos+=32768-pos%32768;continue}
   const piece=blob.subarray(pos+7,pos+7+len);
   pos+=7+len;
   if(piece.length<len)break;
   if(type===1||type===2)partial=[];
   partial.push(piece);
   if(type!==1&&type!==4)continue;
   const batch=Buffer.concat(partial);
   let offset=12;
   function field(){
    let size=0, n=0, byte;
    do{byte=batch.readUInt8(offset++);size+=(byte&127)*2**n;n+=7}while(byte&128);
    offset+=size;
    return batch.subarray(offset-size,offset);
   }
   for(let i=0;i<batch.readUInt32LE(8);i++){
    const kind=batch.readUInt8(offset++),key=field().toString('latin1'),value=kind===1?field():null;
    if(key!=='_https://pond.wildflower.local\x00\x01pond-garden-v2')continue;
    const id=Number(batch.readBigUInt64LE(0))+i;
    if(id<=seq)continue;
    seq=id;
    saved=value?JSON.parse(value.subarray(1).toString(value[0]===1?'latin1':'utf16le')):null;
   }
  }
 }
 console.log('Garden disk check',logs.length,'logs, sequence',seq);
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

 console.log('Verified',stage);
} catch(e){console.error('Garden verification failed:',e.name,e.message.slice(0,85));process.exit(1)}
