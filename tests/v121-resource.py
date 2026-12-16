"""Paired component measurements. Fixtures must be disposable perf extracts."""
import json,sys,time,subprocess,os,psutil,tempfile,pathlib,statistics
P=pathlib.Path
base=P(sys.argv[1]).resolve()
assert base.parent==P(tempfile.gettempdir()).resolve() and base.name.startswith('ldc-perf-')
duration=int(sys.argv[2])
out=P('test-runtime')/('resources-'+str(int(time.time()))+'.jsonl')
jobs={}
def log(data):
 with out.open('a') as f: print(json.dumps(data),file=f)
def spawn(key,cmd,env):
 p=subprocess.Popen(cmd,env=env,stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
 jobs[key]=(p,psutil.Process(p.pid))
for v in ('a','b'):
 root=base/v
 assert (root/'engine/workspace/bench.txt').exists() and not (root/'engine/profile.local.yaml').exists()
 reg=root/'management/versions.json'
 if not reg.exists(): reg.write_bytes((root/'management/versions.example.json').read_bytes())
 env=dict(os.environ,LOCALAPPDATA=str(base/'fixture-data'/v),CONTROL_PLANE_API_KEY='',LOCAL_DC_TRANSPORT='',LOCAL_DC_OBSERVABILITY='1')
 for client in ('openai','gemini'):
  spawn(v+client,['node',str(root/'engine/stdio.mjs'),'--test-run'],dict(env,LOCAL_DC_PROVIDER=client,LOCAL_DC_INSTANCE_KEY=v+client))
 dll=(P('test-runtime/base120') if v=='a' else P('.'))/'tests/v121-visual/bin/Debug/net10.0-windows/V121Visual.dll'
 for mode in ('normal','mini'):
  spawn(v+mode,['dotnet',str(dll),'--root',str(root),'--idle','--'+mode,str(duration+25)],env)
time.sleep(15)
start=time.monotonic()
seen={k:set() for k in jobs}
cpu={}
stats={}
try:
 while time.monotonic()-start<=duration:
  for key,(p,proc) in jobs.items():
   if p.poll()!=None: raise RuntimeError('early exit '+key)
   mem=proc.memory_info()
   t=proc.cpu_times()
   for child in proc.children():
    try:
     if child.name().lower()=='powershell.exe':seen[key].add((child.pid,child.create_time()))
    except psutil.Error:pass
   cpu.setdefault(key,t.user+t.system)
   stats[key]=[round(mem.private/1048576,2),round(t.user+t.system-cpu[key],3),len(seen[key])]
  elapsed=time.monotonic()-start
  if int(elapsed)%10==0:log([round(elapsed,2),stats])
  time.sleep(0.5)
 log([duration,stats])
finally:
 for p,proc in jobs.values():p.stdin.close()
 for p,proc in jobs.values():
  try:p.wait(timeout=35)
  except subprocess.TimeoutExpired:p.terminate()
print(out,stats)
