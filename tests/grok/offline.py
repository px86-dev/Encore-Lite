"""Build the macOS test host in an explicit directory. The fixture uses no Grok program."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys

repo = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(repo / 'scripts'))
import grok_web

out = Path(sys.argv[1]).resolve()
out.mkdir(exist_ok=True, parents=True)
grok_web.write_header(out)
mock = """delete Promise.withResolvers;delete RegExp.escape;window.keepConsole=console.error;
window.oldR=window.RegExp=new Proxy(RegExp,{
 construct(t,a,n){if(String(a[0]).includes('(?<='))throw new SyntaxError('unsupported');return Reflect.construct(t,a,n)},
 apply(t,x,a){if(String(a[0]).includes('(?<='))throw new SyntaxError('unsupported');return Reflect.apply(t,x,a)}
});"""
join = json.loads((grok_web.GROK / 'Joiner.json').read_text())
parts = []
for lang in join['langs']:
    letter = r'(?:(?=\p{L})\p{Script=' + lang + '})'
    mark = r'(?:(?=[\p{Mn}\p{Mc}])\p{Script_Extensions=' + lang + '})'
    parts.append('(?<=' + letter + mark + r'*[\u200C\u200D])(?=' + mark + '*' + letter + ')')
pattern = join['head'] + r'|[\u200C\u200D](?:' + '|'.join(parts) + ')' + join['tail']


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


assert digest(pattern) == 'c1a343cff2e63f8af3abfbec7a311bb2682984c0669c0cda0a4357e047aac4bf'
js = r"""window.runs=(window.runs||0)+1;
window.originalOK=document.currentScript.gwkOriginalElement.src==='data:text/javascript,)';
const rx=RegExp(PLACEHOLDER,'gu');
window.joinOK=RegExp===window.oldR&&'ب\u200Dب👩‍🚀a\u200Db'.replace(rx,(m,g)=>g||'')==='ب\u200Dب👩‍🚀ab'&&
  RegExp.escape('a-b')==='\\x61\\x2db'&&!!Promise.withResolvers();""".replace('PLACEHOLDER', json.dumps(pattern))
rules = json.loads((grok_web.GROK / 'Rules.json').read_text())
replacement = [dict(filename=')', size=1, hash=digest(')'), edits=[[0, 1, js]], output=digest(js))]
fixture = grok_web.page_script().replace(json.dumps(rules, separators=(',', ':')), json.dumps(replacement))
assert 'PLACEHOLDER' not in fixture and 'window.runs' in fixture
fixture = fixture.replace('https://cdn.grok.com/_next/static/chunks/', 'data:text/javascript,').replace(join['filename'], ')')
# WebKit emits a real parse error for the synthetic data: script. The
# second read returns an entirely local renamed Turbopack fixture, never an
# upstream program. Force old RegExp behavior for both forms of lookbehind.
mock=mock.replace("includes('(?<=')","includes('(?<')")
sample=r"""(globalThis.TURBOPACK||(globalThis.TURBOPACK=[])).push([
  "object"===typeof document?document.currentScript:void 0, 101, ctx=>{
    class Widget { static { this.flag=1 } }
    const value="a.. ";
    window.runs=(window.runs||0)+Widget.flag;
    window.joinOK=value.replace(/(?<![.\s])[.\s]+$/,"")==="a"&&!!Promise.withResolvers;
  }
]);"""
new_mock = mock + """
window.TURBOPACK = {push(entry){
  window.originalOK=entry[0].src==='data:text/javascript,)';
  entry[2]({});
}};
window.fetch=async u=>{
  const response=new Response(SAMPLE,{headers:{'Content-Type':'application/javascript'}});
  Object.defineProperty(response,'url',{value:u});
  return response;
};
""".replace('SAMPLE',json.dumps(sample))
adaptive=grok_web.page_script().replace('https://cdn.grok.com/_next/static/chunks/', 'data:text/javascript,')
adaptive=adaptive.replace("const isChunk=url=>", "const isChunk=url=>url===base+')'||")
assert "url===base+')'" in adaptive
(out / 'Fixture.inc').write_text('static NSString *const Fixture = @' + json.dumps(fixture) + ';\n'
                                'static NSString *const NewFixture = @' + json.dumps(adaptive) + ';\n'
                                'static NSString *const NewMock = @' + json.dumps(new_mock) + ';\n'
                                'static NSString *const Mock = @' + json.dumps(mock) + ';\n')
subprocess.run(['xcrun', '--sdk', 'macosx', 'clang', '-target', 'arm64-apple-macos14.0', '-Wall', '-Werror',
                '-O2', '-fobjc-arc', '-iquote', out, '-framework', 'Foundation', '-framework', 'AppKit',
                '-framework', 'WebKit', repo / 'tests/grok/Host.m', '-o', out / 'GrokHost'], check=True)
