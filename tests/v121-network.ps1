$ErrorActionPreference='Stop'
$env:LOCALAPPDATA=Join-Path $env:TEMP ('ldc-network-'+[guid]::NewGuid().ToString('N'))
. (Join-Path $PSScriptRoot '../management/LDC-Stable.ps1')
function Test-Endpoint([string]$proxy){
 $script:routes.Add($proxy)
 return @{ok=(!$proxy);category='test';exitCode=0;status=401;elapsedMs=0}
}
$script:routes=[Collections.Generic.List[string]]::new()
Save-StoreText $config '{"proxy":"http://127.0.0.1:7001"}'
try{$null=Get-ProxyChoice;throw 'MANUAL_FELL_THROUGH'}catch{if($_.Exception.Message -ne 'MANUAL_PROXY_UNAVAILABLE'){throw}}
if($routes.Count -ne 1 -or $routes[0] -ne 'http://127.0.0.1:7001'){throw 'MANUAL_FAILED'}
$routes.Clear()
Save-StoreText $config '{"proxy":"DIRECT"}'
if((Get-ProxyChoice) -ne 'DIRECT' -or $routes.Count -ne 1 -or $routes[0]){throw 'DIRECT_FAILED'}
[IO.File]::Delete($config)
Save-StoreText (Join-Path $store 'openai.last-route') 'http://127.0.0.1:7771'
$env:HTTPS_PROXY='http://127.0.0.1:7773'
function Get-ItemProperty {return @{ProxyEnable=1;ProxyServer='http=127.0.0.1:7772'}}
$env:ALL_PROXY=$null
$env:HTTP_PROXY=$null
if('http://127.0.0.1:7771' -in @(Get-ProxyCandidates)){throw 'STALE_ROUTE'}
foreach($p in 'gemini','openai'){
 $null=Set-RoutePolicy @{provider=$p;revision='initial';allowDirect=$false;backups=@(@{address='localhost:7771';label='test'})}
}
$selected=@(Get-ProxyCandidates)
if(($selected[0..2] -join ',') -ne 'http://127.0.0.1:7771,http://127.0.0.1:7772,http://127.0.0.1:7773'){throw "AUTO_FAILED $selected"}
Write-Output 'PASS manual fail closed, direct, automatic precedence'
# The retired listener fails immediately. The new one needs 3 s for CONNECT + TLS.
$routes.Clear()
function Test-Endpoint([string]$proxy,[int]$connectSeconds,[int]$totalSeconds,[switch]$Http11){
 $script:routes.Add($proxy)
 $ok=($proxy -eq 'http://127.0.0.1:7772' -and $connectSeconds -ge 3 -and $totalSeconds -ge 4)
 return @{ok=$ok;category='test';exitCode=7;status=0;elapsedMs=0}
}
if((Get-ProxyChoice) -ne 'http://127.0.0.1:7772' -or $routes.Count -ne 2){throw 'SLOW_CURRENT_PROXY_SKIPPED'}
Write-Output 'PASS retired route followed by slower current proxy'
$script:Project=Split-Path $PSScriptRoot
$script:DataDir=$env:LOCALAPPDATA
$script:LdcOpenAiHelper=Join-Path $script:Project 'management/LDC-Stable.ps1'
. (Join-Path $script:Project 'management/LDC-Gemini.ps1')
Save-StoreText (Join-Path $store 'gemini.last-route') 'http://127.0.0.1:7771'
$routes.Clear()
function curl.exe {
 $route=$args[[array]::IndexOf($args,'--proxy')+1]
 $script:routes.Add($route)
 $connect=$args[[array]::IndexOf($args,'--connect-timeout')+1]
 if($route -eq 'http://127.0.0.1:7772' -and [int]$connect -ge 3){$script:LASTEXITCODE=0;return '200'}
 $script:LASTEXITCODE=7
 return '000'
}
$choice=Resolve-GeminiRoute
if(!$choice.enabled -or $choice.address -ne 'http://127.0.0.1:7772' -or $routes.Count -ne 2){throw 'GEMINI_SLOW_PROXY_SKIPPED'}
if([IO.File]::ReadAllText((Join-Path $store 'openai.last-route')) -ne 'http://127.0.0.1:7771'){throw 'ROUTE_CROSSED'}
Write-Output 'PASS Gemini proxy fallback and independent route memory'

$pol=Get-RoutePolicy gemini
$null=Set-RoutePolicy @{provider='gemini';revision=$pol.revision;allowDirect=$false;backups=@(@{address='localhost:8871';label='a'})}
if('http://127.0.0.1:7771' -in @(Get-AutoRoutes gemini) -or 'http://127.0.0.1:8871' -in @(Get-AutoRoutes openai)){throw 'CROSSED'}
function Test-Endpoint {return @{ok=$false;category='http-status';status=403}}
try{$null=Get-ProxyChoice;throw 'RESTRICTED'}catch{if($_.Exception.Message -ne 'ACCESS_RESTRICTED'){throw}}
function curl.exe {$script:LASTEXITCODE=7;return '000'}
try{$null=Resolve-GeminiRoute;throw 'DIRECT_LEAK'}catch{if($_.Exception.Message -ne 'NO_ALLOWED_ROUTE'){throw}}
Write-Output 'PASS independent policy, forbidden and blocked direct'

# A prior external relay is an ordinary manual proxy until explicitly cleared.
Save-StoreText $config '{"proxy":"http://127.0.0.1:7331"}'
if((Get-ProxyCandidates) -ne 'http://127.0.0.1:7331'){throw 'LEGACY_CHANGED'}
. (Join-Path $script:Project 'management/LDC-OpenAI.ps1')
Set-LdcOpenAiProxy $null
if(Test-Path -LiteralPath $config){throw 'LEGACY_NOT_CLEARED'}
if('http://127.0.0.1:7331' -in @(Get-ProxyCandidates)){throw 'LEGACY_ROUTE_REUSED'}
Write-Output 'PASS explicit migration from manual relay to native auto'
