# Read-only management probe. Persist only fixed reason codes, never raw responses.
function Test-LdcManagementReply($text,$exitCode,$requestId,$expectedKey){
 if([string]::IsNullOrWhiteSpace($text)){return 'EMPTY_OUTPUT'}
 try{$response=$text|ConvertFrom-Json -ErrorAction Stop}catch{return 'INVALID_JSON'}
 if(!$response -or $response -is [array]){return 'INVALID_RESPONSE'}
 $fields=$response.PSObject.Properties
 if(!$fields['ok'] -or $response.ok -isnot [bool]){return 'INVALID_RESPONSE'}
 if(!$response.ok){
  if($fields['error'] -and $response.error -and $response.error.PSObject.Properties['code']){
   $code=[string]$response.error.code
   if($code -cin 'INITIALIZATION_OR_PARSE_FAILED','INSTANCE_MISMATCH','INVALID_REQUEST','INVALID_CONFIG','OPERATION_FAILED','BUSY','INSTALL_BUSY','RECOVERY_REQUIRED'){return $code}
  }
  return 'CLI_ERROR'
 }
 if($exitCode -ne 0){return 'NONZERO_EXIT'}
 if(!$fields['id'] -or $response.id -cne $requestId -or !$fields['protocol'] -or $response.protocol -ne 1){return 'PROTOCOL_MISMATCH'}
 if(!$fields['instance'] -or $response.instance -cne $expectedKey){return 'INSTANCE_MISMATCH'}
 try{
  if($response.result.instance.key -cne $expectedKey){return 'INSTANCE_MISMATCH'}
  if($response.result.actual.state -ne 'stopped' -or $response.result.gemini.state -ne 'stopped' -or ($response.result.PSObject.Properties['claude'] -and $response.result.claude -and $response.result.claude.state -ne 'stopped')){return 'UNEXPECTED_RUNTIME_STATE'}
 }catch{return 'INVALID_STATE'}
 return 'PASS'
}

function Invoke-LdcManagementVerification($installRoot,$evidence,[int]$timeoutMs=30000){
 . (Join-Path $PSScriptRoot 'LDC-Instance.ps1')
 $expectedKey=(Resolve-LdcInstance $installRoot).key
 $entry=Join-Path $installRoot 'management/LDC-CLI.ps1'
 foreach($attempt in 1..2){
  $id=[guid]::NewGuid().ToString('N')
  $info=New-Object Diagnostics.ProcessStartInfo
  $info.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $info.Arguments='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$entry+'"'
  $info.WorkingDirectory=$installRoot
  $info.CreateNoWindow=$true
  $info.UseShellExecute=$false
  $info.RedirectStandardInput=$true
  $info.RedirectStandardOutput=$true
  $info.RedirectStandardError=$true
  $utf8=[Text.UTF8Encoding]::new($false)
  $info.StandardOutputEncoding=$utf8
  $info.StandardErrorEncoding=$utf8
  $proc=$null
  $exitCode=$null
  $outChars=0
  $errChars=0
  $reason='PROBE_LAUNCH_FAILED'
  $watch=[Diagnostics.Stopwatch]::StartNew()
  try{
   $proc=[Diagnostics.Process]::Start($info)
   $stdout=$proc.StandardOutput.ReadToEndAsync()
   $stderr=$proc.StandardError.ReadToEndAsync()
   $reason='PROBE_IO_FAILED'
   $inputLine=@{protocol=1;id=$id;operation='state';instance=$expectedKey}|ConvertTo-Json -Compress
   $writer=[IO.StreamWriter]::new($proc.StandardInput.BaseStream,$utf8)
   $writer.WriteLine($inputLine)
   $writer.Close()
   if(!$proc.WaitForExit($timeoutMs)){
    $reason='TIMEOUT'
    try{$proc.Kill();$null=$proc.WaitForExit(3000)}catch{}
   }elseif(!$stdout.Wait(2000) -or !$stderr.Wait(2000)){$reason='PIPE_TIMEOUT'}
   else{
    $exitCode=$proc.ExitCode
    $outChars=$stdout.Result.Length
    $errChars=$stderr.Result.Length
    $reason=Test-LdcManagementReply $stdout.Result $exitCode $id $expectedKey
   }
  }catch{}finally{if($proc){$proc.Dispose()}}
  $record=[ordered]@{utc=[datetime]::UtcNow.ToString('o');id=$id;attempt=$attempt;elapsedMs=$watch.ElapsedMilliseconds;exitCode=$exitCode;stdoutChars=$outChars;stderrChars=$errChars;reason=$reason}
  [IO.File]::AppendAllText($evidence,(ConvertTo-Json $record -Compress)+[Environment]::NewLine,$utf8)
  if($reason -eq 'PASS'){return}
  if($reason -notin 'EMPTY_OUTPUT','TIMEOUT','PIPE_TIMEOUT','BUSY','PROBE_IO_FAILED' -or $attempt -eq 2){throw "MANAGEMENT_VERIFICATION_FAILED:$reason"}
  Start-Sleep -Milliseconds 750
 }
}
