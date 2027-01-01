// Run at repository root. Only synthetic programs, never execute a fetched chunk.
'use strict';
const {execFileSync}=require('node:child_process');
const {webcrypto,randomUUID}=require('node:crypto');
const vm=require('node:vm'),assert=require('node:assert/strict');
const src=execFileSync('python3',['-B','-c',
  'import sys;sys.path.insert(0,"scripts");import grok_web;print(grok_web.page_script())'],{encoding:'utf8'});
const base='https://cdn.grok.com/_next/static/chunks/';
const sample=body=>'(globalThis.TURBOPACK||(globalThis.TURBOPACK=[])).push(["object"==typeof document?document.currentScript:void 0,912,t=>{'+body+'}]);';
const init='class Test { static {this.value=42} }';
const trim=String.raw`const v="abc..."; t.answer=v.replace(/(?<![.\s])[.\s]+$/,"");`;
const text=sample(init+trim);
const tick=()=>new Promise(f=>setTimeout(f,5));
const until=async fn=>{for(let i=0;i<150&&!fn();i++)await tick();assert.ok(fn())};
const nonce=randomUUID(),db=new Map();
function page({key=nonce,storage=true}={}){
  let parsed=0,notice;
  const handlers={},requests=[],copied=[],scripts=[],files=new Map(),errors=[];
  const document={scripts,head:{appendChild(node){copied.push(node.text)}},createElement(){return {remove(){}}}};
  const w={document,crypto:webcrypto,TextDecoder,TextEncoder,AbortController,URL,
    location:{hostname:'grok.com',protocol:'https:',port:''},
    sessionStorage:{getItem(n){if(storage)return db.get(n);throw Error('blocked')},
      setItem(n,v){if(!storage)throw Error('blocked');db.set(n,v)}},
    setTimeout:(f,ms)=>setTimeout(f,ms).unref(),clearTimeout,addEventListener:(k,f)=>handlers[k]=f,
    removeEventListener:k=>delete handlers[k],parsed:()=>parsed++,
    MutationObserver:class {constructor(f){notice=f}observe(){}disconnect(){}},
    async fetch(u,o){
      requests.push(u);
      if(!files.has(u)||o.credentials!=='omit'||o.redirect!=='error'||o.referrerPolicy!=='no-referrer')errors.push(u);
      const r=new Response(files.get(u),{headers:{'Content-Type':'text/javascript'}});
      Object.defineProperty(r,'url',{value:u});
      return r;
    }};
  w.top=w.window=w;
  const realm=vm.createContext(w,{codeGeneration:{strings:false,wasm:false}});
  vm.runInContext('delete URL.canParse;window.old=window.RegExp=new Proxy(RegExp,{construct(t,a){if(/\\(\\?<[!=]/.test(a[0]))throw new SyntaxError();return Reflect.construct(t,a)}})',realm);
  vm.runInContext(src.replace('__GROK_SESSION__',key).replace('function analyze(src){','function analyze(src){w.parsed();'),realm);
  function add(name,bytes,extra={}){
    const el={src:base+name,tagName:'SCRIPT',ownerDocument:document,async:true,hasAttribute:()=>false,...extra};
    files.set(el.src,bytes);scripts.push(el);
    notice([{addedNodes:[el]}]);return el;
  }
  function fail(el,trusted=true){
    document.currentScript=el;
    // Use the contextified window for the trusted event identity assertion.
    handlers.error?.({isTrusted:trusted,target:vm.runInContext('window',realm),message:'Script error.'});
    document.currentScript=null;
  }
  function close(){
    handlers.pagehide();assert.deepEqual(errors,[]);
    assert.ok(vm.runInContext('old===RegExp',realm));
  }
  return {add,fail,close,requests,copied,parsed:()=>parsed,realm};
}
async function main(){
 const p=page();
 for(let i=0;i<164;i++)p.add('unchanged-'+i+'.js','');
 assert.equal(p.requests.length,0);
 assert.ok(vm.runInContext('RegExp!==old&&URL.canParse("https://example.org")',p.realm));
 const tag=p.add('first.js',text);p.fail(tag,false);assert.equal(p.requests.length,0);
 p.fail(tag);p.fail(tag);await until(()=>p.copied.length===1&&db.size);
 assert.equal(p.requests.length,1);assert.equal(p.parsed(),1);
 const out=p.copied[0];
 assert.ok(out.includes('static #compatInit0')&&out.includes('function dots')&&!out.includes('(?<!'));
 p.fail(p.add('alias.js',text));await until(()=>p.copied.length===2);
 assert.equal(p.parsed(),1);assert.equal(p.copied[1],out);p.close();
 const name=[...db.keys()][0],cached=db.get(name);
 assert.ok(!/https|abc|first\.js|TURBOPACK|function dots|class Test/.test(cached));
 const reload=page();reload.fail(reload.add('changed.js',text));await until(()=>reload.copied.length);
 assert.equal(reload.parsed(),0);assert.equal(reload.copied[0],out);reload.close();
 for(const opt of [{key:randomUUID()},{storage:false},{}]){
   const records=JSON.parse(cached);
   if(!Object.keys(opt).length)records[0][1]=records[0][1].replace('"block"','"dots"');
   db.set(name,JSON.stringify(records));
   const x=page(opt);x.fail(x.add('test.js',text));await until(()=>x.copied.length);
   assert.equal(x.parsed(),1);assert.equal(x.copied[0],out);x.close();
 }
 db.set(name,cached);
 const n=page();n.fail(n.add('first.js',text.replace('42','73')));
 await until(()=>n.copied.length);assert.equal(n.parsed(),1);assert.ok(n.copied[0].includes('73'));n.close();
 console.log('PASS 164 healthy filenames: no fetch, early API/watch, trusted error, memory and reload hits, changed content, modified cache, new controller and storage denied');
 const q=page();
 for(const opt of [{integrity:'test'},{type:'module'},{async:false},{isConnected:false,src:base+'q.js?v=2'},
    {src:'https://cdn.grok.com.evil.invalid/_next/static/chunks/file.js'},{src:base+'../file.js'},
    {src:base+'file.js?arg=yes'},{src:base+'space%20in.js'},{src:base+'test.js#token'}])q.fail(q.add('file.js',text,opt));
 assert.equal(q.requests.length,0);
 const bad=[
   'throw new Error();'+text, text.replace('TURBOPACK','OTHER'),sample('const decoy="static{this.a=1}";'),
   sample('class A { static { this.x=1; this.y=2 } }'),sample('class A {static {this.x=run()} }'),
   sample('const mystery=/(?<=abc)z/;'+init),sample(trim.replace(',""',',"X"')),
   sample('let j=/^[^\\u0021-\\uffff]+|(?<![^\\u0021-\\uffff])[^\\u0021-\\uffff]+$/g; j.test("a")'),
   sample(init+'const pattern=/[a]/v;'),text+'/*',text+' '.repeat(524288),
   sample(init+'document.currentScript;'),sample('class X { #compatInit0;static{this.value=1} }')
 ];
 for(const [i,v] of bad.entries())q.fail(q.add('fail-'+i+'.js',v));
 await until(()=>q.parsed()>=bad.length-1);await tick();await tick();
 assert.equal(q.copied.length,0);q.close();
 const r=page();r.fail(r.add('a.js',sample(init)));r.fail(r.add('b.js',sample(trim)));
 await until(()=>r.copied.length===2);assert.equal(r.parsed(),2);r.close();
 const z=page();z.fail(z.add('f.js',text));z.close();await tick();assert.equal(z.copied.length,0);
 console.log('PASS URL and tag gates, unsupported and malformed cases skipped, split chunks, cancellation');
}
main().catch(e=>{console.error(e.stack.slice(0,700));process.exitCode=1});
