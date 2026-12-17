import http from 'node:http';
import net from 'node:net';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import fs from 'node:fs';
const run = promisify(execFile);
const host = 'api.openai.com';
const target = host + ':443';
const loop = '127.0.0.1';
const valid = (url, port) => {
  const m = /^http:\/\/127\.0\.0\.1:([1-9]\d{0,4})$/.exec(url);
  return !!m && +m[1] <= 65535 && +m[1] !== port;
};

export function relay(current, failed) {
  const reject = (socket, code) => socket.end('HTTP/1.1 '+code+' Error\r\nConnection: close\r\n\r\n');
  const server = http.createServer({headersTimeout:8000,maxHeaderSize:8192}, (_,res)=>res.writeHead(403).end());
  server.maxConnections = 64;
  server.on('connect', (request, client, head) => {
    client.on('error',()=>client.destroy());
    if(request.url !== target || request.headers['x-ldc-hop']) return reject(client,403);
    const route=current();
    if(route !== 'DIRECT' && !valid(route,server.address().port)) return reject(client,503);
    let upstream, pending, done=false;
    const timer=setTimeout(fail,12000);
    function fail(){
      if(done)return;
      done=true;clearTimeout(timer);
      upstream?.destroy();pending?.destroy();
      reject(client,502);failed(route);
    }
    client.once('close',()=>{
      done=true;clearTimeout(timer);pending?.destroy();upstream?.destroy();
    });
    function bridge(socket, extra){
      if(done)return socket.destroy();
      done=true;clearTimeout(timer);
      upstream=socket;
      socket.on('error',()=>client.destroy()).once('close',()=>client.destroy());
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if(extra?.length)client.write(extra);
      if(head.length)socket.write(head);
      socket.pipe(client);client.pipe(socket);
    }
    if(route==='DIRECT'){
      upstream=net.connect(443,host,()=>bridge(upstream)).once('error',fail);
    }else{
      pending=http.request({host:loop,port:+new URL(route).port,method:'CONNECT',path:target,
        headers:{Host:target,'X-LDC-Hop':'1'},agent:false});
      pending.once('error',fail).once('connect',(res,socket,rest)=>{
        if(res.statusCode!==200){socket.destroy();fail();return;}
        bridge(socket,rest);
      }).end();
    }
  });
  return server;
}

export async function select(routes,previous,port,probe){
  const choices=[...new Set(routes.filter(r=>r==='DIRECT'||valid(r,port)))];
  if(choices.includes(previous))choices.unshift(...choices.splice(choices.indexOf(previous),1));
  const deadline=Date.now()+32000;
  let reason='no-route';
  for(const [index,r] of choices.entries()){
    const left=deadline-Date.now();
    if(left<500)break;
    const status=await probe(r,Math.min(8000,Math.ceil(left/(choices.length-index))));
    if(status===401)return {route:r,reason:r===previous?'healthy':reason};
    if([403,429,451].includes(status))return {route:null,reason:'access-restricted'};
    reason='probe-'+status;
  }
  return {route:null,reason};
}

async function main(){
  const boot=JSON.parse(process.env.LDC_ROUTE_BOOT);
  const owner=+process.argv[2];
  const dir=boot.store;
  const status=join(dir,'relay.json'), signal=join(dir,'relay.check');
  const env={...process.env,HTTPS_PROXY:boot.https||'',HTTP_PROXY:boot.http||'',ALL_PROXY:boot.all||''};
  for(const k of Object.keys(env))if(/^(LDC_ROUTE_BOOT|CONTROL_PLANE_API_KEY|PSModulePath)$/i.test(k))delete env[k];
  const exe=join(process.env.SystemRoot,'System32');
  const helper=fileURLToPath(new URL('./LDC-Stable.ps1',import.meta.url));
  const options={windowsHide:true,env,timeout:5000,maxBuffer:32768};
  async function routes(){
    const {stdout}=await run(join(exe,'WindowsPowerShell/v1.0/powershell.exe'),
      ['-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File',helper,'-Action','Routes'],options);
    return JSON.parse(stdout.replace(/^\uFEFF/,''));
  }
  async function probe(r,ms){
    const args=['--disable','-s','-o','NUL','-w','%{http_code}','--max-time',String(ms/1000),
      ...(r==='DIRECT'?['--noproxy','*']:['--noproxy',loop,'--proxy',r]),'https://'+host+'/v1/models'];
    try{return +(await run(join(exe,'curl.exe'),args,{...options,timeout:ms+500})).stdout;}
    catch(e){return 'curl-'+e.code;}
  }
  function save(path,value){
    const tmp=path+'.'+process.pid+'.tmp';
    fs.writeFileSync(tmp,value,{flag:'wx'});fs.renameSync(tmp,path);
  }
  let active=boot.route, busy=false, failures=0, next=Date.now()+90000, blocked=false;
  const server=relay(()=>active,r=>{if(r===active&&!blocked&&!busy&&failures===0)next=Date.now();});
  await new Promise((resolve,reject)=>server.once('error',reject).listen(+process.argv[3]||0,loop,resolve));
  const port=server.address().port;
  const state={pid:process.pid,owner,port,tunnel:boot.tunnel,birth:boot.birth,changed:'startup',lastSuccess:new Date().toISOString()};
  function publish(reason){
    save(status,JSON.stringify({...state,route:active,reason,checked:new Date().toISOString()}));
  }
  async function check(){
    busy=true;
    try{
      const policy=await routes();
      const choices=policy.routes.concat(policy.direct?['DIRECT']:[]);
      if(!choices.includes(active))active=null;
      const result=await select(choices,active,port,probe);
      blocked=result.reason==='access-restricted';
      if(active!==result.route)state.changed=result.reason;
      active=result.route;
      state.source=active==='DIRECT'?'direct':policy.sources[active];
      if(active){
        state.lastSuccess=new Date().toISOString();
        save(join(dir,'openai.last-route'),active);
      }
      publish(result.reason);
    }catch{active=null;publish('policy-error');}
    finally{
      failures=active?0:failures+1;
      next=Date.now()+(active?90000:[4000,8000,16000,120000][Math.min(3,failures-1)]);
      busy=false;
    }
  }
  const initial=await routes();
  if(+process.argv[3]){
    await check();
  }else if(!(initial.routes.includes(active)||(initial.direct&&active==='DIRECT')))throw Error('route changed');
  state.source=active==='DIRECT'?'direct':initial.sources[active];
  if(!+process.argv[3])publish('startup');
  setInterval(()=>{
    try{process.kill(owner,0);}catch{process.exit(0);}
    const binding=join(dir,'relay.'+process.pid+'.owner');
    if(!state.tunnel&&fs.existsSync(binding)){
      try{
        const {tunnel,birth}=JSON.parse(fs.readFileSync(binding,'utf8'));
        state.tunnel=tunnel;state.birth=birth;
        fs.unlinkSync(binding);publish('startup');
      }catch{}
    }
    if(busy)return;
    if(fs.existsSync(signal)){
      const command=fs.readFileSync(signal,'utf8').trim();
      fs.unlinkSync(signal);
      if(command==='manual')blocked=false;
      next=0;
    }
    if(!blocked&&Date.now()>=next)void check();
  },1500);
}
if(process.argv[1]===fileURLToPath(import.meta.url))main().catch(()=>process.exit(1));
