$ErrorActionPreference='Stop'
$root=Join-Path $env:TEMP ('ldc-route-api-'+[guid]::NewGuid().ToString('N'))
$env:LOCALAPPDATA=Join-Path $root 'local'
$dir=Join-Path $root 'management'
$null=[IO.Directory]::CreateDirectory($dir)
Copy-Item "$PSScriptRoot/../management/*.ps1" $dir
Copy-Item "$PSScriptRoot/../management/versions.example.json" "$dir/versions.json"
function Request($op,$arguments,$errorCode){
 $json=@{protocol=1;id='1';operation=$op;arguments=$arguments}|ConvertTo-Json -Depth 6 -Compress
 $reply=$json | & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "$dir/LDC-CLI.ps1" | ConvertFrom-Json
 if(!$reply -or (!$errorCode -and !$reply.ok) -or ($errorCode -and $reply.error.code -ne $errorCode)){throw "$op $($reply.error.code)"}
 $reply.result
}
if('adaptiveRoutes' -notin (Request 'capabilities' @{}).features){throw 'CAPS'}
$inputPolicy=@{confirmed=$true;provider='openai';revision='initial';backups=@(@{address='localhost:7331';label='line'});allowDirect=$false}
$policy=Request 'routes.set' $inputPolicy
if($policy.backups[0].label -ne 'line'){throw 'LABEL'}
$null=Request 'routes.set' $inputPolicy 'REVISION_CONFLICT'
if((Request 'routes.get' @{provider='gemini'}).backups.Count -ne 0){throw 'LEAK'}
if((Request 'routes.get' @{provider='openai'}).allowDirect){throw 'DIRECT'}
$null=Request 'routes.recover' @{confirmed=$true} 'RECOVERY_UNCONFIRMED'
'PASS route protocol and unsafe recovery denial'

. "$dir/LDC-RouteControl.ps1"
$engine=@{CreationDate=[datetime]::UtcNow;ProcessId=123}
$record=@{engine_pid=123;provider='openai';engine_birth_utc=$engine.CreationDate.ToString('o');active_requests=@();active_executions=@()}
$old=[datetime]::UtcNow.AddSeconds(-30)
if(!(Test-IdleEvidence $record $engine $old)){throw 'IDLE'}
if(Test-IdleEvidence $record $engine ([datetime]::UtcNow)){throw 'RACE'}
foreach($v in 'active_requests','active_executions'){
 $record[$v]=@(1)
 if(Test-IdleEvidence $record $engine $old){throw 'ACTIVE'}
 $record[$v]=$null
 if(Test-IdleEvidence $record $engine $old){throw 'UNKNOWN'}
 $record[$v]=@()
}
'PASS idle evidence, task and incomplete snapshots'
