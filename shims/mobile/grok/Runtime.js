// Only fill missing methods in this page when Grok Next.js chunks are present.
function setupEscape(){
  const R=w.RegExp;
  if(!R || 'escape' in R)return;
  const hex=c=>'\\x'+c.toString(16).padStart(2,'0');
  const syntax='^$\\.*+?()[]{}|/';
  const punctuation=',-=<>#&!%:;@~\'"`';
  const controls=['\\t','\\n','\\v','\\f','\\r'];
  const fn=({escape(input){

    if(typeof input!=='string')throw new TypeError('Expected a string');
    let out='';
    for(const ch of input){
      const c=ch.codePointAt(0);
      if(!out&&((c>=48&&c<=57)||(c>=65&&c<=90)||(c>=97&&c<=122)))out+=hex(c);
      else if(syntax.includes(ch))out+='\\'+ch;
      else if(c>=9&&c<=13)out+=controls[c-9];
      else if(punctuation.includes(ch)||/\s/.test(ch)||(c>=0xd800&&c<=0xdfff)){
        out+=c<=255?hex(c):'\\u'+c.toString(16).padStart(4,'0');
      }else out+=ch;
    }
    return out;
  }}).escape;
  Object.defineProperty(R,'escape',{value:fn,configurable:true,writable:true,enumerable:false});
}

function standardAPIs(){
  setupEscape();
  function add(target,key,fn) {
    if(!target||key in target)return;
    try { Object.defineProperty(target,key,{value:fn,configurable:true,writable:true,enumerable:false}) } catch(_){}
  }
  const U=w.URL;
  add(w.Promise,'withResolvers',function withResolvers(){

    let resolve,reject;
    const promise=new this((res,rej)=>{
      if(resolve!==undefined||reject!==undefined)throw new TypeError();
      resolve=res;reject=rej;
    });
    if(typeof resolve!=='function'||typeof reject!=='function')throw new TypeError();
    return {promise,resolve,reject};
  });
  add(w.Promise,'try',function attempt(fn,...args){

    return new this((resolve,reject)=>{try{resolve(fn(...args))}catch(err){reject(err)}});
  });
  function parseURL(input,base) {
    // Conversion errors (e.g. Symbol) should still surface to the caller.
    if(typeof input==='symbol'||typeof base==='symbol')throw new TypeError();
    const url=String(input), root=base===undefined?undefined:String(base);
    try{return root===undefined?new U(url):new U(url,root)}catch(_){return null}
  }
  add(U,'canParse',function canParse(input,base=undefined){
    if(!arguments.length)throw new TypeError();
    return parseURL(input,base)!==null;
  });
  add(U,'parse',function parse(input,base=undefined){
    if(!arguments.length)throw new TypeError();
    return parseURL(input,base);
  });
  function group(items,fn,asMap) {
    if(typeof fn!=='function')throw new TypeError();
    const groups=asMap?new Map():Object.create(null);
    let index=0;
    for(const item of items){
      let k=fn(item,index++);
      if(asMap){
        if(!groups.has(k))groups.set(k,[]);
        groups.get(k).push(item);
      }else{
        if(typeof k!=='string'&&typeof k!=='symbol')k=Reflect.ownKeys({[k]:1})[0];
        if(!groups[k])groups[k]=[];
        groups[k].push(item);
      }
    }
    return groups;
  }
  add(w.Object,'groupBy',function groupBy(items,fn){return group(items,fn,false)});
  add(w.Map,'groupBy',function groupBy(items,fn){return group(items,fn,true)});
  function asString(s){
    if(s==null||typeof s==='symbol')throw new TypeError();
    return String(s);
  }
  const str=w.String&&w.String.prototype;
  add(str,'toWellFormed',function toWellFormed(){

    return asString(this).replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\uD800-\uDFFF]/g,x=>x.length===2?x:'\uFFFD');
  });
  add(str,'isWellFormed',function isWellFormed(){

    const s=asString(this);
    for(let i=0;i<s.length;i++){
      const c=s.charCodeAt(i);
      if(c<0xD800||c>0xDFFF)continue;
      if(c>=0xDC00||++i>=s.length)return false;
      const next=s.charCodeAt(i);
      if(next<0xDC00||next>0xDFFF)return false;
    }
    return true;
  });
}
