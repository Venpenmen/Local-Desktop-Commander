# Built-in trusted Gemini Web MCP Transport adapter for Local DC management API v1.
# Reuses transports/gemini/ (runner, bridge, oauth-gateway, tunnel-manager, secret-store)
# via a detached host process (host.mjs) and stateless offline admin helper (admin.mjs).

$script:GeminiPackageDir = Join-Path $script:Project 'transports\gemini'
$script:GeminiHostScript = Join-Path $script:GeminiPackageDir 'host.mjs'
$script:GeminiAdminScript = Join-Path $script:GeminiPackageDir 'admin.mjs'
$script:GeminiRuntimeDir = Join-Path $script:DataDir 'gemini'
$script:GeminiInstanceId = 'gemini-' + $script:Instance.id

$script:GeminiProxyPath = Join-Path $script:GeminiRuntimeDir ($script:GeminiInstanceId + '.proxy.json')

function Convert-GeminiProxyAddress($Address) {
    if ($null -eq $Address) { return $null }
    if ($Address -isnot [string] -or $Address -match '[\r\n]') { throw 'INVALID_ARGUMENT' }
    . $script:LdcOpenAiHelper
    $normalized = Convert-LocalProxy $Address
    if (!$normalized) { throw 'INVALID_ARGUMENT' }
    $normalized
}

function Get-GeminiProxy {
    $saved = Read-LdcJson $script:GeminiProxyPath
    if ($null -eq $saved -and ![IO.File]::Exists($script:GeminiProxyPath)) {
        return @{mode='direct';enabled=$false; address=$null; revision='initial'}
    }
    if ($saved.enabled -isnot [bool] -or !$saved.revision -or ($saved.enabled -and !$saved.address)) {
        throw 'INVALID_CONFIG'
    }
    @{mode=$(if($saved.mode -eq 'auto'){'auto'}elseif($saved.enabled){'manual'}else{'direct'});enabled=$saved.enabled; address=(Convert-GeminiProxyAddress $saved.address); revision=$saved.revision}
}

function Resolve-GeminiRoute {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $routesToCheck=@(Get-AutoRoutes 'gemini')
    $remainingRoutes=$routesToCheck.Count
    foreach($route in $routesToCheck){
        $budget=[int][Math]::Floor(16-$timer.Elapsed.TotalSeconds)
        if($budget -lt 1){break}
        $timeout=[Math]::Min(7,[int][Math]::Ceiling($budget/$remainingRoutes))
        $remainingRoutes--
        $status=& curl.exe --disable --silent --output NUL --write-out '%{http_code}' --connect-timeout ([Math]::Min(5,$timeout)) --max-time $timeout --noproxy 'localhost,127.0.0.1' --proxy $route 'https://gemini.google.com/'
        if($status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
        if($LASTEXITCODE -eq 0 -and $status -match '^[23]\d\d$'){
            Save-StoreText (Join-Path $store 'gemini.last-route') $route
            return @{enabled=$true;address=$route;source=$script:routeSources[$route];verifiedUtc=[datetime]::UtcNow.ToString('o')}
        }
    }
    if(!(Get-RoutePolicy gemini).allowDirect){throw 'NO_ALLOWED_ROUTE'}
    $status=& curl.exe --disable --silent --output NUL --write-out '%{http_code}' --connect-timeout 3 --max-time 5 --noproxy '*' 'https://gemini.google.com/'
    if($status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
    if($LASTEXITCODE -ne 0 -or $status -notmatch '^[23]\d\d$'){throw 'NO_ALLOWED_ROUTE'}
    return @{enabled=$false;address=$null;source='direct';verifiedUtc=[datetime]::UtcNow.ToString('o')}
}
function Assert-GeminiProxySupport($Settings) {
    if (!$Settings.enabled) { return }
    $node = Get-LdcGeminiNodePath
    $capability = & $node -p "typeof require('node:http').setGlobalProxyFromEnv"
    if ($LASTEXITCODE -ne 0 -or $capability -ne 'function') { throw 'GEMINI_PROXY_UNSUPPORTED' }
}

function Set-GeminiProxy($Settings) {
    $current = Get-GeminiProxy
    if ($Settings.revision -cne $current.revision) { throw 'REVISION_CONFLICT' }
    if ($Settings.enabled -isnot [bool] -or !$Settings.PSObject.Properties['address']) { throw 'INVALID_ARGUMENT' }
    $address = Convert-GeminiProxyAddress $Settings.address
    if ($Settings.enabled -and !$address) { throw 'INVALID_ARGUMENT' }
    Assert-GeminiProxySupport $Settings
    if($Settings.mode -and $Settings.mode -notin 'direct','manual','auto'){throw 'INVALID_ARGUMENT'}
    if($Settings.mode -and (($Settings.mode -eq 'manual') -ne $Settings.enabled)){throw 'INVALID_ARGUMENT'}
    $next = @{mode=$(if($Settings.mode -eq 'auto'){'auto'}elseif($Settings.enabled){'manual'}else{'direct'});enabled=$Settings.enabled; address=$address; revision=[guid]::NewGuid().ToString('N')}
    Write-LdcJson $script:GeminiProxyPath $next
    $next
}

function Invoke-LdcGeminiLocked {
    param([scriptblock]$LockedAction)
    $lock = New-Object Threading.Mutex($false, "Local\LDC-management-$($script:Instance.key)-gemini")
    $locked = $false
    try {
        try { $locked = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (!$locked) { throw 'BUSY' }
        & $LockedAction
    } finally {
        if ($locked) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}

function Get-LdcGeminiNodePath {
    $cmd = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd -or !$cmd.Source) { throw 'NODE_NOT_FOUND' }
    $cmd.Source
}

function Invoke-LdcGeminiAdmin {
    param([string]$Operation, $Arguments = $null)
    Assert-LdcPlainPath $script:GeminiAdminScript
    if (!(Test-Path -LiteralPath $script:GeminiAdminScript -PathType Leaf)) { throw 'GEMINI_ADAPTER_MISSING' }
    $node = Get-LdcGeminiNodePath
    $payload = @{
        runtime = $script:GeminiRuntimeDir
        instance = $script:GeminiInstanceId
        operation = $Operation
        arguments = $(if ($null -eq $Arguments) { @{} } else { $Arguments })
    } | ConvertTo-Json -Compress -Depth 10

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $node
    $psi.Arguments = '"' + $script:GeminiAdminScript + '"'
    $psi.WorkingDirectory = $script:GeminiPackageDir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $script:Utf8
    $psi.StandardErrorEncoding = $script:Utf8

    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $writer = New-Object System.IO.StreamWriter($proc.StandardInput.BaseStream, $script:Utf8)
        $writer.WriteLine($payload)
        $writer.Flush()
        $writer.Close()
        if (!$proc.WaitForExit(20000)) {
            try { $proc.Kill() } catch {}
            throw 'OPERATION_FAILED'
        }
        if (!$outTask.Wait(2000) -or !$errTask.Wait(2000)) { throw 'OPERATION_FAILED' }
        $stdout=$outTask.Result
    } finally {
        $proc.Dispose()
    }
    if (!$stdout -or !$stdout.Trim()) { throw 'OPERATION_FAILED' }
    $resp = $stdout.Trim() | ConvertFrom-Json
    if (!$resp.ok) {
        $code = [string]$resp.error
        if ($code) { throw $code }
        throw 'OPERATION_FAILED'
    }
    return $resp.result
}

function Invoke-LdcGeminiHostHttp {
    param([int]$Port, [string]$Token, [string]$Method, [string]$Path, $Body = $null, [int]$TimeoutMs = 8000)
    $url = "http://127.0.0.1:$Port$Path"
    $req = [Net.HttpWebRequest]::Create($url)
    $req.Method = $Method
    $req.Proxy = $null
    $req.AllowAutoRedirect = $false
    $req.Timeout = $TimeoutMs
    $req.ReadWriteTimeout = $TimeoutMs
    $req.Headers.Add('Authorization', "Bearer $Token")
    if ($null -ne $Body) {
        $bytes = $script:Utf8.GetBytes(($Body | ConvertTo-Json -Compress -Depth 8))
        $req.ContentType = 'application/json; charset=utf-8'
        $req.ContentLength = $bytes.Length
        $stream = $req.GetRequestStream()
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    } elseif ($Method -eq 'POST') {
        $req.ContentLength = 0
    }
    try {
        $resp = $req.GetResponse()
        try {
            $reader = New-Object IO.StreamReader($resp.GetResponseStream(), $script:Utf8)
            try { return ($reader.ReadToEnd() | ConvertFrom-Json) } finally { $reader.Dispose() }
        } finally { $resp.Dispose() }
    } catch [Net.WebException] {
        if ($_.Exception.Response) {
            try {
                $reader = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream(), $script:Utf8)
                $errJson = $reader.ReadToEnd() | ConvertFrom-Json
                if ($errJson.error) { throw [string]$errJson.error }
            } catch {
                if ($_.Exception.Message -and $_.Exception.Message -cmatch '^[A-Z0-9_]+$') { throw $_.Exception.Message }
            }
        }
        throw 'OPERATION_FAILED'
    }
}

function Get-LdcGeminiObservation {
    $instanceDir = Join-Path $script:GeminiRuntimeDir $script:GeminiInstanceId
    $hostFile = Join-Path $instanceDir 'host.json'
    $tokenFile = Join-Path $instanceDir 'host-token.txt'

    if (!(Test-Path -LiteralPath $hostFile -PathType Leaf)) {
        return [pscustomobject]@{ State='stopped'; Pid=$null; Birth=$null; Port=$null; Token=$null; HostMeta=$null; LiveStatus=$null; Reason=$null }
    }
    try {
        Assert-LdcPlainPath $hostFile
        $meta = Read-LdcJson $hostFile
        if (!$meta -or $meta.schema -ne 1 -or !$meta.pid -or !$meta.controlPort -or $meta.instanceId -cne $script:GeminiInstanceId) {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host 元数据无效。'; Pid=$null; Birth=$null }
        }
        $proc = Get-LdcProcess ([int]$meta.pid)
        if (!$proc) {
            return [pscustomobject]@{ State='stopped'; Pid=$null; Birth=$null; Port=$null; Token=$null; HostMeta=$null; LiveStatus=$null; Reason='stale-host-file' }
        }
        $birth = Get-LdcBirth $proc
        $exeName = if ($proc.ExecutablePath) { [IO.Path]::GetFileName($proc.ExecutablePath) } else { '' }
        if ($exeName -ine 'node.exe') {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host PID 对应进程不是 node.exe。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $args = @(Get-LdcTokens $proc.CommandLine)
        $expectedHost = [IO.Path]::GetFullPath($script:GeminiHostScript)
        $hasHostArg = $false
        foreach ($tok in $args) {
            try {
                if ([IO.Path]::GetFullPath($tok) -ieq $expectedHost) { $hasHostArg = $true; break }
            } catch {}
        }
        if (!$hasHostArg -or (Get-LdcFlag $args '--instance') -cne $script:GeminiInstanceId) {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host 命令行归属不匹配。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $hostItem = Get-Item -LiteralPath $hostFile -Force
        if ($hostItem.LastWriteTimeUtc.Ticks -lt $birth) {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host 记录过期。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $owners = @(Get-LdcListenerOwners ([int]$meta.controlPort))
        if ($owners.Count -ne 1 -or [int]$owners[0] -ne [int]$meta.pid) {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host 控制端口监听者与 PID 不符。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        Assert-LdcPlainPath $tokenFile
        if (!(Test-Path -LiteralPath $tokenFile -PathType Leaf)) {
            return [pscustomobject]@{ State='unsafe'; Reason='Gemini Host 控制密钥文件缺失。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $token = [IO.File]::ReadAllText($tokenFile).Trim()
        $live = Invoke-LdcGeminiHostHttp -Port ([int]$meta.controlPort) -Token $token -Method 'GET' -Path '/status' -TimeoutMs 3000
        return [pscustomobject]@{
            State='running'; Pid=[int]$meta.pid; Birth=$birth; Port=[int]$meta.controlPort
            Token=$token; HostMeta=$meta; LiveStatus=$live.status; HostInfo=$live.host; Reason=$null
        }
    } catch {
        return [pscustomobject]@{ State='unsafe'; Reason=$_.Exception.Message; Pid=$null; Birth=$null }
    }
}

function Get-LdcGeminiSnapshot {
    $snap=Read-LdcGeminiSnapshot
    $snap.observedUtc=[datetime]::UtcNow.ToString('o')
    $snap.initialized=(Test-Path -LiteralPath (Join-Path $script:Project 'management/gemini.initialized')) -or (Test-Path -LiteralPath (Join-Path $script:GeminiPackageDir 'node_modules/@modelcontextprotocol/sdk/package.json'))
    $snap.dependenciesPresent=Test-Path -LiteralPath (Join-Path $script:GeminiPackageDir 'node_modules/@modelcontextprotocol/sdk/package.json')
    $snap.configured=[bool]$snap.connection.targetIssuer
    if($snap.state -eq 'running'){
        $route=Read-LdcJson (Join-Path $script:GeminiRuntimeDir 'route.json')
        if($route -and $route.pid -eq $snap.pid -and [string]$route.birth -eq [string]$snap.birth){$snap.route=$route
            if($route.source -eq 'backup'){
                . $script:LdcOpenAiHelper
                $label=(Get-RoutePolicy gemini).backups|Where-Object address -eq $route.route|Select-Object -ExpandProperty label -First 1
                $route|Add-Member -NotePropertyName label -NotePropertyValue $label
            }
        }
    }
    $snap.remoteInvocation='unverified'
    return $snap
}
function Read-LdcGeminiSnapshot {
    $obs = Get-LdcGeminiObservation
    if ($obs.State -eq 'running' -and $obs.LiveStatus) {
        $s = $obs.LiveStatus
        return [ordered]@{
            available = $true
            instance = $script:GeminiInstanceId
            transport = 'gemini'
            state = 'running'
            pid = $obs.Pid
            birth = $obs.Birth
            enginePid = $s.enginePid
            port = $s.port
            toolCount = $s.toolCount
            fileAccess = $s.fileAccess
            connection = $s.connection
            host = $obs.HostInfo
            auditHealthy = $s.auditHealthy
            reason = $null
        }
    }
    $offline = $null
    if(Test-Path -LiteralPath (Join-Path $script:GeminiPackageDir 'node_modules/@modelcontextprotocol/sdk/package.json')){
        try { $offline = Invoke-LdcGeminiAdmin 'offline.state' } catch {}
    }
    return [ordered]@{
        available = (Test-Path -LiteralPath $script:GeminiHostScript -PathType Leaf)
        instance = $script:GeminiInstanceId
        transport = 'gemini'
        state = $obs.State
        pid = $obs.Pid
        birth = $obs.Birth
        enginePid = $null
        port = $null
        toolCount = $null
        fileAccess = $(if ($offline) { $offline.fileAccess } else { $null })
        connection = $(if ($offline) { $offline.connection } else { $null })
        host = $null
        auditHealthy = $(if ($offline) { $offline.auditHealthy } else { $true })
        reason = $obs.Reason
    }
}

function Get-LdcGeminiDescriptor {
    $snap = Get-LdcGeminiSnapshot
    $oauthConfigured = $false
    $tunnelCreds = $null
    if ($snap.connection) {
        if ($snap.connection.oauth -and $snap.connection.oauth.clientConfigured -eq $true) { $oauthConfigured = $true }
        $tunnelCreds = $snap.connection.tunnelCredentialsConfigured
    }
    @{
        id = 'gemini'
        name = 'Gemini Web MCP Transport'
        contract = 1
        version = '0.2.0'
        type = 'transport'
        engineProtocol = 'mcp-stdio'
        configuration = @{
            accessMode = @{ type = 'enum'; values = @('restricted', 'full') }
            toolMode = @{ type = 'enum'; values = @('files', 'terminal') }
            tunnelProvider = @{ type = 'enum'; values = @('cloudflare-named', 'ngrok', 'cloudflare-quick', 'external-https') }
        }
        credentials = @{
            type = 'windows-dpapi'
            oauthConfigured = $oauthConfigured
            tunnel = $tunnelCreds
        }
        capabilities = @('start', 'stop', 'restart', 'config', 'oauth', 'tunnel', 'logs')
        health = @{ state = $snap.state; localReady = ($snap.state -eq 'running'); toolCount = $snap.toolCount }
        connection = $(if ($snap.connection -and $snap.connection.publicTunnel) { $snap.connection.publicTunnel.state } else { 'stopped' })
    }
}

function Clear-LdcGeminiStaleHostFiles {
    $instanceDir = Join-Path $script:GeminiRuntimeDir $script:GeminiInstanceId
    foreach ($name in 'host.json', 'host-token.txt') {
        $p = Join-Path $instanceDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Assert-LdcPlainPath $p
            try { [IO.File]::Delete($p) } catch [IO.FileNotFoundException] {}
        }
    }
}

function Start-LdcGeminiCore {
    param($Arguments)
    $obs = Get-LdcGeminiObservation
    if ($obs.State -eq 'unsafe') { throw 'OPERATION_FAILED' }
    if ($obs.State -eq 'running') { return (Get-LdcGeminiSnapshot) }
    if ($obs.State -eq 'stopped' -and $obs.Reason -eq 'stale-host-file') {
        Clear-LdcGeminiStaleHostFiles
    }

    $proxySettings = Get-GeminiProxy
    if($proxySettings.mode -eq 'auto'){
        $proxySettings = Resolve-GeminiRoute
    }
    Assert-GeminiProxySupport $proxySettings
    $cfg = Invoke-LdcGeminiAdmin 'config.get'
    $elevated = ($cfg.target.accessMode -eq 'full') -or ($cfg.target.toolMode -eq 'terminal')
    if ($elevated -and $Arguments.riskAcknowledged -ne $true) {
        throw 'ELEVATED_CONFIRMATION_REQUIRED'
    }

    $timeoutSec = 25
    if ($null -ne $Arguments.startupTimeoutSeconds) {
        $parsed = [int]$Arguments.startupTimeoutSeconds
        if ($parsed -ge 1 -and $parsed -le 60) { $timeoutSec = $parsed }
    }

    Assert-LdcPlainPath $script:GeminiHostScript
    $node = Get-LdcGeminiNodePath
    $instanceDir = Join-Path $script:GeminiRuntimeDir $script:GeminiInstanceId
    $null = [IO.Directory]::CreateDirectory($instanceDir)
    $stderrFile = Join-Path $instanceDir 'host-startup.err'
    $stdoutFile = Join-Path $instanceDir 'host-startup.out'
    Assert-LdcPlainPath $stderrFile
    Assert-LdcPlainPath $stdoutFile
    if (Test-Path -LiteralPath $stderrFile -PathType Leaf) { [IO.File]::Delete($stderrFile) }
    if (Test-Path -LiteralPath $stdoutFile -PathType Leaf) { [IO.File]::Delete($stdoutFile) }

    $argList = @(
        ('"{0}"' -f $script:GeminiHostScript),
        '--runtime', ('"{0}"' -f $script:GeminiRuntimeDir),
        '--instance', $script:GeminiInstanceId,
        '--instance-key', $script:Instance.key
    )
    if ($proxySettings.enabled) { $argList += @('--proxy-port', ([uri]$proxySettings.address).Port.ToString()) }
    if ($Arguments.oauth -eq $true) { $argList += '--oauth' }
    if ($Arguments.tunnel -eq $true) { $argList += '--tunnel' }

    $proc = Start-Process -FilePath $node -ArgumentList $argList -WorkingDirectory $script:GeminiPackageDir -WindowStyle Hidden -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile -PassThru
    try {
        $wmi = Get-LdcProcess $proc.Id
        $procBirth = if ($wmi) { Get-LdcBirth $wmi } else { 0 }
        $deadline = [datetime]::UtcNow.AddSeconds($timeoutSec)
        do {
            if ($proc.HasExited) {
                $exitCode = [int]$proc.ExitCode
                Write-LdcEvent 'gemini-start-failed' 'gemini' ([string]$cfg.target.toolMode) $proc.Id $exitCode
                $errCode = 'OPERATION_FAILED'
                if (Test-Path -LiteralPath $stderrFile -PathType Leaf) {
                    $firstLine = ([IO.File]::ReadAllText($stderrFile) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
                    if ($firstLine -and $firstLine.Trim() -cmatch '^[A-Z0-9_]{3,64}$') {
                        $errCode = $firstLine.Trim()
                    }
                }
                if ((Get-LdcGeminiObservation).Reason -eq 'stale-host-file') { Clear-LdcGeminiStaleHostFiles }
                throw $errCode
            }
            $cur = Get-LdcGeminiObservation
            if ($cur.State -eq 'running' -and $cur.Pid -eq $proc.Id) {
                Write-LdcJson (Join-Path $script:GeminiRuntimeDir 'route.json') @{
                    pid=$cur.Pid;birth=([string]$cur.Birth);route=$(if($proxySettings.enabled){$proxySettings.address}else{'DIRECT'})
                    source=$(if($proxySettings.source){$proxySettings.source}else{$proxySettings.mode})
                    lastSuccess=$proxySettings.verifiedUtc
                }
                Write-LdcEvent 'gemini-started' 'gemini' ([string]$cfg.target.toolMode) $proc.Id 0
                return (Get-LdcGeminiSnapshot)
            }
            Start-Sleep -Milliseconds 250
        } while ([datetime]::UtcNow -lt $deadline)

        # Startup timed out: reclaim the stalled process tree after verifying PID + Birth.
        if (!$proc.HasExited) {
            $liveProc = Get-LdcProcess $proc.Id
            if ($liveProc -and ($procBirth -eq 0 -or (Get-LdcBirth $liveProc) -eq $procBirth)) {
                & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $proc.Id /T /F | Out-Null
                $reclaimed = $proc.WaitForExit(6000)
                if (!$reclaimed) {
                    Write-LdcEvent 'gemini-start-timeout-unreclaimed' 'gemini' ([string]$cfg.target.toolMode) $proc.Id 1
                }
            }
        }
        $after = Get-LdcGeminiObservation
        if ($after.State -eq 'stopped' -and $after.Reason -eq 'stale-host-file') {
            Clear-LdcGeminiStaleHostFiles
        }
        Write-LdcEvent 'gemini-start-timeout' 'gemini' ([string]$cfg.target.toolMode) $proc.Id 1
        throw 'GEMINI_START_TIMEOUT'
    } finally {
        $proc.Dispose()
    }
}

function Stop-LdcGeminiCore {
    $obs = Get-LdcGeminiObservation
    if ($obs.State -eq 'stopped') {
        if ($obs.Reason -eq 'stale-host-file') { Clear-LdcGeminiStaleHostFiles }
        return (Get-LdcGeminiSnapshot)
    }
    if ($obs.State -ne 'running') { throw 'OPERATION_FAILED' }

    try { $owned = Get-Process -Id $obs.Pid -ErrorAction Stop } catch {
        Clear-LdcGeminiStaleHostFiles
        return (Get-LdcGeminiSnapshot)
    }
    try {
        $null = $owned.Handle
        try {
            $null = Invoke-LdcGeminiHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/shutdown' -TimeoutMs 5000
        } catch {}

        if (!$owned.WaitForExit(8000)) {
            $recheck = Get-LdcGeminiObservation
            if (!$owned.HasExited -and $recheck.Pid -eq $obs.Pid -and $recheck.Birth -eq $obs.Birth) {
                & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $owned.Id /T /F | Out-Null
                if (!$owned.WaitForExit(6000)) { throw 'OPERATION_FAILED' }
            }
        }
        # Process handle confirmed exited; clean any remaining host metadata files immediately.
        Clear-LdcGeminiStaleHostFiles
        Write-LdcEvent 'gemini-stopped' 'gemini' 'files' $obs.Pid 0
        return (Get-LdcGeminiSnapshot)
    } finally {
        $owned.Dispose()
    }
}

function Start-LdcGemini {
    param($Arguments)
    Invoke-LdcGeminiLocked { Start-LdcGeminiCore $Arguments }
}

function Stop-LdcGemini {
    Invoke-LdcGeminiLocked { Stop-LdcGeminiCore }
}

function Invoke-LdcGeminiOperation {
    param([string]$Operation, $Arguments, [switch]$Interactive)
    $mutating = $Operation -in @(
        'gemini.start', 'gemini.stop', 'gemini.restart',
        'gemini.proxy.set', 'gemini.config.set', 'gemini.tunnel.provider.set',
        'gemini.tunnel.credential.set', 'gemini.tunnel.credential.clear',
        'gemini.oauth.register', 'gemini.oauth.arm', 'gemini.oauth.revoke'
    )
    if ($mutating -and !$Interactive -and $Arguments.confirmed -ne $true) {
        throw 'CONFIRMATION_REQUIRED'
    }
    switch ($Operation) {
        'gemini.state' { return (Get-LdcGeminiSnapshot) }
        'gemini.proxy.get' { return (Get-GeminiProxy) }
        'gemini.proxy.set' { return (Invoke-LdcGeminiLocked { Set-GeminiProxy $Arguments }) }
        'gemini.config.get' {
            $obs = Get-LdcGeminiObservation
            if ($obs.State -eq 'running' -and $obs.LiveStatus) { return $obs.LiveStatus.fileAccess }
            return (Invoke-LdcGeminiAdmin 'config.get')
        }
        'gemini.config.set' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcGeminiAdmin 'config.set' $Arguments
            })
        }
        'gemini.start' { return (Start-LdcGemini $Arguments) }
        'gemini.stop' { return (Stop-LdcGemini) }
        'gemini.restart' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                $oauth = if ($null -ne $Arguments.oauth) { $Arguments.oauth -eq $true } elseif ($obs.HostInfo) { $obs.HostInfo.oauth -eq $true } else { $false }
                $tunnel = if ($null -ne $Arguments.tunnel) { $Arguments.tunnel -eq $true } elseif ($obs.HostInfo) { $obs.HostInfo.tunnel -eq $true } else { $false }
                Assert-GeminiProxySupport (Get-GeminiProxy)
                $null = Stop-LdcGeminiCore
                Start-LdcGeminiCore @{
                    oauth = $oauth
                    tunnel = $tunnel
                    riskAcknowledged = ($Arguments.riskAcknowledged -eq $true)
                    startupTimeoutSeconds = $Arguments.startupTimeoutSeconds
                }
            })
        }
        'gemini.tunnel.capabilities' { return (Invoke-LdcGeminiAdmin 'tunnel.capabilities') }
        'gemini.tunnel.provider.get' { return (Invoke-LdcGeminiAdmin 'tunnel.provider.get') }
        'gemini.tunnel.provider.set' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                $reqIssuer = if ($Arguments -and $Arguments.config -and $Arguments.config.issuer) { [string]$Arguments.config.issuer } else { '' }
                if ($reqIssuer) {
                    $cTunPath = Join-Path $script:DataDir ('claude\claude-' + $script:Instance.id + '\tunnel-config.json')
                    $cTun = Read-LdcJson $cTunPath
                    if ($cTun -and $cTun.issuer -and ([string]$cTun.issuer).TrimEnd('/') -ieq $reqIssuer.TrimEnd('/')) {
                        throw 'DUPLICATE_PUBLIC_ISSUER'
                    }
                }
                Invoke-LdcGeminiAdmin 'tunnel.provider.set' $Arguments
            })
        }
        'gemini.tunnel.credential.set' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcGeminiAdmin 'tunnel.credential.set' $Arguments
            })
        }
        'gemini.tunnel.credential.clear' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcGeminiAdmin 'tunnel.credential.clear' $Arguments
            })
        }
        'gemini.tunnel.check' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'running') { throw 'TUNNEL_NOT_RUNNING' }
                $res = Invoke-LdcGeminiHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/tunnel/check' -TimeoutMs 15000
                $res.result
            })
        }
        'gemini.oauth.status' {
            $snap = Get-LdcGeminiSnapshot
            return $snap.connection
        }
        'gemini.oauth.register' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcGeminiHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/register' -Body @{ callbackUrl = [string]$Arguments.callbackUrl } -TimeoutMs 8000
                $res.result
            })
        }
        'gemini.oauth.arm' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcGeminiHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/arm' -TimeoutMs 8000
                $res.result
            })
        }
        'gemini.oauth.revoke' {
            return (Invoke-LdcGeminiLocked {
                $obs = Get-LdcGeminiObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcGeminiHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/revoke' -TimeoutMs 8000
                $res.result
            })
        }
        'gemini.logs' { return (Invoke-LdcGeminiAdmin 'logs' $Arguments) }
        default { throw 'UNKNOWN_OPERATION' }
    }
}
