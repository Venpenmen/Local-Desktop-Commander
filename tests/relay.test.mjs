import test from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';
import {once} from 'node:events';
import {relay,select} from '../management/relay.mjs';
const a='http://127.0.0.1:6001', b='http://127.0.0.1:6002';
test('stable, stale, restricted, no recursion or implicit direct',async()=>{
 const seen=[];
 const probe=async r=>{seen.push(r);return r===b?401:0;};
 assert.equal((await select([a,b],b,0,probe)).route,b);
 assert.deepEqual(seen,[b]);
 assert.equal((await select([a],b,0,probe)).route,null);
 assert.equal((await select([a,b],a,0,probe)).route,b);
 assert.equal((await select([b],a,6002,probe)).route,null);
 for(const code of [403,429,451]){
  assert.equal((await select([a,b],a,0,async r=>r===a?code:401)).reason,'access-restricted');
 }
});
test('loopback CONNECT isolation, switching and teardown', {timeout:6000},async t=>{
 let route=null;
 const listen=async server=>{
  server.listen(0,'127.0.0.1');await once(server,'listening');
  t.after(()=>server.close());return server.address().port;
 };
 const port=await listen(relay(()=>route,()=>{}));
 const request=async target=>{
  const socket=net.connect(port,'127.0.0.1');
  socket.write('CONNECT '+target+' HTTP/1.1\r\nHost: '+target+'\r\n\r\n');
  const [data]=await once(socket,'data');socket.destroy();return data.toString();
 };
 const ok='api.openai.com:443';
 assert.match(await request('other.example:443'),/403/);
 assert.match(await request(ok),/503/);
 route='http://127.0.0.1:'+port;
 assert.match(await request(ok),/503/);
 for(const tag of ['first','second']){
  const p=await listen(net.createServer(s=>s.once('data',d=>{
   assert.match(d.toString(),/^CONNECT api\.openai\.com:443 /);
   s.write('HTTP/1.1 200 OK\r\n\r\n'+tag);
  })));
  route='http://127.0.0.1:'+p;
  assert.match(await request(ok),new RegExp(tag));
 }
});

test('proxy accepts CONNECT but TLS stalls, then alternate is tried',{timeout:8000},async t=>{
  const {execFile}=await import('node:child_process');
  const {promisify}=await import('node:util');
  const proxy=net.createServer(s=>s.once('data',()=>s.write('HTTP/1.1 200 OK\r\n\r\n')));
  proxy.listen(0,'127.0.0.1');await once(proxy,'listening');
  t.after(()=>proxy.close());
  const stale='http://127.0.0.1:'+proxy.address().port;
  const choice=await select([stale,b],null,0,async route=>{
    if(route===b)return 401;
    await assert.rejects(promisify(execFile)('curl.exe',['--disable','--silent','--max-time','1',
      '--proxy',route,'--noproxy','localhost','https://api.openai.com/v1/models'],{windowsHide:true}),{code:28});
    return 0;
  });
  assert.equal(choice.route,b);
});
