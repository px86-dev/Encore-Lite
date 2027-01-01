// The cache is optional. Keep source in this document only. For a reload of
// the same tab, authenticate the plan with an ephemeral WebKit controller key.
// Never rely on storage controlled by a previous page for executable text.
const memory=new Map();
const cacheName='encore.grok.plan.2';
const cacheToken='__GROK_SESSION__';
const subtle=w.crypto.subtle;
let session=null;
try{
  if(/^[A-Fa-f0-9-]{36}$/.test(cacheToken)){
    const sign=subtle.sign.bind(subtle),verify=subtle.verify.bind(subtle);
    const key=subtle.importKey('raw',encode.encode(cacheToken),{name:'HMAC',hash:'SHA-256'},false,['sign','verify']);
    session=key.then(k=>({
      sign:body=>sign('HMAC',k,encode.encode(body)),
      verify:(mac,body)=>verify('HMAC',k,mac,encode.encode(body))
    })).catch(()=>null);
  }
}catch(_){}
function historyEntries(){
  const raw=w.sessionStorage.getItem(cacheName);
  if(!raw||raw.length>65536)return [];
  const list=JSON.parse(raw);
  return Array.isArray(list)&&list.length<=12?list.filter(v=>Array.isArray(v)&&v.length===3&&
    typeof v[0]==='string'&&typeof v[1]==='string'&&v[1].length<=4096&&
    typeof v[2]==='string'&&/^[a-f0-9]{64}$/.test(v[2])):[];
}
async function restore(src,hash){
  try{
    if(!session||!active)return;
    const row=historyEntries().find(v=>v[0]===hash);
    if(!row)return;
    const auth=await session;
    const mac=Uint8Array.from(row[2].match(/../g),v=>parseInt(v,16));
    if(!auth||!await auth.verify(mac,cacheName+hash+row[1]))return;
    const [out,edits]=JSON.parse(row[1]);
    const result=applyPlan(src,edits);
    if(await sha(encode.encode(result))===out)return result;
  }catch(_){}
}
async function remember(hash,out,edits){
  try{
    if(!session||!active)return;
    const auth=await session,body=JSON.stringify([out,edits]);
    if(!auth||body.length>4096)return;
    const mac=hex(await auth.sign(cacheName+hash+body));
    if(!active)return;
    const entries=historyEntries().filter(v=>v[0]!==hash).slice(-11);
    entries.push([hash,body,mac]);
    w.sessionStorage.setItem(cacheName,JSON.stringify(entries));
  }catch(_){}
}
async function adapt(src,hash){
  const existing=await restore(src,hash);
  if(existing||!active)return existing;
  const plan=analyze(src);
  const result=applyPlan(src,plan);
  validateOutput(result);
  const output=await sha(encode.encode(result));
  void remember(hash,output,plan);
  return result;
}
