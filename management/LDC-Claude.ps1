# Built-in trusted Claude Web MCP Transport adapter for Local DC management API v1.
# Reuses transports/gemini/ (runner, bridge, oauth-gateway, tunnel-manager, secret-store)
# via a detached host process (host.mjs) and stateless offline admin helper (admin.mjs).

$script:ClaudePackageDir = Join-Path $script:Project 'transports\gemini'
$script:ClaudeHostScript = Join-Path $script:ClaudePackageDir 'host.mjs'
$script:ClaudeAdminScript = Join-Path $script:ClaudePackageDir 'admin.mjs'
$script:ClaudeRuntimeDir = Join-Path $script:DataDir 'claude'
$script:ClaudeInstanceId = 'claude-' + $script:Instance.id

$script:ClaudeProxyPath = Join-Path $script:ClaudeRuntimeDir ($script:ClaudeInstanceId + '.proxy.json')

function Convert-ClaudeProxyAddress($Address) {
    if ($null -eq $Address) { return $null }
    if ($Address -isnot [string] -or $Address -match '[\r\n]') { throw 'INVALID_ARGUMENT' }
    . $script:LdcOpenAiHelper
    $normalized = Convert-LocalProxy $Address
    if (!$normalized) { throw 'INVALID_ARGUMENT' }
    $normalized
}

function Get-ClaudeProxy {
    $saved = Read-LdcJson $script:ClaudeProxyPath
    if ($null -eq $saved -and ![IO.File]::Exists($script:ClaudeProxyPath)) {
        return @{mode='direct';enabled=$false; address=$null; revision='initial'}
    }
    if ($saved.enabled -isnot [bool] -or !$saved.revision -or ($saved.enabled -and !$saved.address)) {
        throw 'INVALID_CONFIG'
    }
    @{mode=$(if($saved.mode -eq 'auto'){'auto'}elseif($saved.enabled){'manual'}else{'direct'});enabled=$saved.enabled; address=(Convert-ClaudeProxyAddress $saved.address); revision=$saved.revision}
}

function Resolve-ClaudeRoute {
    . $script:LdcOpenAiHelper
    Assert-StorePath
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $routesToCheck=@(Get-AutoRoutes 'claude')
    $remainingRoutes=$routesToCheck.Count
    foreach($route in $routesToCheck){
        $budget=[int][Math]::Floor(16-$timer.Elapsed.TotalSeconds)
        if($budget -lt 1){break}
        $timeout=[Math]::Min(7,[int][Math]::Ceiling($budget/$remainingRoutes))
        $remainingRoutes--
        $status=& curl.exe --disable --silent --output NUL --write-out '%{http_code}' --connect-timeout ([Math]::Min(5,$timeout)) --max-time $timeout --noproxy 'localhost,127.0.0.1' --proxy $route 'https://claude.ai/'
        if($status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
        if($LASTEXITCODE -eq 0 -and $status -match '^[23]\d\d$'){
            Save-StoreText (Join-Path $store 'claude.last-route') $route
            return @{enabled=$true;address=$route;source=$script:routeSources[$route];verifiedUtc=[datetime]::UtcNow.ToString('o')}
        }
    }
    if(!(Get-RoutePolicy claude).allowDirect){throw 'NO_ALLOWED_ROUTE'}
    $status=& curl.exe --disable --silent --output NUL --write-out '%{http_code}' --connect-timeout 3 --max-time 5 --noproxy '*' 'https://claude.ai/'
    if($status -in 403,429,451){throw 'ACCESS_RESTRICTED'}
    if($LASTEXITCODE -ne 0 -or $status -notmatch '^[23]\d\d$'){throw 'NO_ALLOWED_ROUTE'}
    return @{enabled=$false;address=$null;source='direct';verifiedUtc=[datetime]::UtcNow.ToString('o')}
}
function Assert-ClaudeProxySupport($Settings) {
    if (!$Settings.enabled) { return }
    $node = Get-LdcClaudeNodePath
    $capability = & $node -p "typeof require('node:http').setGlobalProxyFromEnv"
    if ($LASTEXITCODE -ne 0 -or $capability -ne 'function') { throw 'CLAUDE_PROXY_UNSUPPORTED' }
}

function Set-ClaudeProxy($Settings) {
    $current = Get-ClaudeProxy
    if ($Settings.revision -cne $current.revision) { throw 'REVISION_CONFLICT' }
    if ($Settings.enabled -isnot [bool] -or !$Settings.PSObject.Properties['address']) { throw 'INVALID_ARGUMENT' }
    $address = Convert-ClaudeProxyAddress $Settings.address
    if ($Settings.enabled -and !$address) { throw 'INVALID_ARGUMENT' }
    Assert-ClaudeProxySupport $Settings
    if($Settings.mode -and $Settings.mode -notin 'direct','manual','auto'){throw 'INVALID_ARGUMENT'}
    if($Settings.mode -and (($Settings.mode -eq 'manual') -ne $Settings.enabled)){throw 'INVALID_ARGUMENT'}
    $next = @{mode=$(if($Settings.mode -eq 'auto'){'auto'}elseif($Settings.enabled){'manual'}else{'direct'});enabled=$Settings.enabled; address=$address; revision=[guid]::NewGuid().ToString('N')}
    Write-LdcJson $script:ClaudeProxyPath $next
    $next
}

function Invoke-LdcClaudeLocked {
    param([scriptblock]$LockedAction)
    $lock = New-Object Threading.Mutex($false, "Local\LDC-management-$($script:Instance.key)-claude")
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

function Get-LdcClaudeNodePath {
    $cmd = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd -or !$cmd.Source) { throw 'NODE_NOT_FOUND' }
    $cmd.Source
}

function Invoke-LdcClaudeAdmin {
    param([string]$Operation, $Arguments = $null)
    Assert-LdcPlainPath $script:ClaudeAdminScript
    if (!(Test-Path -LiteralPath $script:ClaudeAdminScript -PathType Leaf)) { throw 'CLAUDE_ADAPTER_MISSING' }
    $node = Get-LdcClaudeNodePath
    $payload = @{
        runtime = $script:ClaudeRuntimeDir
        instance = $script:ClaudeInstanceId
        clientProfile = 'claude'
        operation = $Operation
        arguments = $(if ($null -eq $Arguments) { @{} } else { $Arguments })
    } | ConvertTo-Json -Compress -Depth 10

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $node
    $psi.Arguments = '"' + $script:ClaudeAdminScript + '"'
    $psi.WorkingDirectory = $script:ClaudePackageDir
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

function Invoke-LdcClaudeHostHttp {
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

function Get-LdcClaudeObservation {
    $instanceDir = Join-Path $script:ClaudeRuntimeDir $script:ClaudeInstanceId
    $hostFile = Join-Path $instanceDir 'host.json'
    $tokenFile = Join-Path $instanceDir 'host-token.txt'

    if (!(Test-Path -LiteralPath $hostFile -PathType Leaf)) {
        return [pscustomobject]@{ State='stopped'; Pid=$null; Birth=$null; Port=$null; Token=$null; HostMeta=$null; LiveStatus=$null; Reason=$null }
    }
    try {
        Assert-LdcPlainPath $hostFile
        $meta = Read-LdcJson $hostFile
        if (!$meta -or $meta.schema -ne 1 -or !$meta.pid -or !$meta.controlPort -or $meta.instanceId -cne $script:ClaudeInstanceId) {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host 元数据无效。'; Pid=$null; Birth=$null }
        }
        $proc = Get-LdcProcess ([int]$meta.pid)
        if (!$proc) {
            return [pscustomobject]@{ State='stopped'; Pid=$null; Birth=$null; Port=$null; Token=$null; HostMeta=$null; LiveStatus=$null; Reason='stale-host-file' }
        }
        $birth = Get-LdcBirth $proc
        $exeName = if ($proc.ExecutablePath) { [IO.Path]::GetFileName($proc.ExecutablePath) } else { '' }
        if ($exeName -ine 'node.exe') {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host PID 对应进程不是 node.exe。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $args = @(Get-LdcTokens $proc.CommandLine)
        $expectedHost = [IO.Path]::GetFullPath($script:ClaudeHostScript)
        $hasHostArg = $false
        foreach ($tok in $args) {
            try {
                if ([IO.Path]::GetFullPath($tok) -ieq $expectedHost) { $hasHostArg = $true; break }
            } catch {}
        }
        if (!$hasHostArg -or (Get-LdcFlag $args '--instance') -cne $script:ClaudeInstanceId) {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host 命令行归属不匹配。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $hostItem = Get-Item -LiteralPath $hostFile -Force
        if ($hostItem.LastWriteTimeUtc.Ticks -lt $birth) {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host 记录过期。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $owners = @(Get-LdcListenerOwners ([int]$meta.controlPort))
        if ($owners.Count -ne 1 -or [int]$owners[0] -ne [int]$meta.pid) {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host 控制端口监听者与 PID 不符。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        Assert-LdcPlainPath $tokenFile
        if (!(Test-Path -LiteralPath $tokenFile -PathType Leaf)) {
            return [pscustomobject]@{ State='unsafe'; Reason='Claude Host 控制密钥文件缺失。'; Pid=[int]$meta.pid; Birth=$birth }
        }
        $token = [IO.File]::ReadAllText($tokenFile).Trim()
        $live = Invoke-LdcClaudeHostHttp -Port ([int]$meta.controlPort) -Token $token -Method 'GET' -Path '/status' -TimeoutMs 3000
        return [pscustomobject]@{
            State='running'; Pid=[int]$meta.pid; Birth=$birth; Port=[int]$meta.controlPort
            Token=$token; HostMeta=$meta; LiveStatus=$live.status; HostInfo=$live.host; Reason=$null
        }
    } catch {
        return [pscustomobject]@{ State='unsafe'; Reason=$_.Exception.Message; Pid=$null; Birth=$null }
    }
}

function Get-LdcClaudeSnapshot {
    $snap=Read-LdcClaudeSnapshot
    $snap.observedUtc=[datetime]::UtcNow.ToString('o')
    $snap.initialized=(Test-Path -LiteralPath (Join-Path $script:Project 'management/claude.initialized')) -or (Test-Path -LiteralPath (Join-Path $script:ClaudeRuntimeDir ($script:ClaudeInstanceId + '/target.json')))
    $snap.dependenciesPresent=Test-Path -LiteralPath (Join-Path $script:ClaudePackageDir 'node_modules/@modelcontextprotocol/sdk/package.json')
    $snap.configured=[bool]$snap.connection.targetIssuer
    if($snap.state -eq 'running'){
        $route=Read-LdcJson (Join-Path $script:ClaudeRuntimeDir 'route.json')
        if($route -and $route.pid -eq $snap.pid -and [string]$route.birth -eq [string]$snap.birth){$snap.route=$route
            if($route.source -eq 'backup'){
                . $script:LdcOpenAiHelper
                $label=(Get-RoutePolicy claude).backups|Where-Object address -eq $route.route|Select-Object -ExpandProperty label -First 1
                $route|Add-Member -NotePropertyName label -NotePropertyValue $label
            }
        }
    }
    $snap.remoteInvocation='unverified'
    return $snap
}
function Read-LdcClaudeSnapshot {
    $obs = Get-LdcClaudeObservation
    if ($obs.State -eq 'running' -and $obs.LiveStatus) {
        $s = $obs.LiveStatus
        return [ordered]@{
            available = $true
            instance = $script:ClaudeInstanceId
            transport = 'claude'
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
    if(Test-Path -LiteralPath (Join-Path $script:ClaudePackageDir 'node_modules/@modelcontextprotocol/sdk/package.json')){
        try { $offline = Invoke-LdcClaudeAdmin 'offline.state' } catch {}
    }
    return [ordered]@{
        available = (Test-Path -LiteralPath $script:ClaudeHostScript -PathType Leaf)
        instance = $script:ClaudeInstanceId
        transport = 'claude'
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

function Get-LdcClaudeDescriptor {
    $snap = Get-LdcClaudeSnapshot
    $oauthConfigured = $false
    $tunnelCreds = $null
    if ($snap.connection) {
        if ($snap.connection.oauth -and $snap.connection.oauth.clientConfigured -eq $true) { $oauthConfigured = $true }
        $tunnelCreds = $snap.connection.tunnelCredentialsConfigured
    }
    @{
        id = 'claude'
        name = 'Claude Web MCP Transport'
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

function Clear-LdcClaudeStaleHostFiles {
    $instanceDir = Join-Path $script:ClaudeRuntimeDir $script:ClaudeInstanceId
    foreach ($name in 'host.json', 'host-token.txt') {
        $p = Join-Path $instanceDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Assert-LdcPlainPath $p
            try { [IO.File]::Delete($p) } catch [IO.FileNotFoundException] {}
        }
    }
}

function Start-LdcClaudeCore {
    param($Arguments)
    $obs = Get-LdcClaudeObservation
    if ($obs.State -eq 'unsafe') { throw 'OPERATION_FAILED' }
    if ($obs.State -eq 'running') { return (Get-LdcClaudeSnapshot) }
    if ($obs.State -eq 'stopped' -and $obs.Reason -eq 'stale-host-file') {
        Clear-LdcClaudeStaleHostFiles
    }

    $proxySettings = Get-ClaudeProxy
    if($proxySettings.mode -eq 'auto'){
        $proxySettings = Resolve-ClaudeRoute
    }
    Assert-ClaudeProxySupport $proxySettings
    $cfg = Invoke-LdcClaudeAdmin 'config.get'
    $elevated = ($cfg.target.accessMode -eq 'full') -or ($cfg.target.toolMode -eq 'terminal')
    if ($elevated -and $Arguments.riskAcknowledged -ne $true) {
        throw 'ELEVATED_CONFIRMATION_REQUIRED'
    }

    $timeoutSec = 45
    if ($null -ne $Arguments.startupTimeoutSeconds) {
        $parsed = [int]$Arguments.startupTimeoutSeconds
        if ($parsed -ge 1 -and $parsed -le 60) { $timeoutSec = $parsed }
    }

    Assert-LdcPlainPath $script:ClaudeHostScript
    $node = Get-LdcClaudeNodePath
    $instanceDir = Join-Path $script:ClaudeRuntimeDir $script:ClaudeInstanceId
    $null = [IO.Directory]::CreateDirectory($instanceDir)
    $stderrFile = Join-Path $instanceDir 'host-startup.err'
    $stdoutFile = Join-Path $instanceDir 'host-startup.out'
    Assert-LdcPlainPath $stderrFile
    Assert-LdcPlainPath $stdoutFile
    if (Test-Path -LiteralPath $stderrFile -PathType Leaf) { [IO.File]::Delete($stderrFile) }
    if (Test-Path -LiteralPath $stdoutFile -PathType Leaf) { [IO.File]::Delete($stdoutFile) }

    $cfBin = Join-Path $script:ClaudeRuntimeDir 'bin\cloudflared.exe'
    if (!(Test-Path -LiteralPath $cfBin -PathType Leaf)) { $cfShared = Join-Path $script:DataDir 'gemini\bin\cloudflared.exe'; if (Test-Path -LiteralPath $cfShared -PathType Leaf) { $cfBin = $cfShared } }
    $argList = @(
        ('"{0}"' -f $script:ClaudeHostScript),
        '--runtime', ('"{0}"' -f $script:ClaudeRuntimeDir),
        '--instance', $script:ClaudeInstanceId,
        '--profile', 'claude', '--cloudflared', ('"' + $cfBin + '"'), '--instance-key', $script:Instance.key
    )
    if ($proxySettings.enabled) { $argList += @('--proxy-port', ([uri]$proxySettings.address).Port.ToString()) }
    if ($Arguments.oauth -eq $true) { $argList += '--oauth' }
    if ($Arguments.tunnel -eq $true) { $argList += '--tunnel' }

    $proc = Start-Process -FilePath $node -ArgumentList $argList -WorkingDirectory $script:ClaudePackageDir -WindowStyle Hidden -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile -PassThru
    try {
        $wmi = Get-LdcProcess $proc.Id
        $procBirth = if ($wmi) { Get-LdcBirth $wmi } else { 0 }
        $deadline = [datetime]::UtcNow.AddSeconds($timeoutSec)
        do {
            if ($proc.HasExited) {
                $exitCode = [int]$proc.ExitCode
                Write-LdcEvent 'claude-start-failed' 'claude' ([string]$cfg.target.toolMode) $proc.Id $exitCode
                $errCode = 'OPERATION_FAILED'
                if (Test-Path -LiteralPath $stderrFile -PathType Leaf) {
                    $firstLine = ([IO.File]::ReadAllText($stderrFile) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
                    if ($firstLine -and $firstLine.Trim() -cmatch '^[A-Z0-9_]{3,64}$') {
                        $errCode = $firstLine.Trim()
                    }
                }
                if ((Get-LdcClaudeObservation).Reason -eq 'stale-host-file') { Clear-LdcClaudeStaleHostFiles }
                throw $errCode
            }
            $cur = Get-LdcClaudeObservation
            if ($cur.State -eq 'running' -and $cur.Pid -eq $proc.Id) {
                Write-LdcJson (Join-Path $script:ClaudeRuntimeDir 'route.json') @{
                    pid=$cur.Pid;birth=([string]$cur.Birth);route=$(if($proxySettings.enabled){$proxySettings.address}else{'DIRECT'})
                    source=$(if($proxySettings.source){$proxySettings.source}else{$proxySettings.mode})
                    lastSuccess=$proxySettings.verifiedUtc
                }
                Write-LdcEvent 'claude-started' 'claude' ([string]$cfg.target.toolMode) $proc.Id 0
                return (Get-LdcClaudeSnapshot)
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
                    Write-LdcEvent 'claude-start-timeout-unreclaimed' 'claude' ([string]$cfg.target.toolMode) $proc.Id 1
                }
            }
        }
        $after = Get-LdcClaudeObservation
        if ($after.State -eq 'stopped' -and $after.Reason -eq 'stale-host-file') {
            Clear-LdcClaudeStaleHostFiles
        }
        Write-LdcEvent 'claude-start-timeout' 'claude' ([string]$cfg.target.toolMode) $proc.Id 1
        throw 'CLAUDE_START_TIMEOUT'
    } finally {
        $proc.Dispose()
    }
}

function Stop-LdcClaudeCore {
    $obs = Get-LdcClaudeObservation
    if ($obs.State -eq 'stopped') {
        if ($obs.Reason -eq 'stale-host-file') { Clear-LdcClaudeStaleHostFiles }
        return (Get-LdcClaudeSnapshot)
    }
    if ($obs.State -ne 'running') { throw 'OPERATION_FAILED' }

    try { $owned = Get-Process -Id $obs.Pid -ErrorAction Stop } catch {
        Clear-LdcClaudeStaleHostFiles
        return (Get-LdcClaudeSnapshot)
    }
    try {
        $null = $owned.Handle
        try {
            $null = Invoke-LdcClaudeHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/shutdown' -TimeoutMs 5000
        } catch {}

        if (!$owned.WaitForExit(8000)) {
            $recheck = Get-LdcClaudeObservation
            if (!$owned.HasExited -and $recheck.Pid -eq $obs.Pid -and $recheck.Birth -eq $obs.Birth) {
                & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $owned.Id /T /F | Out-Null
                if (!$owned.WaitForExit(6000)) { throw 'OPERATION_FAILED' }
            }
        }
        # Process handle confirmed exited; clean any remaining host metadata files immediately.
        Clear-LdcClaudeStaleHostFiles
        Write-LdcEvent 'claude-stopped' 'claude' 'files' $obs.Pid 0
        return (Get-LdcClaudeSnapshot)
    } finally {
        $owned.Dispose()
    }
}

function Start-LdcClaude {
    param($Arguments)
    Invoke-LdcClaudeLocked { Start-LdcClaudeCore $Arguments }
}

function Stop-LdcClaude {
    Invoke-LdcClaudeLocked { Stop-LdcClaudeCore }
}

function Invoke-LdcClaudeOperation {
    param([string]$Operation, $Arguments, [switch]$Interactive)
    $mutating = $Operation -in @(
        'claude.start', 'claude.stop', 'claude.restart',
        'claude.proxy.set', 'claude.config.set', 'claude.tunnel.provider.set',
        'claude.tunnel.credential.set', 'claude.tunnel.credential.clear',
        'claude.oauth.register', 'claude.oauth.arm', 'claude.oauth.revoke'
    )
    if ($mutating -and !$Interactive -and $Arguments.confirmed -ne $true) {
        throw 'CONFIRMATION_REQUIRED'
    }
    switch ($Operation) {
        'claude.state' { return (Get-LdcClaudeSnapshot) }
        'claude.proxy.get' { return (Get-ClaudeProxy) }
        'claude.proxy.set' { return (Invoke-LdcClaudeLocked { Set-ClaudeProxy $Arguments }) }
        'claude.config.get' {
            $obs = Get-LdcClaudeObservation
            if ($obs.State -eq 'running' -and $obs.LiveStatus) { return $obs.LiveStatus.fileAccess }
            return (Invoke-LdcClaudeAdmin 'config.get')
        }
        'claude.config.set' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcClaudeAdmin 'config.set' $Arguments
            })
        }
        'claude.start' { return (Start-LdcClaude $Arguments) }
        'claude.stop' { return (Stop-LdcClaude) }
        'claude.restart' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                $oauth = if ($null -ne $Arguments.oauth) { $Arguments.oauth -eq $true } elseif ($obs.HostInfo) { $obs.HostInfo.oauth -eq $true } else { $false }
                $tunnel = if ($null -ne $Arguments.tunnel) { $Arguments.tunnel -eq $true } elseif ($obs.HostInfo) { $obs.HostInfo.tunnel -eq $true } else { $false }
                Assert-ClaudeProxySupport (Get-ClaudeProxy)
                $null = Stop-LdcClaudeCore
                Start-LdcClaudeCore @{
                    oauth = $oauth
                    tunnel = $tunnel
                    riskAcknowledged = ($Arguments.riskAcknowledged -eq $true)
                    startupTimeoutSeconds = $Arguments.startupTimeoutSeconds
                }
            })
        }
        'claude.tunnel.capabilities' { return (Invoke-LdcClaudeAdmin 'tunnel.capabilities') }
        'claude.tunnel.provider.get' { return (Invoke-LdcClaudeAdmin 'tunnel.provider.get') }
        'claude.tunnel.provider.set' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                $reqIssuer = if ($Arguments -and $Arguments.config -and $Arguments.config.issuer) { [string]$Arguments.config.issuer } else { '' }
                if ($reqIssuer) {
                    $gTunPath = Join-Path $script:DataDir ('gemini\gemini-' + $script:Instance.id + '\tunnel-config.json')
                    $gTun = Read-LdcJson $gTunPath
                    if ($gTun -and $gTun.issuer -and ([string]$gTun.issuer).TrimEnd('/') -ieq $reqIssuer.TrimEnd('/')) {
                        throw 'DUPLICATE_PUBLIC_ISSUER'
                    }
                }
                Invoke-LdcClaudeAdmin 'tunnel.provider.set' $Arguments
            })
        }
        'claude.tunnel.credential.set' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcClaudeAdmin 'tunnel.credential.set' $Arguments
            })
        }
        'claude.tunnel.credential.clear' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'stopped') { throw 'ACCESS_BUSY' }
                Invoke-LdcClaudeAdmin 'tunnel.credential.clear' $Arguments
            })
        }
        'claude.tunnel.check' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'running') { throw 'TUNNEL_NOT_RUNNING' }
                $res = Invoke-LdcClaudeHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/tunnel/check' -TimeoutMs 15000
                $res.result
            })
        }
        'claude.oauth.status' {
            $snap = Get-LdcClaudeSnapshot
            return $snap.connection
        }
        'claude.oauth.register' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcClaudeHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/register' -Body @{ callbackUrl = [string]$Arguments.callbackUrl } -TimeoutMs 8000
                $res.result
            })
        }
        'claude.oauth.arm' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcClaudeHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/arm' -Body @{ allowDynamicClient = ($Arguments.allowDynamicClient -eq $true) } -TimeoutMs 8000
                $res.result
            })
        }
        'claude.oauth.revoke' {
            return (Invoke-LdcClaudeLocked {
                $obs = Get-LdcClaudeObservation
                if ($obs.State -ne 'running') { throw 'OAUTH_GATEWAY_NOT_RUNNING' }
                $res = Invoke-LdcClaudeHostHttp -Port $obs.Port -Token $obs.Token -Method 'POST' -Path '/oauth/revoke' -TimeoutMs 8000
                $res.result
            })
        }
        'claude.logs' { return (Invoke-LdcClaudeAdmin 'logs' $Arguments) }
        default { throw 'UNKNOWN_OPERATION' }
    }
}
