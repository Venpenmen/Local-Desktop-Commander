// Read-only regression for the hosted stdio discovery fallback.
// Uses an already-running installation only to read its health snapshot; it never calls tools/call or changes files.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const sourceRoot=fileURLToPath(new URL('..',import.meta.url));
const target=process.argv[2]&&path.resolve(process.argv[2]);
if(!target || target===sourceRoot) throw Error('REQUIRE_SEPARATE_RUNNING_INSTALLATION');
const tunnelPid=Number(fs.readFileSync(path.join(target,'engine/runtime/tunnel.pid'),'utf8').trim());
assert(Number.isSafeInteger(tunnelPid)&&tunnelPid>0,'valid tunnel pid');
const ps="$ErrorActionPreference='Stop';$root=$env:LDC_DISCOVERY_TARGET;$pidValue="+tunnelPid+";$p=Get-CimInstance Win32_Process -Filter ('ProcessId = '+$pidValue);if(!$p){throw 'TUNNEL_PID_NOT_RUNNING'};$expected=Join-Path $root 'transports\\openai\\bin\\tunnel-client.exe';if($p.ExecutablePath -ne $expected){throw 'TUNNEL_PID_PATH_MISMATCH'};$birth=([datetime]$p.CreationDate).ToUniversalTime().Ticks;[pscustomobject]@{pid=$pidValue;birth=[string]$birth}|ConvertTo-Json -Compress";
const identity=spawnSync('powershell.exe',['-NoProfile','-NonInteractive','-Command',ps],{encoding:'utf8',windowsHide:true,timeout:10000,env:{...process.env,LDC_DISCOVERY_TARGET:target}});
assert.equal(identity.status,0,identity.stderr||'cannot verify running tunnel identity');
const live=JSON.parse(identity.stdout.trim().split(/\r?\n/).at(-1));
const modeConfig=JSON.parse(fs.readFileSync(path.join(target,'management/runtime/selection.json'),'utf8'));
const mode=modeConfig.target?.mode;
assert(['files','terminal'].includes(mode),'valid active tool mode');
const request={schema:1,instance:'gui',transport:'openai',mode,pid:live.pid,birth:live.birth,state:'running'};
const run=spawnSync(process.execPath,[path.join(sourceRoot,'gui/mcp-inspect.mjs')],{cwd:target,input:JSON.stringify(request)+'\n',encoding:'utf8',windowsHide:true,timeout:60000});
assert.equal(run.status,0,run.stderr||'MCP inspector process failed');
const result=JSON.parse(run.stdout);
assert.equal(result.status,'catalog-only','incomplete hosted snapshot must use explicit local-only state');
assert.equal(result.discoverySource,'local-engine');
assert(['incomplete','unavailable'].includes(result.remoteCatalogStatus));
assert.equal(result.layers.mcp,'catalog-only');
assert.equal(result.control.mcpObservedComplete,false);
assert(result.counts.expected>0 && result.counts.actual===result.counts.expected,'actual names come from local tools/list');
assert.deepEqual([...result.actual].sort(),[...result.expected].sort(),'actual catalog equals the installed engine tools/list');
assert(result.fileCatalog.length===14,'file-only catalog remains independently enumerated');
if(mode==='terminal') assert.equal(result.actual.length,21,'terminal mode exposes actual 21 tool names');
assert(['observed','unverified'].includes(result.layers.client),'audit observation does not assert client identity');
console.log('PASS hosted incomplete snapshot remains catalog-only');
console.log('PASS actual local tools/list count='+result.counts.actual+' mode='+mode);
console.log('PASS remote snapshot status='+result.remoteCatalogStatus+' complete='+result.control.mcpObservedComplete);
console.log('GUI_DISCOVERY_HOTFIX_LIVE_READONLY_PASS 3');
