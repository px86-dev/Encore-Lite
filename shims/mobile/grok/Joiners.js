// Compensate for one dynamically assembled Unicode expression. No changes
// to RegExp.prototype, the native matcher, or arbitrary supplied patterns.
let endJoinWatch=()=>{};
function joinPlan(data){
  const groups=data.langs.map(name=>({
    letter:'(?:(?=\\p{L})\\p{Script='+name+'})',
    mark:'(?:(?=[\\p{Mn}\\p{Mc}])\\p{Script_Extensions='+name+'})'
  }));
  const join='[\\u200C\\u200D]';
  const alternatives=groups.map(({letter,mark})=>'(?<='+letter+mark+'*'+join+')(?='+mark+'*'+letter+')');
  const target=data.head+'|'+join+'(?:'+alternatives.join('|')+')'+data.tail;
  return {target,groups,basic:data.head+data.tail};
}
function makeJoinerMatcher(R,plan){
  const result=new R(plan.basic,'gu');
  const leftOrRightMark=new R('^[\\p{Mn}\\p{Mc}]$','u');
  const sides=plan.groups.map(({letter,mark})=>[
    new R(letter+mark+'*[\\u200C\\u200D]','uy'),new R(mark+'*'+letter,'uy')
  ]);
  const nativeExec=R.prototype.exec;
  function previous(txt,i){
    const t=txt.charCodeAt(i-1);
    if(i>1 && t>=0xdc00&&t<=0xdfff){
      const h=txt.charCodeAt(i-2);
      if(h>=0xd800&&h<=0xdbff)return i-2;
    }
    return i-1;
  }
  function sameScript(txt,index){
    let start=index;
    while(start>0){
      const prior=previous(txt,start);
      if(!leftOrRightMark.test(txt.slice(prior,start)))break;
      start=prior;
    }
    if(!start)return false;
    start=previous(txt,start);
    for(const pair of sides){
      pair[0].lastIndex=start;
      if(!pair[0].test(txt)||pair[0].lastIndex!==index+1)continue;
      pair[1].lastIndex=index+1;
      return pair[1].test(txt);
    }
    return false;
  }
  // The unmodified last alternative consumes a run of controls. A valid
  // joiner takes priority over that run, capturing exactly its first code unit.
  Object.defineProperty(result,'exec',{configurable:true,writable:true,value:function exec(value){
    if(this!==result)return nativeExec.call(this,value);
    const hit=nativeExec.call(this,value);
    if(hit&&hit[1]===undefined){
      const ch=hit[0][0];
      if((ch==='\u200c'||ch==='\u200d')&&sameScript(hit.input,hit.index)){
        hit[0]=hit[1]=ch;
        this.lastIndex=hit.index+1;
      }
    }
    return hit;
  }});
  return result;
}
function startJoinWatch(){
  const R=w.RegExp;
  if(!R||typeof Proxy!=='function')return;
  try{new R('(?<=a)b');return}catch(_){}
  const data=__JOIN_DATA__;
  const plan=joinPlan(data);
  let live=true;
  const eligible=()=>{
    const sender=d.currentScript?.gwkOriginalElement||d.currentScript;
    if(sender?.src&&(!allowed(sender)||(!isChunk(urlOf(sender))&&urlOf(sender)!==base+data.filename)))return false;
    const list=d.scripts;
    if(!list)return false;
    for(let k=0;k<Math.min(1024,list.length);k++){
      const el=list[k];
      if(!el.src||!allowed(el))continue;
      const url=urlOf(el);
      if(url===base+data.filename||isChunk(url))return true;
    }
    return false;
  };
  function prefer(args){
    return live && active && args.length===2 &&
           args[1]==='gu' && args[0]===plan.target;
  }
  // The verified script calls RegExp(pattern, flags) as an ordinary function.
  // Other calls, the constructor, statics and prototype use native operations.
  const watcher=new Proxy(R,{
    apply(target,receiver,args){
      if(!prefer(args))return Reflect.apply(target,receiver,args);
      let safe=false;
      try{safe=eligible()}catch(_){}
      endJoinWatch();
      if(!safe){return Reflect.apply(target,receiver,args)}
      return makeJoinerMatcher(target,plan);
    },
    construct(target,args,ctor){
      return Reflect.construct(target,args,ctor===watcher?target:ctor);
    }
  });
  endJoinWatch=()=>{
    if(!live)return;
    live=false;
    if(w.RegExp===watcher) {
      try{w.RegExp=R}catch(_){}
    }
  };
  w.RegExp=watcher;
  w.setTimeout(endJoinWatch,30000);
}
