// Read-only MCP inspection for the isolated GUI instance. No tools/call.
import fs from 'node:fs/promises';
import path from 'node:path';
import { createRequire } from 'node:module';
import { compareTools } from './tool-diff.mjs';
import { collectToolNames } from './tool-catalog.mjs';
const workspace = process.cwd();
const require = createRequire(path.join(workspace, 'engine/upstream/package.json'));
const { Client } = require('@modelcontextprotocol/sdk/client/index.js');
const { StdioClientTransport } = require('@modelcontextprotocol/sdk/client/stdio.js');
const { StreamableHTTPClientTransport } = require('@modelcontextprotocol/sdk/client/streamableHttp.js');
const result = { schema: 1, status: 'unavailable', actual: [], expected: [], missing: [],
  extra: [], counts: { actual: null, expected: null }, checkedUtc: new Date().toISOString(),
  endpoint: null, layers: { engine: 'unverified', mcp: 'unverified',
    transport: 'not_applicable', client: 'unverified' }, http: {},
  control: {}, error: null };
let actualClient, expectedClient, filesClient;
result.fileCatalog = [];
const local = value => {
  const u = new URL(value);
  if (u.protocol !== 'http:' || u.hostname !== '127.0.0.1' || u.username || u.password ||
      !Number.isInteger(+u.port) || +u.port < 1 || +u.port > 65535) throw Error('LOCAL_ENDPOINT_INVALID');
  return u;
};
async function health(base, endpoint) {
  try {
    const url=local(new URL(endpoint,base).href);
    const r=await fetch(url, {signal: AbortSignal.timeout(2500),redirect:'error'});
    let data=null;
    if(endpoint.startsWith('health/')) data=await r.json().catch(()=>null);
    return {code:r.status,data};
  } catch { return {code:null,data:null}; }
}
const fail = e => String(e?.message||e||'MCP_DIAGNOSTIC_FAILED').slice(0,180);
try {
  const line=await new Promise((resolve,reject)=>{
    let input='';process.stdin.setEncoding('utf8');
    process.stdin.on('data',x=>{input+=x;if(input.length>8192) reject(Error('INPUT_TOO_LARGE'));});
    process.stdin.on('end',()=>resolve(input));
    process.stdin.on('error',reject);
  });
  const config=JSON.parse(line);
  if(config.schema!==1 || typeof config.instance!=='string' ||
    !/^[a-zA-Z0-9_.-]{1,128}$/.test(config.instance) ||
    (config.transport==='local-dev' && config.instance!=='gui') ||
    !['local-dev','openai'].includes(config.transport) ||
    !['files','terminal'].includes(config.mode) || !Number.isSafeInteger(config.pid) ||
    config.pid<1 || config.state!=='running' ||
    (config.transport==='openai' && !/^\d{15,19}$/.test(String(config.birth||''))))
    throw Error('INSTANCE_NOT_ELIGIBLE');
  result.layers.engine='ready';
  // Independent catalog from installed engine version; never assume 14/21 identities.
  const engine=path.join(workspace,'engine/stdio.mjs');
  expectedClient=new Client({name:'ldc-gui-expected',version:'1.0'});
  await expectedClient.connect(new StdioClientTransport({command:process.execPath,
    args:[engine,'--test-run',...(config.mode==='terminal'?['--terminal']:[])],
    env:{...process.env, CONTROL_PLANE_API_KEY:'',LOCAL_DC_TRANSPORT:'',LOCAL_DC_TUNNEL_TERMINAL:''},
    stderr:'ignore'}),{timeout:12000});
  result.expected=await collectToolNames(expectedClient,12000);
  if(result.expected.length===0)throw Error('ENGINE_TOOL_CATALOG_EMPTY');
  result.counts.expected=result.expected.length;
  if(config.mode==='files') result.fileCatalog=result.expected;
  else {
    filesClient=new Client({name:'ldc-gui-file-catalog',version:'1.0'});
    await filesClient.connect(new StdioClientTransport({command:process.execPath,
      args:[engine,'--test-run'],
      env:{...process.env,CONTROL_PLANE_API_KEY:'',LOCAL_DC_TRANSPORT:'',LOCAL_DC_TUNNEL_TERMINAL:''},
      stderr:'ignore'}),{timeout:12000});
    result.fileCatalog=await collectToolNames(filesClient,12000);
  }
  const hosted=config.transport==='openai';
  let url=null, healthBase;
  if(hosted){
    const runtime=path.join(workspace,'engine/runtime');
    const pidText=(await fs.readFile(path.join(runtime,'tunnel.pid'),'utf8')).trim();
    if(pidText!==String(config.pid))throw Error('HOSTED_PID_MISMATCH');
    const birthMs=Number((BigInt(config.birth)-621355968000000000n)/10000n);
    const healthFile=path.join(runtime,'health.url');
    const stat=await fs.stat(healthFile);
    if(!Number.isFinite(birthMs)||Math.abs(stat.mtimeMs-birthMs)>10000)
      throw Error('HOSTED_HEALTH_STALE');
    const healthUrl=local((await fs.readFile(healthFile,'utf8')).trim());
    healthBase=new URL('/',healthUrl);
  }else{
    const settings=JSON.parse(await fs.readFile(path.join(workspace,'engine/runtime/proxy-url.json'),'utf8'));
    url=local(settings.mcp_url);
    const hu=local(settings.health_url);
    result.endpoint=url.href;
    healthBase=new URL('/',hu);
  }
  const [alive,ready,control,mcp]=await Promise.all([
    health(healthBase,'healthz'),health(healthBase,'readyz'),
    health(healthBase,'health/control-plane'),health(healthBase,'health/mcp')
  ]);
  result.http={healthz:alive.code,readyz:ready.code,mcp:mcp.code};
  result.layers.engine=alive.code===200&&ready.code===200?'ready':'degraded';
  const ctl=control.data;
  result.control={status: ctl?.status||null, state:ctl?.state||null,
    pollFailures:Number.isFinite(ctl?.details?.consecutive_failures)?
       ctl.details.consecutive_failures:null,
    mcpState:mcp.data?.state||null,
    mcpObservedCount:Number.isInteger(mcp.data?.details?.tools_list?.retained_count)?
       mcp.data.details.tools_list.retained_count:null,
    mcpObservedComplete:mcp.data?.details?.tools_list?.complete===true};
  if(hosted){
    result.layers.transport=control.code===200 && ctl?.status==='ok' &&
      ctl?.state==='polling' ? 'ready' : 'degraded';
    const observed=mcp.data?.details?.tools_list;
    const hasCompleteSnapshot=mcp.code===200 && observed?.complete===true;
    if(hasCompleteSnapshot){
      if(!Array.isArray(observed.tool_names) ||
        observed.tool_names.length!==observed.retained_count ||
        !observed.tool_names.every(x=>typeof x==='string'&&/^[a-zA-Z][a-zA-Z0-9_-]{0,127}$/.test(x)))
        throw Error('HOSTED_TOOL_CATALOG_INVALID');
      result.actual=observed.tool_names;
      result.discoverySource='tunnel-snapshot';
      result.remoteCatalogStatus='complete';
      result.observedAt=observed.observed_at||null;
    }else{
      // stdio transports may intentionally skip the Tunnel-side MCP probe.
      // The independently queried engine catalog is real tools/list output,
      // but it is NOT evidence of the remote client's discovered catalog.
      result.actual=[...result.expected];
      result.discoverySource='local-engine';
      result.remoteCatalogStatus=mcp.code===200?'incomplete':'unavailable';
      result.status='catalog-only';
      result.layers.mcp='catalog-only';
    }
    // Runtime-owned tool audit proves an execution was observed, not the identity
    // of an official remote client. Do not turn this into remote PASS.
    try {
      const auditFile=await fs.open(path.join(workspace,'engine/runtime/claude_tool_call.log'),'r');
      let tail;
      try {
        const stat=await auditFile.stat();
        const size=Math.min(stat.size,32768);
        const buffer=Buffer.alloc(size);
        await auditFile.read(buffer,0,size,stat.size-size);
        tail=buffer.toString('utf8').split(/\r?\n/);
      }finally{await auditFile.close();}
      const birthMs=Number((BigInt(config.birth)-621355968000000000n)/10000n);
      const recent=tail.map(line=>Date.parse(line.split(' | ')[0])).filter(t=>
        Number.isFinite(t)&&t>=birthMs&&t<=Date.now()+1000);
      if(recent.length){result.layers.client='observed';result.clientObservedAt=new Date(Math.max(...recent)).toISOString();}
    }catch{}
  }else{
    actualClient=new Client({name:'ldc-gui-diagnostics',version:'1.0'});
    await actualClient.connect(new StreamableHTTPClientTransport(url),{timeout:12000});
    result.actual=await collectToolNames(actualClient,12000);
  }
  result.counts.actual=result.actual.length;
  if(result.status!=='catalog-only'){
    const difference=compareTools(result.expected,result.actual);
    result.missing=difference.missing;
    result.extra=difference.extra;
    result.status=difference.equal?'ok':'mismatch';
    result.layers.mcp=result.status==='ok'?'ready':'mismatch';
  }else{
    result.missing=[];
    result.extra=[];
  }
} catch(e) {
  result.status='unavailable';result.error=fail(e);
  result.layers.mcp='failed';
} finally {
  try {await actualClient?.close();} catch{}
  try {await expectedClient?.close();} catch{}
  try {await filesClient?.close();} catch{}
  process.stdout.write(JSON.stringify(result)+'\n');
}
