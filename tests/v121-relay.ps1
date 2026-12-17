param([int]$Seconds=5)
$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ('ldc-relay-'+[guid]::NewGuid().ToString('N'))
. (Join-Path $PSScriptRoot '../management/LDC-Stable.ps1')
$proxy=Get-ProxyChoice
Save-StoreText (Join-Path $store 'openai.last-route') $proxy
$boot=@{store=$store;route=$proxy;https=(Convert-LocalProxy $env:HTTPS_PROXY);http=(Convert-LocalProxy $env:HTTP_PROXY);all=(Convert-LocalProxy $env:ALL_PROXY)}
$relay=Start-RouteRelay (Get-Command node.exe).Source $root $boot
try{
 $p=$relay.process
 $address="http://127.0.0.1:$($relay.port)"
 $r=Test-Endpoint $address 8 12
 if(!$r.ok){throw "RELAY_HTTPS_FAILED $($r.category)"}
 "PASS relay HTTPS $($r.status) $($r.elapsedMs) ms"
 Save-StoreText (Join-Path $store 'relay.check') 'manual'
 for($i=0;$i -le $Seconds;$i+=5){
  $p.Refresh()
  if($p.HasExited){throw 'RELAY_EXIT'}
  "$i $($p.PrivateMemorySize64) $($p.HandleCount) $($p.CPU)"
  if($i -lt $Seconds){Start-Sleep -Seconds 5}
 }
 $info=[IO.File]::ReadAllText((Join-Path $store 'relay.json'))|ConvertFrom-Json
 if($info.reason -ne 'healthy'){throw "RECHECK $($info.reason)"}
}finally{
 if(!$relay.process.HasExited){$relay.process.Kill();$relay.process.WaitForExit()}
 $relay.process.Dispose()
}
