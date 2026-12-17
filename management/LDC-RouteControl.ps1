function Get-ActiveRelay($Actual) {
 if($Actual.State -ne 'running' -or $script:Instance.transport -ne 'openai'){return}
 . $script:LdcOpenAiHelper
 try{
  Assert-StorePath
  $s=Read-LdcJson (Join-Path $store 'relay.json')
  if(!$s -or $s.tunnel -ne $Actual.Pid -or [string]$s.birth -ne [string]$Actual.Birth){
   $manual=Read-LdcJson (Join-Path $script:Project 'engine/runtime/launch-route.json')
   if($manual -and $manual.tunnel -eq $Actual.Pid -and $manual.birth -eq [string]$Actual.Birth){return $manual}
   return
  }
  if(!(Get-Process -Id $s.pid -ErrorAction Ignore)){return @{reason='relay-exited'}}
  if($s.source -eq 'backup'){
   $label=(Get-RoutePolicy openai).backups|Where-Object address -eq $s.route|Select-Object -ExpandProperty label -First 1
   $s|Add-Member -NotePropertyName label -NotePropertyValue $label
  }
  $s
 }catch{return @{reason='unknown'}}
}
function Invoke-RouteControl($Operation,$Options){
 . $script:LdcOpenAiHelper
 Assert-StorePath
 if($Operation -eq 'routes.get'){return Get-RoutePolicy $Options.provider}
 if($Operation -eq 'routes.set'){
  if($Options.confirmed -isnot [bool] -or !$Options.confirmed){throw 'CONFIRMATION_REQUIRED'}
  return Invoke-LdcLocked {Set-RoutePolicy $Options}
 }
 $active=Get-ActiveRelay (Get-LdcObservation)
 if(!$active.pid){throw 'RELAY_NOT_READY'}
 Save-StoreText (Join-Path $store 'relay.check') $(if($Options.manual -eq $true){'manual'}else{'event'})
 @{queued=$true}
}
function Test-IdleEvidence($Record,$Engine,$Written){
 if(!$Record -or $Record.provider -ne 'openai' -or $Record.engine_pid -ne $Engine.ProcessId -or
    $Record.active_requests -isnot [array] -or $Record.active_requests.Count -or
    $Record.active_executions -isnot [array] -or $Record.active_executions.Count){return $false}
 $birth=[datetimeoffset]::Parse($Record.engine_birth_utc).UtcDateTime
 [math]::Abs(($birth-$Engine.CreationDate.ToUniversalTime()).TotalSeconds) -lt 5 -and ([datetime]::UtcNow-$Written).TotalSeconds -gt 12
}
function Assert-IdleRoute($Expected) {
 $actual=Get-LdcObservation -IncludeHealth
 $active=Get-ActiveRelay $actual
 $cfg=Get-LdcConfiguration
 if(!$active.pid -or !$active.route -or $active.reason -eq 'access-restricted' -or $cfg.proxy -or
    $actual.Pid -ne $Expected.pid -or [string]$actual.Birth -ne $Expected.birth -or
    $cfg.revision -cne $Expected.revision -or $actual.Version.Id -ne $cfg.target.version -or
    $actual.Mode -ne $cfg.target.mode -or $actual.Health.PollFailures -lt 3 -or
    $actual.Health.Control -notin 'disconnected','failed','offline' -or
    ([datetime]::UtcNow-([datetimeoffset]::Parse($active.lastSuccess)).UtcDateTime).TotalSeconds -gt 100){throw 'RECOVERY_UNCONFIRMED'}
 $children=@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($actual.Pid)"|Where-Object Name -ne 'conhost.exe')
 if($children.Count -ne 1 -or $children[0].Name -ne 'node.exe' -or $children[0].CommandLine -notmatch 'stdio\.mjs'){throw 'RECOVERY_UNCONFIRMED'}
 $engine=$children[0]
 if(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($engine.ProcessId)"|Where-Object Name -ne 'conhost.exe'){throw 'RECOVERY_UNCONFIRMED'}
 $files=@(Get-ChildItem -LiteralPath (Join-Path $script:Project 'engine/runtime/observability') -Filter "active.$($engine.ProcessId)_*.json" -File)
 if($files.Count -ne 1 -or !(Test-IdleEvidence (Read-LdcJson $files[0].FullName) $engine $files[0].LastWriteTimeUtc)){throw 'RECOVERY_UNCONFIRMED'}
 "$($engine.ProcessId)-$($files[0].LastWriteTimeUtc.Ticks)-$($active.pid)"
}
