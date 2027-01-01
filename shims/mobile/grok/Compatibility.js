// Grok main-frame compatibility on iOS 16.0 to 16.3. No message channel or page reporting.
// The original script elements, network path, CSP and app bridge remain in place.
(function (w) {
 'use strict';
 const d=w.document;
 if(w!==w.top || w.location.protocol!=='https:' || w.location.port ||
    !/(^|\.)(grok\.com|x\.ai)$/.test(w.location.hostname))return;
 if(!w.crypto||!w.crypto.subtle||!w.fetch||!w.TextDecoder||!w.TextEncoder||!w.AbortController)return;
 const rules=__RULES__;
 const base='https://cdn.grok.com/_next/static/chunks/';
 const pinned=new Map(rules.map(r=>[base+r.filename,r]));
 const byDigest=new Map(rules.map(r=>[r.hash,r]));
 const jobs=new Map();
 const maxSize=512*1024;
 let active=true,initialized=false,observer,remaining=3*1024*1024,unknown=0;
 const fetchPublic=w.fetch.bind(w);
 const digest=w.crypto.subtle.digest.bind(w.crypto.subtle);
 const encode=new TextEncoder();
 const decode=new TextDecoder('utf-8',{fatal:true});
 const urlOf=el=>el.src.split(/[?#]/,1)[0];
 const isChunk=url=>url.startsWith(base)&&/^[a-zA-Z0-9_-][a-zA-Z0-9._-]{0,159}\.js$/.test(url.slice(base.length));
 const allowed=el=>el && el.tagName==='SCRIPT' && el.ownerDocument===d &&
    !el.integrity && !el.hasAttribute('integrity') && !el.noModule &&
    !el.hasAttribute('crossorigin') && el.async &&
    /^(?:(?:text|application)\/javascript)?$/i.test((el.type||'').trim());
 const hex=buf=>Array.from(new Uint8Array(buf),n=>n.toString(16).padStart(2,'0')).join('');
 async function sha(buf){return hex(await digest('SHA-256',buf))}
 /*RUNTIME*/
 /*JOINERS*/
 /*ADAPTIVE*/
 /*CACHE*/
 function initialize(){
   if(initialized)return;
   initialized=true;
   try{standardAPIs()}catch(_){}
   try{startJoinWatch()}catch(_){endJoinWatch()}
 }
 async function verified(src,r){
   let end=src.length;
   for(const [from,to,replacement] of r.edits){
     if(!(0<=from&&from<to&&to<=end))return;
     src=src.slice(0,from)+replacement+src.slice(to);
     end=from;
   }
   if(await sha(encode.encode(src))===r.output)return src;
 }
 async function prepare(job){
   const timeout=w.setTimeout(()=>job.abort.abort(),8500);
   try{
     const resp=await fetchPublic(job.url,{method:'GET',mode:'cors',credentials:'omit',
       referrerPolicy:'no-referrer',redirect:'error',signal:job.abort.signal});
     if(!active || resp.status!==200 || resp.redirected || resp.url!==job.url ||
        !/^(application|text)\/(x-)?javascript(?:\s*;|$)/i.test(resp.headers.get('content-type')||'')||
        !resp.body||!resp.body.getReader)return;
     const reader=resp.body.getReader(),parts=[];
     let size=0;
     while(active){
       const part=await reader.read();
       if(part.done)break;
       size+=part.value.length;
       if(size>maxSize||part.value.length>remaining||parts.length>=4096){job.abort.abort();return}
       remaining-=part.value.length;
       parts.push(part.value);
     }
     if(!active||!size||job.abort.signal.aborted)return;
     const buffer=new Uint8Array(size);
     let pos=0;
     for(const part of parts){buffer.set(part,pos);pos+=part.length}
     const hash=await sha(buffer);
     if(!active||job.abort.signal.aborted)return;
     const rule=byDigest.get(hash);
     if(rule&&size!==rule.size)return;
     job.hash=hash;
     job.rule=rule;
     const src=decode.decode(buffer);
     // Preserve the synchronous error-event replay for warmed, pinned chunks.
     if(rule){
       job.ready=await verified(src,rule);
       if(!active||!job.ready)return;
     }else job.input=src;
     void retry(job);
   }catch(_){}finally{w.clearTimeout(timeout)}
 }
 function eligible(job){
   const el=job.failed;
   // For unseen content a query could select a different program. Never
   // forward it or replay a different variant under the original script tag.
   return active&&allowed(el)&&el.src===job.originalURL&&urlOf(el)===job.url&&
          (job.rule||el.src===job.url)&&d===w.document&&el.isConnected!==false;
 }
 async function retry(job){
   if(!active||!job.failed||(!job.input&&!job.ready)||job.tried)return;
   job.tried=true;
   const input=job.input;
   job.input=null;
   let node;
   try{
     if(!eligible(job))return;
     let source=job.ready;
     job.ready=null;
     if(!source){
       if(!memory.has(job.hash))memory.set(job.hash,adapt(input,job.hash));
       source=await memory.get(job.hash);
     }
     if(!source||!eligible(job))return;
     node=d.createElement('script');
     Object.defineProperty(node,'gwkOriginalElement',{value:job.failed});
     node.text=source;
     (d.head||d.documentElement).appendChild(node);
   }catch(_){}finally{if(node)node.remove()}
 }
 function notice(el,failed){
   if(!active||!el||el.tagName!=='SCRIPT'||!el.src||!allowed(el))return;
   const url=urlOf(el);
   const known=pinned.has(url);
   if(!known&&!isChunk(url))return;
   initialize();
   // Only prefetch pinned filenames. New chunks require an actual browser
   // failure, never scan all 160+ assets just because a page has been opened.
   if(!known&&(!failed||el.src!==url))return;
   let job=jobs.get(url);
   if(!job){
     if(!known&&unknown++>=16)return;
     job={url,failed:null,tried:false,abort:new AbortController()};
     jobs.set(url,job);
     void prepare(job);
   }
   if(failed&&!job.failed){
     job.failed=el;
     job.originalURL=el.src;
     void retry(job);
   }
 }
 function failed(ev){
   if(!active||!ev.isTrusted||ev.target!==w)return;
   if(/^script error\.?$/i.test(ev.message||'')||
      (ev.error&&ev.error.name==='SyntaxError'))notice(d.currentScript,true);
 }
 w.addEventListener('error',failed,true);
 observer=new MutationObserver(records=>{
   for(const rec of records)for(const node of rec.addedNodes)
     if(node.tagName==='SCRIPT')notice(node,false);
 });
 observer.observe(d,{childList:true,subtree:true});
 w.addEventListener('load',()=>observer.disconnect(),{once:true});
 w.addEventListener('pagehide',()=>{
   observer.disconnect();
   active=false;
   endJoinWatch();
   w.removeEventListener('error',failed,true);
   for(const job of jobs.values()){job.abort.abort();job.input=job.ready=null}
   jobs.clear();
   memory.clear();
 },{once:true});
})(window);
