import subprocess
import hashlib,sys,zipfile,json,pathlib,re
if not __debug__: raise RuntimeError("Assertions required")
if sys.argv[2:] not in ([],["--dirty"]): raise ValueError("Expected package directory and optional --dirty")
dirty="--dirty" in sys.argv
base=pathlib.Path(sys.argv[1])
z,=base.glob("*.zip")
manifest,=base.glob("*-FILES.sha256")
checks,=base.glob("*-SHA256SUMS.txt")
sha=lambda b:hashlib.sha256(b).hexdigest()
assert checks.read_text().strip()==sha(z.read_bytes())+"  "+z.name
hashes={line.split("  ",1)[1]:line.split("  ",1)[0] for line in manifest.read_text().splitlines()}
assert len(hashes)==len(manifest.read_text().splitlines())
tracked=set(subprocess.check_output(["git","ls-files"],text=True,encoding="utf8").splitlines())
found=set()
with zipfile.ZipFile(z) as a:
 for e in a.infolist():
  name=e.filename.replace("\\","/")
  if name.endswith("/"):continue
  assert name.casefold() not in found and ".." not in name.split("/")
  found.add(name.casefold())
  assert not re.search(r"(^|/)(runtime|node_modules|test-runtime|credentials)/|\.dpapi$|/profile.local.yaml$|/versions.json$|/gemini.initialized$",name,re.I)
  data=a.read(e)
  assert sha(data)==hashes[name],name
  source="scripts/"+name if name.endswith(".cmd") and "/" not in name else name
  if not name.startswith(("GUI/","engine/upstream/dist/")) and name not in ("LDC-RELEASE-MANIFEST.json","engine/ripgrep/bin/rg.exe","transports/openai/bin/tunnel-client.exe"):
   assert source in tracked and sha(pathlib.Path(source).read_bytes())==hashes[name],name
  if name.startswith("GUI/"):
   if name=="GUI/manifest.json":
    gui=json.loads(data)
    assert gui["version"]=="1.2.1" and gui["channel"]=="release-candidate"
   elif name!="GUI/LocalDC.Gui.exe":
    source={"GUI/LICENSE":"LICENSE","GUI/README.md":"docs/gui-usage.md"}.get(name,name.replace("GUI/diagnostics/","gui/"))
    assert source in tracked and sha(pathlib.Path(source).read_bytes())==hashes[name],name
  if name=="LDC-RELEASE-MANIFEST.json":
   release=json.loads(data)
   assert release["version"]=="1.2.1" and release["status"]=="release-candidate"
   assert release["sourceTreeDirty"] is dirty
   head=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
   assert release["originCommit"]==head
   if not dirty: assert not subprocess.check_output(["git","status","--porcelain"])
assert len(hashes)==len(found)
for required in ["LDC-RELEASE-MANIFEST.json","GUI/manifest.json","GUI/LocalDC.Gui.exe","Upgrade-Existing-LDC-GUI.cmd","Setup-LDC-GUI.cmd","Start-LDC-GUI.cmd","LICENSE","THIRD_PARTY_NOTICES.md","engine/upstream/LICENSE","transports/openai/LICENSE","management/LDC-Verify.ps1"]:
 assert required in hashes
print(z.name,len(found),z.stat().st_size,sha(z.read_bytes()),"PASS")
