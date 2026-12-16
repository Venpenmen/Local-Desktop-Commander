param([string]$Fixture,[int]$Rounds=5)
$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot
. (Join-Path $base 'management/LDC-Verify.ps1')
$env:LOCALAPPDATA=Join-Path $base 'test-runtime/v121-verify'
$dir=Join-Path $env:LOCALAPPDATA ('case-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory((Join-Path $dir 'management'))|Out-Null
$proof=Join-Path $dir 'observations.jsonl'
$cli=Join-Path $dir 'management/LDC-CLI.ps1'
$cases=@{
 'EMPTY_OUTPUT'='exit 1'
 'INVALID_JSON'='Write-Output "not-json"'
 'NONZERO_EXIT'='Write-Output ''{"ok":true}'';exit 4'
 'INSTANCE_MISMATCH'='Write-Output ''{"ok":false,"error":{"code":"INSTANCE_MISMATCH"}}'';exit 1'
 'TIMEOUT'='Start-Sleep -Seconds 30'
 'INITIALIZATION_OR_PARSE_FAILED'='[Console]::Error.WriteLine("SENSITIVE_CANARY");Write-Output ''{"ok":false,"error":{"code":"INITIALIZATION_OR_PARSE_FAILED"}}'';exit 1'
}
foreach($c in $cases.GetEnumerator()){
 [IO.File]::WriteAllText($cli,$c.Value)
 try{Invoke-LdcManagementVerification $dir $proof 4500;throw 'UNEXPECTED_SUCCESS'}
 catch{if($_.Exception.Message -ne ('MANAGEMENT_VERIFICATION_FAILED:'+$c.Key)){throw}}
 Write-Output ('PASS '+$c.Key)
}
if([IO.File]::ReadAllText($proof).Contains('CANARY')){throw 'SENSITIVE_OUTPUT_LEAK'}
if($Fixture){
 $root=(Resolve-Path $Fixture).Path
 for($i=1;$i -le $Rounds;$i++){
  Invoke-LdcManagementVerification $root $proof
 }
}
Write-Output $proof
