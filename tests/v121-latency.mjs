import {createRequire} from 'node:module';
import {join,resolve} from 'node:path';
import {mkdir,writeFile,mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
const require=createRequire(resolve(import.meta.dirname,'../engine/upstream/package.json'));
const {Client}=require('@modelcontextprotocol/sdk/client/index.js');
const {StdioClientTransport}=require('@modelcontextprotocol/sdk/client/stdio.js');
const base=await mkdtemp(join(tmpdir(),'ldc-bench-'));
const engines=process.argv.slice(2);
if(engines.length!==2) throw Error('Supply two isolated engine roots');
for(const round of [1,2,3]){
 for(const index of round===2?[1,0]:[0,1]){
  const root=resolve(engines[index]);
  const parent=resolve(root,'../..');
  if(!parent.startsWith(join(tmpdir(),'ldc-perf-'))||!['a','b'].some(x=>resolve(parent,x,'engine')===root))throw Error('Use isolated perf extracts');
  const cwd=join(root,'workspace');
  await mkdir(cwd,{recursive:true});
  await writeFile(join(cwd,'bench.txt'),'LDC isolated benchmark');
  const start=performance.now();
  const client=new Client({name:'ldc-bench',version:'1'});
  const transport=new StdioClientTransport({command:process.execPath,args:[join(root,'stdio.mjs'),'--test-run'],cwd,env:{...process.env,LOCALAPPDATA:base,CONTROL_PLANE_API_KEY:'',LOCAL_DC_TRANSPORT:'',LOCAL_DC_PROVIDER:'openai',LOCAL_DC_INSTANCE_KEY:'bench',LOCAL_DC_OBSERVABILITY:'1'},stderr:'pipe'});
  try{
   await client.connect(transport,{timeout:20000});
   const startup=performance.now()-start;
   const timings=[];
   for(let n=0;n<110;n++){
    const t=performance.now();
    const r=await client.callTool({name:'read_file',arguments:{path:join(cwd,'bench.txt')}});
    if(r.isError||!JSON.stringify(r.content).includes('LDC isolated benchmark'))throw Error('Read failed');
    if(n>=10)timings.push(performance.now()-t);
   }
   timings.sort((a,b)=>a-b);
   console.log(JSON.stringify({index,round,startup,p50:timings[49],p95:timings[94]}));
  }finally{await client.close()}
 }
}
