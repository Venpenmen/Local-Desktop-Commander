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
$selected=@(Get-ProxyCandidates)
if(($selected[0..2] -join ',') -ne 'http://127.0.0.1:7771,http://127.0.0.1:7772,http://127.0.0.1:7773'){throw "AUTO_FAILED $selected"}
Write-Output 'PASS manual fail closed, direct, automatic precedence'
