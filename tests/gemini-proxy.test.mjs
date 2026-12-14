import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

// Exercise the real Host entry point in a fresh process. Only substitute the
// runner start boundary so no user credentials, tunnels or real issuers are used.
const fixture = `
import http from 'node:http';
import { GeminiRunner } from './runner.mjs';
import { verifyNamedPublic } from './cloudflare-named-agent.mjs';
const mode = process.argv[1];
const listen = server => new Promise(resolve=>server.listen(0,'127.0.0.1',()=>resolve(server.address().port)));
const server = http.createServer((req,res)=>res.end('local'));
const local = await listen(server);
const dummy = http.createServer();
const port = await listen(dummy);
await new Promise(resolve=>dummy.close(resolve));
if(mode==='unsupported') http.setGlobalProxyFromEnv=undefined;
if(mode!=='direct') process.argv.push('--proxy-port',String(port));
GeminiRunner.prototype.start=async function(){
  const response=await fetch('http://127.0.0.1:'+local);
  if(await response.text()!=='local') throw Error('LOOPBACK_NOT_DIRECT');
  if(mode==='proxy'){
    let refused=false;
    const ok=await verifyNamedPublic('https://ldc.invalid',{fetcher:async(url,opts)=>{
      try {return await fetch(url,opts);}
      catch(e){refused=e.cause?.code==='ECONNREFUSED' && e.cause.port===port;throw e;}
    }});
    if(ok||!refused) throw Error('PROXY_NOT_ENFORCED');
  }
  if(process.env.HTTPS_PROXY||process.env.HTTP_PROXY||process.env.NODE_USE_ENV_PROXY)throw Error('ENV_LEAK');
  process.stdout.write('PASS');
  process.exit(0);
};
await import('./host.mjs');
`;
for(const mode of ['direct','proxy','unsupported']){
  test('Gemini Host proxy: '+mode,{skip:mode==='proxy' && typeof http.setGlobalProxyFromEnv!=='function'},()=>{
    const root=mkdtempSync(join(tmpdir(),'ldc-proxy-'));
    try{
      const env={...process.env};
      for(const key of Object.keys(env))if(/^(http_proxy|https_proxy|all_proxy|no_proxy|node_use_env_proxy|node_options)$/i.test(key)) delete env[key];
      const r=spawnSync(process.execPath,['--input-type=module','-e',fixture,mode,'--runtime',root],{
        cwd:fileURLToPath(new URL('../transports/gemini/',import.meta.url)),env,
        timeout:60000,windowsHide:true,encoding:'utf8'
      });
      assert.equal(r.status,mode==='unsupported'?1:0,r.stderr);
      if(mode==='unsupported')assert.match(r.stderr,/GEMINI_PROXY_UNSUPPORTED/);
      else assert.equal(r.stdout,'PASS');
    }finally{rmSync(root,{recursive:true,force:true});}
  });
}
