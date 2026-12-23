import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';

const root='models/kokoro';
const revision='1939ad2a8e416c0acfeecc08a694d14ef25f2231';
const url='https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/'+revision;
async function digest(file){
  const hash=createHash('sha256');
  for await(const chunk of fs.createReadStream(file)) hash.update(chunk);
  return hash.digest('hex');
}
for(const [name,expected] of Object.entries(JSON.parse(fs.readFileSync('voice-files.json')))){
  const file=path.join(root,name);
  if(fs.existsSync(file)&&await digest(file)===expected) continue;
  fs.mkdirSync(path.dirname(file),{recursive:true});
  console.log('Downloading '+name);
  execFileSync('/usr/bin/curl',['-fL','--retry','3',url+'/'+name,'-o',file+'.part'],{stdio:'inherit'});
  if(await digest(file+'.part')!==expected) throw Error('Incomplete or changed model file: '+name);
  fs.renameSync(file+'.part',file);
}
console.log('Natural voices verified. Restart Folio to enable them.');
