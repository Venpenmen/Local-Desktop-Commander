// Read-only integration probe. Pass an isolated, already-running GUI RC installation root.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
const sourceRoot=fileURLToPath(new URL('..',import.meta.url));
const root=process.argv[2]&&path.resolve(process.argv[2]);
if(!root || root===sourceRoot)throw Error('REQUIRE_SEPARATE_RUNNING_RC_ROOT');
const pid=Number(fs.readFileSync(path.join(root,'engine/runtime/tunnel.pid'),'utf8').trim());
assert(Number.isInteger(pid)&&pid>0,'valid RC tunnel pid');
const script='$p=Get-CimInstance Win32_Process -Filter "ProcessId='+pid+'";'+
  'if(!$p){exit 7}; $expected=Join-Path '+("'"+root.replaceAll("'","''")+"'")+' "transports\\openai\\bin\\tunnel-client.exe";'+
  'if($p.ExecutablePath -ne $expected){exit 8}; ([datetime]$p.CreationDate).ToUniversalTime().Ticks';
const ps=spawnSync('powershell.exe',['-NoProfile','-NonInteractive','-Command',script],
  {encoding:'utf8',windowsHide:true,timeout:10000});
assert.equal(ps.status,0,'RC PID must belong to candidate tunnel executable');
const birth=ps.stdout.trim().split(/\r?\n/).at(-1).trim();
assert(/^\d{15,19}$/.test(birth),'valid RC birth');
const base={schema:1,instance:'gui',transport:'openai',mode:'terminal',pid,birth,state:'running'};
function probe(obj){
  const run=spawnSync(process.execPath,[path.join(sourceRoot,'gui/mcp-inspect.mjs')],{
    cwd:root,input:JSON.stringify(obj)+'\n',encoding:'utf8',timeout:50000,windowsHide:true});
  assert.equal(run.status,0,run.stderr||'probe child failure');
  return JSON.parse(run.stdout);
}
function check(ok,label){assert(ok,label);console.log('PASS '+label);}
const result=probe(base);
check(result.status==='ok' && result.counts.actual===21 && result.counts.expected===21,
  'real hosted terminal 21/21 tool names');
check(result.layers.engine==='ready' && result.layers.mcp==='ready' &&
  result.layers.transport==='ready','real hosted L1-L3 healthy');
check(result.layers.client==='observed' || result.layers.client==='unverified',
  'L4 audit cannot assert official client identity');
check(!result.endpoint && result.http.healthz===200,
  'hosted loopback port is not advertised as a client endpoint');
const changed=probe({...base,pid:pid+1});
check(changed.status==='unavailable'&&changed.error.includes('HOSTED_PID_MISMATCH'),
  'forged PID refused');
const stale=probe({...base,birth:String(BigInt(birth)+1000000000n)});
check(stale.status==='unavailable'&&stale.error.includes('HOSTED_HEALTH_STALE'),
  'stale health PID/birth rejected');
const wrongMode=probe({...base,mode:'files'});
check(wrongMode.status==='mismatch' && wrongMode.counts.actual===21 &&
  wrongMode.counts.expected===14,'wrong tool mode cannot be falsely marked healthy');
const stopped=probe({...base,state:'stopped'});
check(stopped.status==='unavailable'&&stopped.error.includes('INSTANCE_NOT_ELIGIBLE'),
  'stopped mode cannot reuse running data');
console.log('B78_HOSTED_RUNTIME_PASS 8');
