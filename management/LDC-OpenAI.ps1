$script:LdcOpenAiHelper = Join-Path $PSScriptRoot 'LDC-Stable.ps1'

function Get-LdcOpenAiProfilePath {
    if ($script:Versions -and $script:Versions.Count -gt 0) {
        $selection = Get-LdcSelection
        if ($selection -and $selection.target -and $script:Versions.ContainsKey([string]$selection.target.version)) {
            $profile = [string]$script:Versions[[string]$selection.target.version].Profile
            if ($profile) { return $profile }
        }
    }
    Join-Path $script:Root 'engine\profile.local.yaml'
}

function Get-LdcOpenAiTunnelId {
    $profile = Get-LdcOpenAiProfilePath
    if (!$profile -or !(Test-Path -LiteralPath $profile -PathType Leaf)) { return $null }
    Assert-LdcPlainPath $profile
    foreach ($line in (Get-Content -LiteralPath $profile -Encoding UTF8)) {
        if ($line -match '^\s*tunnel_id\s*:\s*"?([^"#\r\n]+?)"?\s*(?:#.*)?$') {
            $val = $Matches[1].Trim()
            if ($val) { return $val }
        }
    }
    $null
}

function Get-LdcOpenAiSettings {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    $proxy = $null
    if (Test-Path -LiteralPath $config -PathType Leaf) {
        $stored = Get-Content -LiteralPath $config -Raw -Encoding UTF8 | ConvertFrom-Json
        $proxy = if($stored.proxy -eq 'DIRECT'){'DIRECT'}else{Convert-LocalProxy ([string]$stored.proxy)}
    }
    @{proxy=$proxy; tunnelId=(Get-LdcOpenAiTunnelId); credentialConfigured=(Test-Path -LiteralPath $cred -PathType Leaf)}
}

function Set-LdcOpenAiTunnelId([string]$TunnelId) {
    if ($null -eq $TunnelId) { throw 'INVALID_ARGUMENT' }
    $normalized = $TunnelId.Trim()
    if ($normalized -cnotmatch '^tunnel_[a-zA-Z0-9_-]{8,128}$') { throw 'INVALID_ARGUMENT' }
    $obs = Get-LdcObservation
    if ($obs.State -ne 'stopped') { throw 'STOP_BEFORE_CHANGE' }
    $profile = Get-LdcOpenAiProfilePath
    if (!$profile -or !(Test-Path -LiteralPath $profile -PathType Leaf)) { throw 'OPERATION_FAILED' }
    Assert-LdcPlainPath $profile
    $raw = [IO.File]::ReadAllText($profile, [Text.Encoding]::UTF8)
    $updated = if ($raw -match '(?m)^(\s*tunnel_id\s*:\s*).*$') {
        [regex]::Replace($raw, '(?m)^(\s*tunnel_id\s*:\s*).*$', ('$1"' + $normalized + '"'), 1)
    } elseif ($raw -match '(?m)^control_plane\s*:\s*$') {
        [regex]::Replace($raw, '(?m)^(control_plane\s*:\s*)$', ('$1' + "`r`n  tunnel_id: `"" + $normalized + '"'), 1)
    } else {
        throw 'OPERATION_FAILED'
    }
    $dir = Split-Path -Parent $profile
    $tmp = Join-Path $dir ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($tmp, $updated, (New-Object Text.UTF8Encoding($false)))
        [IO.File]::Replace($tmp, $profile, $tmp + '.old')
    } finally {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
        if ([IO.File]::Exists($tmp + '.old')) { [IO.File]::Delete($tmp + '.old') }
    }
}

function Set-LdcOpenAiCredential([string]$Secret) {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    if ([string]::IsNullOrWhiteSpace($Secret)) { throw 'INVALID_ARGUMENT' }
    $trimmed = $Secret.Trim()
    if ($trimmed.Length -lt 8 -or $trimmed.Length -gt 512 -or $trimmed -match '[\r\n]') { throw 'INVALID_ARGUMENT' }
    $secure = New-Object System.Security.SecureString
    try {
        foreach ($ch in $trimmed.ToCharArray()) { $secure.AppendChar($ch) }
        $secure.MakeReadOnly()
        Save-StoreText $cred ($secure | ConvertFrom-SecureString)
    } finally {
        $secure.Dispose()
    }
}

function Clear-LdcOpenAiCredential {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    if ([IO.File]::Exists($cred)) { [IO.File]::Delete($cred) }
}

function Set-LdcOpenAiProxy($Proxy) {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    if ($null -eq $Proxy) {
        [IO.File]::Delete($config)
        return
    }
    if ($Proxy -isnot [string]) { throw 'INVALID_ARGUMENT' }
    $normalized = if($Proxy -eq 'DIRECT'){'DIRECT'}else{Convert-LocalProxy $Proxy}
    if (!$normalized) { throw 'INVALID_ARGUMENT' }
    Save-StoreText $config (@{proxy=$normalized} | ConvertTo-Json -Compress)
}

function Get-LdcOpenAiDiagnosis {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    try {
        $route = Get-ProxyChoice
        @{reachable=$true; route=$route}
    } catch {
        @{reachable=$false; route=$null;reason=$(if($_.Exception.Message -eq 'ACCESS_RESTRICTED'){'access-restricted'}else{'unavailable'})}
    }
}

function Get-LdcOpenAiDescriptor($Health) {
    @{
        id='openai'; name='OpenAI Secure MCP Tunnel'; contract=1; version='0.0.21'; type='tunnel'; engineProtocol='mcp-stdio'
        configuration=@{proxy=@{type='loopback-http-or-null'}}
        credentials=@{type='windows-dpapi'; configured=(Get-LdcOpenAiSettings).credentialConfigured}
        capabilities=@('start','stop','health','diagnose','logs','events')
        health=$Health; connection=$Health.Control
    }
}

function Invoke-LdcOpenAiLaunch($Version,[string]$RunMode) {
    $saved = @{}
    foreach ($name in 'HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY','CONTROL_PLANE_HTTP_PROXY','CONTROL_PLANE_API_KEY','LOCAL_DC_INSTANCE_KEY','LOCAL_DC_PROVIDER','LDC_ROUTE_BOOT') {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
    }
    try {
        $env:LOCAL_DC_INSTANCE_KEY = $script:Instance.key
        $env:LOCAL_DC_PROVIDER = 'openai'
        & $script:LdcOpenAiHelper -Action Prepare
        $global:LASTEXITCODE = 0
        if ($RunMode -eq 'terminal') { & $Version.Launcher -Action Start -Terminal }
        else { & $Version.Launcher -Action Start }
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name,$saved[$name],'Process') }
    }
}
