import { spawn, execFileSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import {
  closeSync, existsSync, fsyncSync, lstatSync, mkdirSync, openSync, readFileSync,
  realpathSync, statSync, unlinkSync, writeFileSync
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { isAllZeroBuffer, writeAtomicSync } from './config.mjs';
import { validatePublicOrigin } from './tunnel-contract.mjs';
import { verifyPublicMcp } from './ngrok-agent.mjs';

export const verifiedCloudflaredSha256='555b46c85582461d189cac30d14ad05480d612613801be9f110b8ce08c5b2113';
const scrub = e => String(e?.message??e).replace(/[A-Za-z0-9._~+\/=\-]{40,}/g,'[REDACTED]');
// On Windows a signal-terminated child can retain exitCode=null while signalCode is set.
const childAlive = child => Boolean(child && child.exitCode===null && child.signalCode==null);
function ps(script, timeout=15000){
  // A GUI launched from pwsh can inherit incompatible PowerShell 7 modules.
  // These isolated Windows PowerShell helpers use only their own built-ins.
  const builtin = "$env:PSModulePath=$PSHOME+'\\Modules';";
  return execFileSync('powershell.exe',['-NoProfile','-NonInteractive','-Command',builtin+script],
    {windowsHide:true,encoding:'utf8',stdio:['ignore','pipe','ignore'],timeout}).trim();
}
function quote(path){return String(path).replaceAll("'","''");}
function safeDirectory(dir){
  if(typeof dir!=='string'||!dir)throw Error('NAMED_RUN_DIRECTORY_REQUIRED');
  mkdirSync(dir,{recursive:true});
  if(lstatSync(dir).isSymbolicLink()||realpathSync.native(dir).toLowerCase()!==resolve(dir).toLowerCase())
    throw Error('UNSAFE_TUNNEL_RUN_DIRECTORY');
}
function processInfoBatch(pids){
  const valid=[...new Set(pids.filter(pid=>Number.isInteger(pid)&&pid>0))];
  const map=new Map();
  if(!valid.length)return map;
  try{
    const filter=valid.map(pid=>`ProcessId=${pid}`).join(' OR ');
    const result=ps(`$p=@(Get-CimInstance Win32_Process -Filter '${filter}' -ErrorAction SilentlyContinue|Select-Object ProcessId,CreationDate,ExecutablePath);ConvertTo-Json -InputObject $p -Compress`,8000);
    if(!result)return map;
    const parsed=JSON.parse(result);
    for(const item of (Array.isArray(parsed)?parsed:[parsed])){
      if(item&&Number.isInteger(item.ProcessId))map.set(item.ProcessId,item);
    }
  }catch{}
  return map;
}
function isProcessCommandLineAlive(exeName, needle, excludePid = 0) {
  try {
    const safeExe = quote(exeName);
    const safeNeedle = quote(needle);
    const out = ps(`$p=@(Get-CimInstance Win32_Process -Filter "Name='${safeExe}'" -ErrorAction Stop | Where-Object { $_.ProcessId -ne ${excludePid} -and $_.CommandLine -and $_.CommandLine.IndexOf('${safeNeedle}',[StringComparison]::OrdinalIgnoreCase) -ge 0 });$p.Count`, 8000);
    const count = Number.parseInt(out, 10);
    if (!Number.isFinite(count)) return 'unknown';
    return count > 0 ? 'alive' : 'dead';
  } catch {
    return 'unknown';
  }
}
function sameProcess(pid,creationTime,exe){
  const actual=processInfo(pid);
  if(!actual)return false;
  if(!creationTime||actual.CreationDate!==creationTime)return false;
  if(exe&&String(actual.ExecutablePath??'').toLowerCase()!==exe.toLowerCase())return false;
  return true;
}
function definitelyDead(pid){
  if(!Number.isInteger(pid)||pid<1)return true;
  try{process.kill(pid,0);return false;}
  catch(error){return error.code==='ESRCH';}
}
export function verifyCloudflaredBinary(binary,expectedSha256=verifiedCloudflaredSha256){
  if(!binary||!existsSync(binary))throw Error('CLOUDFLARED_BINARY_MISSING');
  const file=realpathSync.native(binary);
  const st=statSync(file);
  const digest=createHash('sha256').update(readFileSync(file)).digest('hex').toLowerCase();
  if(expectedSha256&&digest!==expectedSha256.toLowerCase())
    throw Error('CLOUDFLARED_BINARY_HASH_MISMATCH');
  const cacheFile=join(dirname(file),'.cloudflared-sig-cache.json');
  try{
    if(existsSync(cacheFile)&&!lstatSync(cacheFile).isSymbolicLink()){
      const cached=JSON.parse(readFileSync(cacheFile,'utf8'));
      if(cached?.path===file.toLowerCase()&&cached?.sha256===digest&&cached?.mtimeMs===st.mtimeMs&&cached?.size===st.size){
        return file;
      }
    }
  }catch{}
  try{
    ps(`$s=Get-AuthenticodeSignature -LiteralPath '${quote(file)}';if($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch '(?i)Cloudflare'){exit 1}`);
  }catch{throw Error('CLOUDFLARED_BINARY_SIGNATURE_INVALID');}
  try{
    writeAtomicSync(cacheFile,JSON.stringify({path:file.toLowerCase(),sha256:digest,mtimeMs:st.mtimeMs,size:st.size}),'utf8');
  }catch{}
  return file;
}
/** Only the current Windows account and SYSTEM may read the transient plaintext file. */
export function restrictNamedTokenFile(file){
  if(!existsSync(file)||lstatSync(file).isSymbolicLink())throw Error('UNSAFE_NAMED_TOKEN_FILE');
  const script=`$ErrorActionPreference='Stop';$file='${quote(file)}';$who=[Security.Principal.WindowsIdentity]::GetCurrent();$acl=New-Object Security.AccessControl.FileSecurity;$acl.SetAccessRuleProtection($true,$false);$acl.SetOwner($who.User);$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($who.User,'FullControl','Allow')));$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'),'FullControl','Allow')));Set-Acl -LiteralPath $file -AclObject $acl;$check=Get-Acl -LiteralPath $file;if(-not $check.AreAccessRulesProtected){exit 1};foreach($rule in $check.Access){if($rule.AccessControlType -ne 'Allow'){exit 1};$sid=$rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value;if($sid -ne $who.User.Value -and $sid -ne 'S-1-5-18'){exit 1}}`;
  try{ps(script);}catch{throw Error('NAMED_TOKEN_ACL_FAILED');}
}
export async function verifyNamedPublic(issuer,{fetcher:request=fetch}={}){
  // Stay within the 30s startup window. Only retry pre-response timeouts or resets
  // on these unauthenticated probes. Never retry an HTTP or trust failure.
  const deadline=performance.now()+28000;
  async function fetcher(url,options){
    for(let attempt=0;attempt<2;attempt++){
      const remaining=Math.floor(deadline-performance.now());
      if(remaining<=0)throw new Error('NAMED_PROBE_TIMEOUT');
      try{
        return await request(url,{...options,signal:AbortSignal.timeout(Math.min(8000,remaining))});
      }catch(error){
        if(attempt || (error.name!=='TimeoutError' && !['UND_ERR_CONNECT_TIMEOUT','ECONNRESET'].includes(error.cause?.code)))throw error;
      }
    }
  }
  try{
    const checkMetadata=async()=>{
      const metadata=await fetcher(issuer+'/.well-known/oauth-authorization-server',{
        redirect:'manual'});
      if(metadata.status!==200||!String(metadata.headers.get('content-type')).includes('json'))return false;
      const auth=await metadata.json();
      return auth.issuer===issuer+'/';
    };
    const checkMcpUnauthorized=async()=>{
      const denied=await fetcher(issuer+'/mcp',{method:'POST',redirect:'manual',
        headers:{'Content-Type':'application/json','Accept':'application/json, text/event-stream'},
        body:JSON.stringify({jsonrpc:'2.0',id:1,method:'initialize',
          params:{protocolVersion:'2025-03-26',capabilities:{},clientInfo:{name:'ldc-named-preflight',version:'1'}}})});
      return denied.status===401&&/\bbearer\b/i.test(String(denied.headers.get('www-authenticate')));
    };
    const [metaOk,resourceOk,mcpOk]=await Promise.all([
      checkMetadata().catch(()=>false),
      verifyPublicMcp(issuer,{fetcher}).catch(()=>false),
      checkMcpUnauthorized().catch(()=>false)
    ]);
    return Boolean(metaOk&&resourceOk&&mcpOk);
  }catch{return false;}
}
/** Per-user runtime lock is shared by all instances below the same runtime root. */
export function createCloudflareNamedSupervisor({
  issuer,port,binary,runDir,token,spawnAgent,verify=verifyNamedPublic,
  onEvent=()=>{},onLost=()=>{},startupTimeout=30000,monitorInterval=60000,
  backoffs=[20000,60000,180000],expectedSha256=verifiedCloudflaredSha256,
  asyncPublicProbe=false
}={}){
  const origin=validatePublicOrigin(issuer);
  if(!Number.isInteger(port)||port<1||port>65535)throw Error('INVALID_TUNNEL_LOCAL_PORT');
  if(typeof token!=='string'||token.length<32||token.length>8192||!/^[A-Za-z0-9._~+\/=\-]+$/.test(token))
    throw Error('NAMED_TOKEN_MISSING');
  if(!Number.isInteger(monitorInterval)||monitorInterval<100)throw Error('INVALID_MONITOR_INTERVAL');
  if(!Number.isInteger(startupTimeout)||startupTimeout<100)throw Error('INVALID_STARTUP_TIMEOUT');
  safeDirectory(runDir);
  const executable=spawnAgent?null:verifyCloudflaredBinary(binary,expectedSha256);
  const owners=join(dirname(dirname(resolve(runDir))),'.named-owners');
  safeDirectory(owners);
  const ownerFile=join(owners,createHash('sha256').update(origin).digest('hex')+'.json');
  const tokenFile=join(runDir,'cloudflare-named-token.tmp');
  const privateOwnerFile=join(runDir,'cloudflare-named-owner.json');
  let child=null,stopped=true,phase='stopped',verified=false,lastVerifiedUtc=null,lastProbeUtc=null,lastFailureUtc=null;
  let lastError=null,retryAtUtc=null,attempt=0,ownerNonce=null,monitor=null,retry=null,generation=0;
  const status=()=>({state:phase,origin,verified,pid:childAlive(child)?child.pid:null,
    lastVerifiedUtc,lastProbeUtc,lastFailureUtc,lastError,retryAtUtc,attempt});
  const event=code=>{try{onEvent({event:code});}catch{}};
  const cleanupFile=file=>{try{if(existsSync(file)&&!lstatSync(file).isSymbolicLink())unlinkSync(file);}catch{}};
  function cleanClocks(){if(monitor)clearInterval(monitor);if(retry)clearTimeout(retry);monitor=null;retry=null;}
  function saveOwner(){
    if(!ownerNonce)return;
    const pids=child?.pid?[process.pid,child.pid]:[process.pid];
    const infoMap=processInfoBatch(pids);
    const info=child?.pid?infoMap.get(child.pid)??null:null;
    if(child?.pid&&!info&&!spawnAgent)throw Error('NAMED_PROCESS_OWNERSHIP_UNVERIFIED');
    const record={issuer:origin,nonce:ownerNonce,controllerPid:process.pid,
      controllerCreationTime:infoMap.get(process.pid)?.CreationDate??null,
      childPid:child?.pid??null,childCreationTime:info?.CreationDate??null,
      executable:executable??null};
    if(existsSync(privateOwnerFile)&&lstatSync(privateOwnerFile).isSymbolicLink())
      throw Error('NAMED_OWNER_SYMLINK');
    writeAtomicSync(privateOwnerFile,JSON.stringify(record),'utf8');
    // The shared lock stays immutable after its atomic creation.
  }
  function isCorruptAllZeroFile(file){
    if(!existsSync(file))return false;
    if(lstatSync(file).isSymbolicLink())throw Error('NAMED_OWNER_SYMLINK');
    const st=statSync(file);
    const raw=readFileSync(file);
    if(raw.length===0){
      if(Date.now()-st.mtimeMs<2000)return false;
      const recheck=readFileSync(file);
      return recheck.length===0;
    }
    return isAllZeroBuffer(raw,false);
  }
  function acquireOwner(){
    // Never steal a live child's Tunnel. Recovered process is deliberately not killed.
    if(existsSync(ownerFile)){
      let old;
      let recoveredZero=false;
      try{
        if(lstatSync(ownerFile).isSymbolicLink())throw Error('NAMED_OWNER_SYMLINK');
        const ownerSt=statSync(ownerFile);
        const raw=readFileSync(ownerFile);
        const isZero=raw.length>0?isAllZeroBuffer(raw,false):(Date.now()-ownerSt.mtimeMs>=2000&&readFileSync(ownerFile).length===0);
        if(isZero){
          let hasEvidence=false;
          let localCheck=null;
          if(existsSync(privateOwnerFile)){
            if(lstatSync(privateOwnerFile).isSymbolicLink())throw Error('NAMED_OWNER_SYMLINK');
            const localRaw=readFileSync(privateOwnerFile);
            if(!isAllZeroBuffer(localRaw,false)&&localRaw.length>0){
              try{localCheck=JSON.parse(localRaw.toString('utf8'));hasEvidence=true;}
              catch{throw Error('NAMED_OWNER_UNREADABLE');}
            }
          }
          if(localCheck?.childPid&&!definitelyDead(localCheck.childPid))
            throw Error('NAMED_ORPHAN_PROCESS_REQUIRES_MANUAL_RECOVERY');
          if(!hasEvidence){
            const liveState=spawnAgent?'dead':isProcessCommandLineAlive('cloudflared.exe',runDir,process.pid);
            if(liveState==='alive')throw Error('NAMED_ORPHAN_PROCESS_REQUIRES_MANUAL_RECOVERY');
            if(liveState!=='dead')throw Error('NAMED_OWNER_UNREADABLE');
          }
          cleanupFile(privateOwnerFile);cleanupFile(tokenFile);
          unlinkSync(ownerFile);
          recoveredZero=true;
          event('recovered-corrupt-lock');
        }else{
          old=JSON.parse(raw.toString('utf8'));
        }
      }catch(e){
        if(['NAMED_OWNER_SYMLINK','NAMED_ORPHAN_PROCESS_REQUIRES_MANUAL_RECOVERY','NAMED_OWNER_UNREADABLE'].includes(e?.message))throw e;
        throw Error('NAMED_OWNER_UNREADABLE');
      }
      if(!recoveredZero){
        if(old.issuer!==origin)throw Error('NAMED_OWNER_MISMATCH');
        let local=null;
        try{
          if(existsSync(privateOwnerFile)&&lstatSync(privateOwnerFile).isSymbolicLink())
            throw Error('NAMED_OWNER_SYMLINK');
          if(existsSync(privateOwnerFile)){
            const localRaw=readFileSync(privateOwnerFile);
            if(!isAllZeroBuffer(localRaw))local=JSON.parse(localRaw.toString('utf8'));
          }
        }catch(e){if(e.message==='NAMED_OWNER_SYMLINK')throw e;}
        if(local?.childPid&&!definitelyDead(local.childPid))
          throw Error('NAMED_ORPHAN_PROCESS_REQUIRES_MANUAL_RECOVERY');
        if(!definitelyDead(old.controllerPid))
          throw Error('NAMED_TUNNEL_ALREADY_OWNED');
        cleanupFile(privateOwnerFile);cleanupFile(tokenFile);
        unlinkSync(ownerFile);
      }
    }
    if(existsSync(tokenFile)||existsSync(privateOwnerFile)){
      const tokenExists=existsSync(tokenFile);
      const privateExists=existsSync(privateOwnerFile);
      if((!tokenExists||isCorruptAllZeroFile(tokenFile))&&(!privateExists||isCorruptAllZeroFile(privateOwnerFile))){
        cleanupFile(tokenFile);cleanupFile(privateOwnerFile);
        event('recovered-corrupt-lock');
      }else{
        throw Error('NAMED_UNOWNED_TEMPORARY_FILES');
      }
    }
    const nonce=randomUUID(),fd=openSync(ownerFile,'wx',0o600);
    try{writeFileSync(fd,JSON.stringify({issuer:origin,nonce,controllerPid:process.pid}));fsyncSync(fd);}
    finally{closeSync(fd);}
    ownerNonce=nonce;
  }
  function releaseOwner(){
    if(!ownerNonce)return;
    try{const stored=JSON.parse(readFileSync(ownerFile,'utf8'));
      if(stored.nonce===ownerNonce)cleanupFile(ownerFile);
    }catch{}
    cleanupFile(privateOwnerFile);ownerNonce=null;
  }
  function writeToken(){
    if(existsSync(tokenFile))throw Error('NAMED_TOKEN_FILE_COLLISION');
    const fd=openSync(tokenFile,'wx',0o600);
    let complete=false;
    try{
      // Restrict the empty file before any plaintext bytes are written.
      if(!spawnAgent)restrictNamedTokenFile(tokenFile);
      writeFileSync(fd,token,'utf8');complete=true;
    }finally{closeSync(fd);if(!complete)cleanupFile(tokenFile);}
  }
  async function probe(){
    const checking=child;
    if(stopped||!childAlive(checking))return false;
    let success=false;
    try{success=Boolean(await verify(origin));}catch{}
    if(stopped||child!==checking||!childAlive(checking))return false;
    const nowUtc=new Date().toISOString();
    verified=success;lastProbeUtc=nowUtc;
    if(success){lastVerifiedUtc=nowUtc;}else{lastFailureUtc=nowUtc;}
    phase=success?'ready':'degraded';event(success?'tunnel-public-verified':'tunnel-public-unverified');
    return success;
  }
  function backoff(current){
    if(stopped||current!==generation)return;
    cleanClocks();
    if(attempt>backoffs.length){
      phase='blocked';retryAtUtc=null;onLost();event('tunnel-retry-exhausted');return;
    }
    const delay=backoffs[Math.min(attempt-1,backoffs.length-1)];
    phase='retrying';retryAtUtc=new Date(Date.now()+delay).toISOString();
    retry=setTimeout(()=>{retry=null;void launch().catch(()=>{lastError='NAMED_AGENT_RETRY_FAILED';backoff(generation);});},delay);
    retry.unref?.();event('tunnel-retry-scheduled');
  }
  async function launch(){
    if(stopped)return;
    const current=++generation;
    attempt++;verified=false;phase='connecting';retryAtUtc=null;
    writeToken();
    let launched=null,terminated=false;
    try{
      launched=spawnAgent?spawnAgent({port,origin,tokenFile}):spawn(executable,[
        'tunnel','--protocol','auto','--no-autoupdate','run','--token-file',tokenFile
      ],{windowsHide:true,stdio:['ignore','pipe','pipe'],env:{...process.env,USERPROFILE:runDir,HOME:runDir}});
      child=launched;saveOwner();
      for(const stream of [launched.stdout,launched.stderr])stream?.resume();
      const exited=(code)=>{
        if(terminated)return;terminated=true;
        if(child===launched)child=null;
        cleanClocks();verified=false;cleanupFile(tokenFile);
        if(stopped||current!==generation)return;
        lastError='NAMED_AGENT_EXIT_'+String(code);phase='degraded';onLost();backoff(current);
      };
      launched.once('error',()=>exited('SPAWN_ERROR'));
      launched.once('exit',code=>exited(code));
      event('tunnel-agent-started');
      if(asyncPublicProbe){
        void probe().finally(()=>{
          if(!stopped&&child===launched&&!monitor){
            monitor=setInterval(()=>{void probe();},monitorInterval);monitor.unref?.();
          }
        });
      }else{
        await Promise.race([probe(),sleep(startupTimeout)]);
        if(!stopped&&child===launched){
          monitor=setInterval(()=>{void probe();},monitorInterval);monitor.unref?.();
        }
      }
    }catch(error){
      if(childAlive(launched)&&typeof launched.kill==='function'){
        const exited=new Promise(done=>launched.once('exit',done));
        try{launched.kill();}catch{}
        await Promise.race([exited,sleep(3500)]);
        if(childAlive(launched)){
          try{launched.kill('SIGKILL');}catch{}
          await Promise.race([exited,sleep(1500)]);
        }
        if(childAlive(launched))throw Error('NAMED_PROCESS_STILL_RUNNING');
      }
      child=null;cleanupFile(tokenFile);throw error;
    }
  }
  return {
    status,recheck:probe,
    async start(){
      if(!stopped)throw Error('TUNNEL_ALREADY_STARTED');
      acquireOwner();stopped=false;phase='starting';attempt=0;lastError=null;generation++;
      try{await launch();return status();}
      catch(error){
        stopped=true;cleanClocks();
        if(childAlive(child))throw Error('NAMED_PROCESS_STILL_RUNNING');
        cleanupFile(tokenFile);releaseOwner();throw error;
      }
    },
    async stop(){
      if(stopped&&!ownerNonce)return;
      stopped=true;generation++;cleanClocks();verified=false;phase='stopped';retryAtUtc=null;
      const owned=child;
      if(childAlive(owned)){
        // Only the ChildProcess returned from our own spawn can be stopped.
        if(executable){
          const record=JSON.parse(readFileSync(privateOwnerFile,'utf8'));
          if(!sameProcess(owned.pid,record.childCreationTime,executable))
            throw Error('NAMED_OWNER_MISMATCH_STOP_BLOCKED');
        }
        const exited=new Promise(resolve=>owned.once('exit',resolve));
        owned.kill();
        await Promise.race([exited,sleep(3500)]);
        if(childAlive(owned)&&typeof owned.kill==='function'){
          const forceExited=new Promise(resolve=>owned.once('exit',resolve));
          owned.kill('SIGKILL');
          await Promise.race([forceExited,sleep(1500)]);
        }
        if(childAlive(owned))throw Error('NAMED_PROCESS_STILL_RUNNING');
      }
      child=null;
      cleanupFile(tokenFile);releaseOwner();event('tunnel-agent-stopped');
    }
  };
}
