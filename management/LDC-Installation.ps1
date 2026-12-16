function Enter-LdcMaintenance($base){
 $canonical=[IO.Path]::GetFullPath($base).TrimEnd('\').ToUpperInvariant()
 $id=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical)))
 $lock=[Threading.Mutex]::new($false,"Local\LDC-maintenance-$id")
 try{if(!$lock.WaitOne(0)){throw 'INSTALL_BUSY'}}catch [Threading.AbandonedMutexException]{}
 return $lock
}
function Test-LdcModules($dir){
 $marker=Join-Path $dir 'node_modules/.ldc-install.json'
 if(!(Test-Path -LiteralPath $marker -PathType Leaf)){return $false}
 try{
  $m=Get-Content -LiteralPath $marker -Raw|ConvertFrom-Json
  if(!$m.PSObject.Properties['manifest'] -or $m.manifest -ne (Get-FileHash -LiteralPath (Join-Path $dir 'package.json')).Hash){return $false}
  if($m.node -ne (& node.exe -p "process.version+'-'+process.arch") -or $m.hash -ne (Get-FileHash -LiteralPath (Join-Path $dir 'package-lock.json')).Hash){return $false}
  & node.exe -e "const fs=require('fs'),p=require('path'),d=process.argv[1];const lock=require(p.join(d,'package-lock.json')).packages;for(const n of Object.keys(require(p.join(d,'package.json')).dependencies||{})){const v=require(p.join(d,'node_modules',n,'package.json')).version;if(v!==lock['node_modules/'+n].version)process.exit(1)}require(p.join(d,'node_modules/@modelcontextprotocol/sdk/dist/cjs/client/index.js'))" $dir 2>$null
  return ($LASTEXITCODE -eq 0)
 }catch{return $false}
}
function Install-LdcModules($dir){
 $id=[guid]::NewGuid().ToString('N')
 $temp=Join-Path $dir ('.ldc-deps-'+$id.Substring(0,10))
 $live=Join-Path $dir 'node_modules'
 $old=Join-Path $dir ".ldc-previous-$id"
 if((Test-Path -LiteralPath $live) -and ((Get-Item -LiteralPath $live -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'REPARSE_PATH'}
 if(Test-LdcModules $dir){return}
 [IO.Directory]::CreateDirectory($temp)|Out-Null
 foreach($file in 'package.json','package-lock.json'){[IO.File]::Copy((Join-Path $dir $file),(Join-Path $temp $file))}
 Push-Location -LiteralPath $temp
 try{
  & npm.cmd ci --omit=dev --ignore-scripts --no-audit --no-fund
  if($LASTEXITCODE){throw 'DEPENDENCY_INSTALL_FAILED: check npm network or cache'}
  @{manifest=(Get-FileHash package.json).Hash;node=(& node.exe -p "process.version+'-'+process.arch");hash=(Get-FileHash package-lock.json).Hash}|ConvertTo-Json|Set-Content -LiteralPath 'node_modules/.ldc-install.json' -Encoding UTF8
 }finally{Pop-Location}
 if(!(Test-LdcModules $temp)){throw 'DEPENDENCY_LOAD_FAILED'}
 if([IO.Directory]::Exists($live)){[IO.Directory]::Move($live,$old)}
 try{[IO.Directory]::Move((Join-Path $temp 'node_modules'),$live)}
 catch{if([IO.Directory]::Exists($old)){[IO.Directory]::Move($old,$live)};throw}
 [IO.Directory]::Delete($temp,$true)
}
