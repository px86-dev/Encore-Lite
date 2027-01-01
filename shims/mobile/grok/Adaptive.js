// Parse only failed, public, classic Grok chunks. Never evaluate source to test syntax.
// The parser is private to the closure and only initialized on the slow path.
let parseChunk;
function loadParser(){
  /*ACORN*/
  return text=>acornCore.parse(text,{ecmaVersion:2022,sourceType:'script'});
}
const patterns=__PATTERNS__;
const helpers=__HELPERS__;
function requireShape(ok){if(!ok)throw new Error('Unsupported chunk')}
const is=(n,type)=>n&&n.type===type;
const ident=(n,name)=>is(n,'Identifier')&&n.name===name;
const literal=(n,v)=>is(n,'Literal')&&n.value===v;
const member=(n,name)=>is(n,'MemberExpression')&&!n.computed&&!n.optional&&ident(n.property,name);
const method=(n,name,count)=>is(n,'CallExpression')&&!n.optional&&member(n.callee,name)&&n.arguments.length===count;
const arrow=(n,size)=>is(n,'ArrowFunctionExpression')&&!n.async&&n.params.length===size&&n.params.every(p=>is(p,'Identifier'));
function walk(n,visit,ancestors=[]){
  if(!n||typeof n.type!=='string')return;
  requireShape(ancestors.length<384);
  visit(n,ancestors);
  ancestors.push(n);
  for(const k of Object.keys(n)){
    const child=n[k];
    if(Array.isArray(child)){for(const sub of child)if(sub&&sub.type)walk(sub,visit,ancestors)}
    else if(child&&child.type)walk(child,visit,ancestors);
  }
  ancestors.pop();
}
// Only accept the known Turbopack registration envelope and optional debug-ID IIFE.
// A script that already ran and threw a runtime error must not be started again.
function registration(tree){
  const items=[];
  for(const st of tree.body){
    if(is(st,'EmptyStatement'))continue;
    requireShape(is(st,'ExpressionStatement'));
    if(is(st.expression,'SequenceExpression'))items.push(...st.expression.expressions);
    else items.push(st.expression);
  }
  const push=items.pop();
  requireShape(method(push,'push',1)&&items.length<=1);
  if(items.length){
    const item=items[0];
    const call=is(item,'UnaryExpression')&&item.operator==='!'?item.argument:item;
    requireShape(is(call,'CallExpression')&&!call.optional&&!call.arguments.length&&
      is(call.callee,'FunctionExpression')&&!call.callee.async&&!call.callee.generator&&!call.callee.params.length);
    const body=call.callee.body.body;
    requireShape(body.length===1&&is(body[0],'TryStatement')&&!body[0].finalizer&&
                 body[0].handler?.body.body.length===0);
    const statements=body[0].block.body;
    requireShape(statements.length===2&&is(statements[0],'VariableDeclaration')&&
                 statements[0].declarations.length===2&&is(statements[1],'ExpressionStatement'));
    const debug=statements[1].expression;
    requireShape(is(debug,'LogicalExpression')&&debug.operator==='&&'&&
       is(debug.right,'AssignmentExpression')&&debug.right.operator==='='&&
       is(debug.right.right,'Literal')&&/^[0-9a-f-]{36}$/i.test(debug.right.right.value)&&
       member(debug.right.left.object?.left,'_debugIds'));
  }
  const target=push.callee.object;
  const pack=n=>member(n,'TURBOPACK')&&ident(n.object,'globalThis');
  requireShape(is(target,'LogicalExpression')&&target.operator==='||'&&pack(target.left)&&
    is(target.right,'AssignmentExpression')&&target.right.operator==='='&&pack(target.right.left)&&
    is(target.right.right,'ArrayExpression')&&!target.right.right.elements.length);
  const arr=push.arguments[0];
  requireShape(is(arr,'ArrayExpression')&&arr.elements.length>=3);
  const tag=arr.elements[0];
  const typeOfDoc=n=>is(n,'UnaryExpression')&&n.operator==='typeof'&&ident(n.argument,'document');
  const test=tag?.test;
  requireShape(is(tag,'ConditionalExpression')&&is(test,'BinaryExpression')&&['==','==='].includes(test.operator)&&
    ((typeOfDoc(test.left)&&literal(test.right,'object'))||(typeOfDoc(test.right)&&literal(test.left,'object')))&&
    member(tag.consequent,'currentScript')&&ident(tag.consequent.object,'document')&&
    is(tag.alternate,'UnaryExpression')&&tag.alternate.operator==='void'&&literal(tag.alternate.argument,0));
  let ids=0;
  for(const n of arr.elements.slice(1)){
    if(is(n,'Literal')&&Number.isSafeInteger(n.value)&&n.value>=0){ids++;continue}
    requireShape(ids&&is(n,'ArrowFunctionExpression')&&!n.async&&is(n.body,'BlockStatement')&&
                 n.params.every(p=>is(p,'Identifier')));
    ids=0;
  }
  requireShape(!ids);
  return tag.consequent;
}

function patternEdits(n,stack,add){
  const p=stack.at(-1);
  const key=Object.keys(patterns).find(k=>patterns[k]===n.raw);
  requireShape(key);
  if(key==='ascii'&&is(p,'VariableDeclarator')){
    // Same local binding, declared once and referenced only as str.replace(binding,"").
    const scope=stack.at(-3);
    requireShape(is(scope,'BlockStatement')&&p.init===n&&is(p.id,'Identifier'));
    let call=null;
    walk(scope,(v,path)=>{
      if(v===p.id||!ident(v,p.id.name))return;
      const par=path.at(-1);
      if((is(par,'MemberExpression')&&par.property===v&&!par.computed)||
         (is(par,'Property')&&par.key===v&&!par.computed&&!par.shorthand))return;
      requireShape(!call&&method(par,'replace',2)&&par.arguments[0]===v&&literal(par.arguments[1],'')&&
                   is(par.callee.object,'Identifier'));
      call=par;
    });
    requireShape(call&&call.start>n.end);
    add('ascii',n);
    add('trimUse',call,call.arguments[0],call.callee.object);
    return;
  }
  requireShape(method(p,'replace',2)&&p.arguments[0]===n);
  const arg=p.arguments[1],obj=p.callee.object;
  if(key==='dots'||key==='ascii'){
    requireShape(literal(arg,'')&&is(obj,'Identifier'));
    add(key==='dots'?'dots':'trimDirect',p,obj);
  }else if(key==='fences'){
    requireShape(is(obj,'Identifier')&&arrow(arg,1)&&is(arg.body,'SequenceExpression')&&arg.body.expressions.length===2);
    const [emit,value]=arg.body.expressions;
    requireShape(method(emit,'push',1)&&ident(emit.arguments[0],arg.params[0].name)&&
      is(emit.callee.object,'Identifier')&&is(value,'TemplateLiteral')&&value.expressions.length===1&&
      value.quasis[0].value.cooked==='<<CODE_BLOCK_'&&value.quasis[1].value.cooked==='>>');
    const index=value.expressions[0];
    requireShape(is(index,'BinaryExpression')&&index.operator==='-'&&literal(index.right,1)&&
      member(index.left,'length')&&ident(index.left.object,emit.callee.object.name));
    add(key,p,obj,arg);
  }else{
    if(key==='slash')requireShape(literal(arg,'\\$1'));
    else requireShape(key==='dollars'&&arrow(arg,2)&&is(arg.body,'TemplateLiteral')&&arg.body.expressions.length===1&&
         ident(arg.body.expressions[0],arg.params[1].name)&&arg.body.quasis[0].value.cooked==='\\( '&&
         arg.body.quasis[1].value.cooked===' \\)');
    add(key,{start:n.start,end:arg.end});
  }
}

function analyze(src){
  requireShape(src.includes('TURBOPACK')&&src.includes('currentScript')&&
    (src.includes('(?<')||/static\s*\{/.test(src)));
  if(!parseChunk)parseChunk=loadParser();
  const tree=parseChunk(src),tag=registration(tree);
  const edits=[];
  function add(kind,node,...parts){
    requireShape(edits.length<48);
    edits.push([kind,node.start,node.end,...parts.flatMap(p=>[p.start,p.end])]);
  }
  let blocks=0,unsupported=false;
  walk(tree,(n,stack)=>{
    if(is(n,'PrivateIdentifier'))requireShape(!n.name.startsWith('compatInit'));
    if(member(n,'currentScript')&&ident(n.object,'document'))requireShape(n===tag);
    if(is(n,'StaticBlock')){
      // Preserve assignment semantics, class initialization order and this.
      const x=n.body[0]?.expression;
      requireShape(n.body.length===1&&is(n.body[0],'ExpressionStatement')&&
        is(x,'AssignmentExpression')&&x.operator==='='&&is(x.left,'MemberExpression')&&
        !x.left.computed&&is(x.left.object,'ThisExpression')&&is(x.left.property,'Identifier')&&
        ['MemberExpression','Literal','Identifier','ArrowFunctionExpression','ObjectExpression'].includes(x.right.type));
      edits.push(['block',n.start,n.end,x.start,x.end,blocks++]);
      requireShape(blocks<=20);
      unsupported=true;
    }else if(n.regex){
      if(/\(\?<[!=]/.test(n.regex.pattern)){
        // Acorn sets value to null iff this WebKit cannot construct the real expression.
        requireShape(n.value===null);
        patternEdits(n,stack,add);
        unsupported=true;
      }else requireShape(n.value!==null);
    }else if(method(n,'toWellFormed',0)&&method(n.callee.object,'slice',2)){
      const s=n.callee.object;
      if(is(s.callee.object,'Identifier')&&literal(s.arguments[0],0)&&is(s.arguments[1],'Identifier'))add('utf',n,s);
    }
  });
  requireShape(unsupported);
  add('tag',tag);
  return edits.sort((a,b)=>b[1]-a[1]);
}

// Only local operations and numeric input spans can be cached. No source or
// replacement text is ever read from Web Storage.
function applyPlan(src,edits){
  requireShape(Array.isArray(edits)&&edits.length>=2&&edits.length<=48);
  let end=src.length;
  const chunks=[];
  for(const edit of edits){
    const [kind,start,stop,a,b,c,e]=edit;
    requireShape(edit.slice(1).every(Number.isSafeInteger)&&0<=start&&start<stop&&stop<=end);
    const part=(l,r)=>{
      requireShape(start<=l&&l<r&&r<=stop);
      return src.slice(l,r);
    };
    let replacement;
    switch(kind){
      case 'tag':replacement='document.currentScript.gwkOriginalElement';break;
      case 'block':replacement='static #compatInit'+c+'=('+part(a,b)+');';break;
      case 'fences':replacement=helpers.fences+'('+part(a,b)+','+part(c,e)+')';break;
      case 'trimUse':replacement=part(a,b)+'('+part(c,e)+')';break;
      case 'trimDirect':replacement='('+helpers.ascii+')('+part(a,b)+')';break;
      case 'dots':case 'utf':replacement=helpers[kind]+'('+part(a,b)+')';break;
      case 'ascii':case 'slash':case 'dollars':replacement=helpers[kind];break;
      default:throw new Error('Invalid operation');
    }
    chunks.push(src.slice(stop,end),replacement);
    end=start;
  }
  chunks.push(src.slice(0,end));
  return chunks.reverse().join('');
}
function validateOutput(source){
  // ES2022 parser, plus the old engine's own RegExp compilation verdict.
  walk(parseChunk(source),n=>{
    requireShape(n.type!=='StaticBlock'&&(!n.regex||(n.value!==null&&!/\(\?<[!=]/.test(n.regex.pattern))));
  });
}
