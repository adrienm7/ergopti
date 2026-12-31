// pack.cjs <checkout> <file name without .ahk> <out.jsonl.gz>
// Last verdict line of each key of the file, preceded by the « judge » lines it refers to:
// cache.cjs drops a verdict whose judges it never read.
const fs=require('fs'),z=require('zlib'),p=require('path'),rl=require('readline');
const [root,name,out]=process.argv.slice(2);
const crypto=require('crypto');
const idOf=(j)=>crypto.createHash('sha256').update(j.join('\0')).digest('hex').slice(0,16);
const prefix=`windows:apps/ergoptia/src/windows/settings/engine/migration/${name}.ahk:${process.argv[5]||""}`;
(async()=>{const dir=p.join(root,'.mutation-cache'),judges=new Map(),rows=[];
for(const f of fs.readdirSync(dir).filter(f=>f.endsWith('.jsonl')))
 for await(const l of rl.createInterface({input:fs.createReadStream(p.join(dir,f))})){let r;try{r=JSON.parse(l)}catch{continue}
  if(r.judge)judges.set(idOf(r.judge),l);else if(r.key?.startsWith(prefix))rows.push([l,r]);}
const need=new Set(rows.flatMap(([,r])=>r.value.judges||[]));
const missing=[...need].filter(i=>!judges.has(i));if(missing.length)throw Error('missing judges '+missing.length);
const text=[...[...need].map(i=>judges.get(i)),...rows.map(([l])=>l)].join('\n')+'\n';
fs.writeFileSync(out,z.gzipSync(text,{level:9}));
const st={};for(const [,r] of new Map(rows.map(([l,r])=>[r.key,[l,r]])).values())st[r.value.state]=(st[r.value.state]||0)+1;
console.log(prefix,rows.length,'verdict lines',need.size,'judge lines',JSON.stringify(st),fs.statSync(out).size,'bytes');})();
