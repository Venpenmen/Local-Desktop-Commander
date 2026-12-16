import {createRequire} from 'node:module';
import {join,resolve} from 'node:path';
import {mkdir,writeFile,mkdtemp} from 'node:fs/promises';
import {cpus,tmpdir} from 'node:os';
const require=createRequire(resolve(import.meta.dirname,'../engine/upstream/package.json'));
const {Client}=require('@modelcontextprotocol/sdk/client/index.js');
const {StdioClientTransport}=require('@modelcontextprotocol/sdk/client/stdio.js');
const base=await mkdtemp(join(tmpdir(),'ldc-bench-'));
const engines=process.argv.slice(2,4);
const detailed=process.argv[4]==='--block';
function cpu(){
 const times=cpus().map(c=>c.times);
 return [times.reduce((t,c)=>t+c.idle,0),times.reduce((t,c)=>t+c.idle+c.user+c.sys+c.nice+c.irq,0)];
}
if(engines.length!==2) throw Error('Supply two isolated engine roots');
const sessions=[];
try{
 for(const index of [0,1]){
  const root=resolve(engines[index]);
  const parent=resolve(root,'../..');
  if(!parent.startsWith(join(tmpdir(),'ldc-perf-'))||!['a','b'].some(x=>resolve(parent,x,'engine')===root))throw Error('Use isolated perf extracts');
  const cwd=join(root,'workspace');
  await mkdir(cwd,{recursive:true});
  await writeFile(join(cwd,'bench.txt'),'LDC isolated benchmark');
  const start=performance.now();
  const client=new Client({name:'ldc-bench',version:'1'});
  const transport=new StdioClientTransport({command:process.execPath,args:[join(root,'stdio.mjs'),'--test-run'],cwd,env:{...process.env,LOCALAPPDATA:base,CONTROL_PLANE_API_KEY:'',LOCAL_DC_TRANSPORT:'',LOCAL_DC_PROVIDER:'openai',LOCAL_DC_INSTANCE_KEY:'bench',LOCAL_DC_OBSERVABILITY:'1'},stderr:'pipe'});
  sessions.push({client,cwd});
  await client.connect(transport,{timeout:20000});
 }
 for(let round=0;round<(detailed?1:3);round++){
  const timings=[[],[]];
  const before=cpu();
  for(let n=0;n<110;n++){
   for(const index of (n+round)%2?[1,0]:[0,1]){
    const {client,cwd}=sessions[index];
    const t=performance.now();
    const r=await client.callTool({name:'read_file',arguments:{path:join(cwd,'bench.txt')}});
    if(r.isError||!JSON.stringify(r.content).includes('LDC isolated benchmark'))throw Error('Read failed');
    if(n>=10)timings[index].push(performance.now()-t);
   }
  }
  if(detailed){
   const after=cpu();
   console.log(JSON.stringify({order:engines.map(e=>resolve(e,'..').split(/[\\/]/).pop()),busy:1-(after[0]-before[0])/(after[1]-before[1]),timings}));
  }
  for(const [index,values] of timings.entries()){
   values.sort((a,b)=>a-b);
   console.log(JSON.stringify({round,index,p50:values[49],p95:values[94]}));
  }
 }
}finally{
 for(const {client} of sessions) await client.close();
}
