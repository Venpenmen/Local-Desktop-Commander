function Assert-ProviderName($Provider) {
 if($Provider -isnot [string] -or $Provider -cnotin 'openai','gemini','claude'){throw 'INVALID_ARGUMENT'}
}
function Convert-RoutePolicy($Value) {
 if($Value.allowDirect -isnot [bool] -or $Value.backups -isnot [array] -or $Value.backups.Count -gt 6){throw 'INVALID_ARGUMENT'}
 $list=@()
 foreach($b in $Value.backups){
  $address=Convert-LocalProxy $b.address
  if(!$address -or $address -in @($list | ForEach-Object {$_.address}) -or [string]$b.label -match '[\x00-\x1f]|.{65}'){throw 'INVALID_ARGUMENT'}
  $list+=@{address=$address;label=[string]$b.label}
 }
 @{backups=$list;allowDirect=$Value.allowDirect;revision=$Value.revision}
}
function Get-RoutePolicy($Provider) {
 Assert-ProviderName $Provider
 Assert-StorePath
 $path=Join-Path $store "$Provider.routes.json"
 $file=Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
 if($file -and ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'INVALID_CONFIG'}
 if(![IO.File]::Exists($path)){return @{allowDirect=$true;backups=@();revision='initial'}}
 Convert-RoutePolicy (Get-Content -LiteralPath $path -Raw|ConvertFrom-Json)
}
function Set-RoutePolicy($Value) {
 $p=[string]$Value.provider
 $current=Get-RoutePolicy $p
 if($Value.revision -cne $current.revision){throw 'REVISION_CONFLICT'}
 $next=Convert-RoutePolicy $Value
 $next.revision=[guid]::NewGuid().ToString('N')
 Save-StoreText (Join-Path $store "$p.routes.json") ($next|ConvertTo-Json -Depth 4 -Compress)
 $next
}
function Get-AutoRoutes($provider){
 $policy=Get-RoutePolicy $provider
 $sources=[ordered]@{}
 $win=Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
 if($win.ProxyEnable -eq 1){
  foreach($v in ([string]$win.ProxyServer -split ';')){
   if($v -match '^(?:https|http)=(.+)$'){$v=$Matches[1]}
   $p=Convert-LocalProxy $v
   if($p){$sources[$p]='system'}
  }
 }
 foreach($n in 'HTTPS_PROXY','HTTP_PROXY','ALL_PROXY'){
  $p=Convert-LocalProxy ([Environment]::GetEnvironmentVariable($n,'Process'))
  if($p -and !$sources.Contains($p)){$sources[$p]='environment'}
 }
 foreach($b in $policy.backups){
  if(!$sources.Contains($b.address)){$sources[$b.address]='backup'}
 }
 $script:routeSources=$sources
 $saved=$null
 $last=Join-Path $store ($provider+'.last-route')
 if([IO.File]::Exists($last)){
  $saved=Convert-LocalProxy ([IO.File]::ReadAllText($last))
  if($saved -and $sources.Contains($saved)){$saved}
 }
 foreach($key in $sources.Keys){if($key -ne $saved){$key}}
}

function Start-RouteRelay($Node,$ProjectRoot,$Boot,[int]$Port=0){
 $file=Join-Path $ProjectRoot 'management/relay.mjs'
 $status=Join-Path $Boot.store 'relay.json'
 $start=New-Object Diagnostics.ProcessStartInfo
 $start.FileName=$Node
 $start.Arguments='"'+$file+'" '+$PID+' '+$Port
 $start.UseShellExecute=$false
 $start.CreateNoWindow=$true
 foreach($key in 'CONTROL_PLANE_API_KEY','NODE_OPTIONS','NODE_USE_ENV_PROXY','HTTPS_PROXY','HTTP_PROXY','ALL_PROXY','PSModulePath'){
  $start.EnvironmentVariables.Remove($key)
 }
 $start.EnvironmentVariables['LDC_ROUTE_BOOT']=($Boot|ConvertTo-Json -Compress)
 $proc=[Diagnostics.Process]::Start($start)
 try {
  for($i=0;$i -lt $(if($Port){450}else{80}) -and !$proc.HasExited;$i++){
   Start-Sleep -Milliseconds 100
   if([IO.File]::Exists($status)){
    $info=[IO.File]::ReadAllText($status)|ConvertFrom-Json
    if($info.pid -eq $proc.Id -and $info.owner -eq $PID -and (!$Port -or $info.port -eq $Port) -and $info.port -gt 0 -and !$proc.HasExited){
     return @{process=$proc;port=$info.port}
    }
   }
  }
  throw 'RELAY_NOT_READY'
 } catch {
  if(!$proc.HasExited){$proc.Kill()}
  $proc.Dispose()
  throw
 }
}
