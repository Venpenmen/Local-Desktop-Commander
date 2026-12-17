#Requires -Version 5.1
param(
 [ValidateSet('Start','Status','Stop','Configure','Forget','Diagnose','Network','SelfTest','Prepare','Routes')][string]$Action='Start',
 [ValidateSet('terminal','files')][string]$Mode='terminal',
 [ValidateSet('p6')][string]$Version='p6'
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'LDC-Instance.ps1')
$instance = Resolve-LdcInstance $root
$store = Join-Path $env:LOCALAPPDATA ('LocalDC-Instances\' + $instance.key)
$cred=Join-Path $store 'tunnel.dpapi'
$config=Join-Path $store 'network.json'
function Assert-StorePath {
 foreach($path in (Split-Path -Parent $store),$store,$cred,$config){
  $item=Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
  if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw '拒绝使用重解析的凭据或配置路径。'}
 }
}
function Save-StoreText([string]$path,[string]$value){
 Assert-StorePath
 $null=[IO.Directory]::CreateDirectory($store)
 $tmp=Join-Path $store ([guid]::NewGuid().ToString('N')+'.tmp')
 try {
  [IO.File]::WriteAllText($tmp,$value,[Text.Encoding]::UTF8)
  if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,$tmp+'.old')}else{[IO.File]::Move($tmp,$path)}
 } finally {[IO.File]::Delete($tmp);[IO.File]::Delete($tmp+'.old')}
}
function Save-Secret {
 $s=Read-Host '输入隧道密钥（隐藏输入，使用 DPAPI 加密保存）' -AsSecureString
 try {
  if($s.Length -eq 0){throw '密钥不能为空。'}
  Save-StoreText $cred ($s|ConvertFrom-SecureString)
  Write-Host '已为当前 Windows 用户加密保存密钥。'
 } finally {$s.Dispose()}
}
function Test-Endpoint([string]$proxy,[int]$connectSeconds,[int]$totalSeconds,[switch]$Http11) {
 $curl=(Get-Command curl.exe -CommandType Application|Select-Object -First 1).Source
 $a=@('--disable','--silent','--output','NUL','--write-out','%{http_code}',
     '--connect-timeout',[string]$connectSeconds,'--max-time',[string]$totalSeconds)
 if($proxy){$a+=@('--noproxy','localhost,127.0.0.1','--proxy',$proxy)}else{$a+=@('--noproxy','*')}
 if($Http11){$a+='--http1.1'}
 $a+='https://api.openai.com/v1/models'
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $code=& $curl @a
 $exitCode=$LASTEXITCODE
 $category=switch($exitCode){
  0 {if("$code" -eq '401'){'ok'}else{'http-status'}}
  28 {'timeout'}
  {$_ -in 35,51,58,59,60,77,80,82,83,90,91} {'tls'}
  {$_ -in 5,7,97} {if($proxy){'proxy-connect'}else{'direct-connect'}}
  default {'transport'}
 }
 [pscustomobject]@{ok=($category -eq 'ok');category=$category;exitCode=$exitCode
  status=if("$code" -match '^\d{3}$'){"$code"}else{'000'};elapsedMs=$timer.ElapsedMilliseconds}
}
function Convert-LocalProxy([string]$value) {
 if(!$value){return}
 if($value -match '^(?:http://)?(?:127\.0\.0\.1|localhost):([0-9]{1,5})/?$'){
  $port=[int]$Matches[1]
  if($port -ge 1 -and $port -le 65535){return "http://127.0.0.1:$port"}
 }
}
function Get-ProxyCandidates {
 Assert-StorePath
 $values=@()
 if(Test-Path -LiteralPath $config){
  try {
   $j=Get-Content -LiteralPath $config -Raw|ConvertFrom-Json
   if($j.proxy -eq 'DIRECT'){return @()}
   $configured=Convert-LocalProxy ([string]$j.proxy)
   if(!$configured){throw 'invalid'}
   return @($configured)
  } catch {throw 'INVALID_MANUAL_PROXY'}

 }
 return Get-AutoRoutes 'openai'
}
. (Join-Path $PSScriptRoot 'LDC-Routes.ps1')
function Get-ProxyChoice {
 $timer=[Diagnostics.Stopwatch]::StartNew()
 Write-Host '正在预检 OpenAI HTTPS，网络探测最长约 32 秒。'
 $first=$true
 $candidates=@(Get-ProxyCandidates)
 $left=$candidates.Count
 foreach($p in $candidates){
  $left--
  if($first){$total=12;$connect=10}else{$total=8;$connect=6}
  $remaining=[int][Math]::Floor(28-$timer.Elapsed.TotalSeconds)
  $total=[Math]::Min($total,[int][Math]::Ceiling($remaining/($left+1)))
  if($remaining -lt 1){break}
  $total=[Math]::Min($total,$remaining)
  $result=Test-Endpoint $p ([Math]::Min($connect,$total)) $total
  Write-Host ("HTTPS 预检 {0}: {1}, curl={2}, HTTP={3}, {4}ms" -f $p,$result.category,$result.exitCode,$result.status,$result.elapsedMs)
  if($result.status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
  if($result.ok){return $p}
  if($first -and ($result.category -in 'timeout','tls','transport') -and $result.exitCode -notin 51,58,59,60,77,80,82,83,90,91){
   $remaining=[int][Math]::Floor(28-$timer.Elapsed.TotalSeconds)
   # Do not spend the next route's handshake budget retrying a stale proxy.
   $remaining-=($left*7)
   if($remaining -ge 3){
    $total=[Math]::Min(12,$remaining)
    $result=Test-Endpoint $p ([Math]::Min(10,$total)) $total -Http11:($result.exitCode -eq 35)
    Write-Host ("HTTPS 预检 {0}（重试）: {1}, curl={2}, HTTP={3}, {4}ms" -f $p,$result.category,$result.exitCode,$result.status,$result.elapsedMs)
    if($result.status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
    if($result.ok){return $p}
   }
  }
  $first=$false
 }
 if((Test-Path -LiteralPath $config) -and (Get-Content -LiteralPath $config -Raw|ConvertFrom-Json).proxy -ne 'DIRECT'){throw 'MANUAL_PROXY_UNAVAILABLE'}
 if(!(Test-Path -LiteralPath $config) -and !(Get-RoutePolicy openai).allowDirect){throw 'NO_ALLOWED_ROUTE'}
 $result=Test-Endpoint '' 2 4
 if($result.status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
 Write-Host ("HTTPS 预检 DIRECT: {0}, curl={1}, HTTP={2}, {3}ms" -f $result.category,$result.exitCode,$result.status,$result.elapsedMs)
 if($result.ok){return 'DIRECT'}
 throw 'OpenAI HTTPS 预检失败，请检查上方各路线结果。'
}
function Set-ProxyEnvironment([string]$proxy){
 foreach($n in 'HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','CONTROL_PLANE_HTTP_PROXY'){
  [Environment]::SetEnvironmentVariable($n,$null,'Process')
 }
 if($proxy -ne 'DIRECT'){$env:HTTP_PROXY=$proxy;$env:HTTPS_PROXY=$proxy}
 $env:NO_PROXY='localhost,127.0.0.1,::1'
}
function Load-Secret {
 Assert-StorePath
 try {$s=Get-Content -LiteralPath $cred -Raw|ConvertTo-SecureString} catch {throw '加密密钥无法读取或解密，请通过菜单 12 更换。'}
 try {
  $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try {return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}
  finally {[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}
 } finally {$s.Dispose()}
}
function Initialize-LaunchEnvironment {
 $proxy=Get-ProxyChoice
 $auto=!(Test-Path -LiteralPath $config)
 if($auto){Save-StoreText (Join-Path $store 'openai.last-route') $proxy}
 Write-Host "OpenAI HTTPS 预检通过，路径：$proxy。隧道鉴权仍待实际连接。"
 if(!$env:CONTROL_PLANE_API_KEY){
  if(!(Test-Path -LiteralPath $cred)){Save-Secret}
  $env:CONTROL_PLANE_API_KEY=Load-Secret
  if(!$env:CONTROL_PLANE_API_KEY){throw '已保存密钥为空，请通过菜单 12 更换。'}
  Write-Host '已自动载入当前用户的加密密钥。'
 }
 if($auto){
  $env:LDC_ROUTE_BOOT=@{store=$store;route=$proxy;https=(Convert-LocalProxy $env:HTTPS_PROXY);http=(Convert-LocalProxy $env:HTTP_PROXY);all=(Convert-LocalProxy $env:ALL_PROXY)}|ConvertTo-Json -Compress
 }else{Remove-Item Env:LDC_ROUTE_BOOT -ErrorAction Ignore}
 Set-ProxyEnvironment $proxy
}
if($MyInvocation.InvocationName -eq '.'){return}
Assert-StorePath
if($instance.transport -eq 'local-dev'){throw '本地测试实例不使用托管隧道或 OpenAI 凭据。'}
if($Action -eq 'Routes'){
 [Console]::OutputEncoding=New-Object Text.UTF8Encoding($false)
 if(Test-Path -LiteralPath $config){throw 'MODE_CHANGED'}
 $policy=Get-RoutePolicy openai
 @{routes=@(Get-AutoRoutes openai);direct=$policy.allowDirect;sources=$script:routeSources}|ConvertTo-Json -Compress
 return
}
if($Action -eq 'Network'){
 $v=Read-Host '本地 HTTP 代理（127.0.0.1:端口），AUTO 恢复自动选择，回车保留'
 if(!$v){return}
 if($v -eq 'AUTO'){if(Test-Path -LiteralPath $config){Remove-Item -LiteralPath $config};return}
 $p=Convert-LocalProxy $v
 if(!$p){throw '仅允许本机回环 HTTP 代理。'}
 Save-StoreText $config (@{proxy=$p}|ConvertTo-Json)
 Write-Host '已保存本地代理设置。'

 return
}
if($Action -eq 'Prepare'){Initialize-LaunchEnvironment;return}
if($Action -eq 'SelfTest'){
 $actual=Get-ProxyChoice
 Write-Host "LIVE_PROXY_PASS $actual"
 if((Convert-LocalProxy 'localhost:7897') -ne 'http://127.0.0.1:7897' -or (Convert-LocalProxy 'http://example.com:7897') -or (Convert-LocalProxy 'localhost:65536')){throw 'Proxy validation failed'}
 Write-Host 'PROXY_VALIDATION_PASS'
 $fake=[guid]::NewGuid().ToString('N')
 $secure=ConvertTo-SecureString $fake -AsPlainText -Force
 try {$encrypted=$secure|ConvertFrom-SecureString}finally{$secure.Dispose()}
 if($encrypted.Contains($fake)){throw 'Plaintext stored'}
 $restored=$encrypted|ConvertTo-SecureString
 try {
  $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($restored)
  try {if([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) -ne $fake){throw 'DPAPI mismatch'}}
  finally {[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}
 }finally{$restored.Dispose()}
 Write-Host 'DPAPI_ROUNDTRIP_PASS'
 function Get-ProxyCandidates {return @('http://127.0.0.1:7897')}
 function Test-Endpoint([string]$proxy){return @{ok=(!$proxy);category='test';exitCode=0;status='401';elapsedMs=0}}
 if((Get-ProxyChoice) -ne 'DIRECT'){throw 'Fallback failed'}
 Write-Host 'DIRECT_FALLBACK_PASS'
 function Test-Endpoint([string]$proxy){return @{ok=$false;category='test';exitCode=7;status='000';elapsedMs=0}}
 $blocked=$false
 try {$null=Get-ProxyChoice}catch{$blocked=$true}
 if(!$blocked){throw 'Failure did not block startup'}
 Write-Host 'ALL_ROUTES_FAILED_PASS'
 return
}
if($Action -eq 'Configure'){
 Save-Secret
 return
}
if($Action -eq 'Forget'){
 if((Read-Host '清除已保存的加密密钥？输入 Y 确认') -eq 'Y' -and (Test-Path -LiteralPath $cred)){Remove-Item -LiteralPath $cred;Write-Host "已清除加密密钥。"}
 return
}
if($Action -eq 'Diagnose'){
 Write-Host ('已保存加密密钥：'+(Test-Path -LiteralPath $cred))
 Write-Host ('OpenAI HTTPS 预检通过，路径：'+(Get-ProxyChoice))
 return
}
$launcher=Join-Path $root 'engine\LocalDC.ps1'
if($Action -ne 'Start'){& $launcher -Action $Action;exit $LASTEXITCODE}
if(@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'"|Where-Object {$_.ExecutablePath -eq (Join-Path $root 'transports\openai\bin\tunnel-client.exe')}).Count){throw '已有 Local DC 隧道运行，请通过管理菜单切换。'}
$old=@{}
foreach($n in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY','CONTROL_PLANE_HTTP_PROXY','CONTROL_PLANE_API_KEY')){$old[$n]=[Environment]::GetEnvironmentVariable($n,'Process')}
try {
 Initialize-LaunchEnvironment
 if($Mode -eq 'terminal'){& $launcher -Action Start -Terminal}else{& $launcher -Action Start}
 exit $LASTEXITCODE
} finally {foreach($n in $old.Keys){[Environment]::SetEnvironmentVariable($n,$old[$n],'Process')}}