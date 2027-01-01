// Run only when updating the vendored parser. Uses local acorn 8.19.2 and esbuild 0.25.12.
const {buildSync,version}=require('esbuild');
const fs=require('node:fs'), assert=require('node:assert/strict');
assert.equal(version,'0.25.12');
assert.equal(require('acorn').version,'8.19.2');
const bundle=buildSync({stdin:{contents:'export {parse} from "acorn"',resolveDir:__dirname},
  nodePaths:require.resolve.paths('acorn'),write:false,bundle:true,platform:'browser',define:{console:'undefined'},
  format:'iife',globalName:'acornCore',target:'safari16.3',minify:true,charset:'ascii',legalComments:'none'});
const license=fs.readFileSync(__dirname+'/LICENSE','utf8');
fs.writeFileSync(__dirname+'/parse.js','/*! Acorn 8.19.2\n'+license+'*/\n'+bundle.outputFiles[0].text);
