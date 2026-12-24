# Local management API v1. Uses the same lock and state as the console.
function Get-LdcConfiguration {
    $selection = Get-LdcSelection
    $roots = [ordered]@{}
    $accessModes = [ordered]@{}
    foreach ($version in ($script:Versions.Values | Sort-Object Id)) {
        $roots[$version.Id] = Get-LdcConfiguredRoot $version
        try { $accessModes[$version.Id] = Get-LdcAccessMode $version } catch { $accessModes[$version.Id] = 'invalid' }
    }
    $openai = $null
    if ($script:Instance.transport -eq 'openai') { $openai = Get-LdcOpenAiSettings }
    $config = [ordered]@{schema=1; instance=$script:Instance.key; target=$selection.target; rollback=$selection.rollback; roots=$roots; accessModes=$accessModes; proxy=$openai.proxy; tunnelId=$openai.tunnelId}
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $revision = [BitConverter]::ToString($sha.ComputeHash($script:Utf8.GetBytes(($config | ConvertTo-Json -Compress -Depth 8)))).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
    $config.revision = $revision
    $config
}

function Get-LdcSnapshot {
    $actual = Get-LdcObservation -IncludeHealth
    $pending = Read-LdcJson $script:PendingPath
    $state = if ($actual.State -eq 'stopped' -and (Test-LdcPending $pending)) {'starting'} else {$actual.State}
    $expected = $null
    switch ($actual.Mode) { files { $expected = $actual.Version.FilesTools }; terminal { $expected = $actual.Version.TerminalTools } }
    $config = Get-LdcConfiguration
    $chatInitialized=[bool]$config.tunnelId -and (Test-Path -LiteralPath (Join-Path $script:Project 'engine/allowed-root.txt') -PathType Leaf)
    [ordered]@{
        instance=@{id=$script:Instance.id; key=$script:Instance.key; transport=$script:Instance.transport}
        observedUtc=[datetime]::UtcNow.ToString('o')
        actual=@{state=$state; version=$actual.Version.Id; mode=$actual.Mode; pid=$actual.Pid; birth=$actual.Birth}
        installation=@{chatgpt=@{initialized=$chatInitialized;configured=($chatInitialized -and $script:Instance.transport -eq 'openai' -and (Get-LdcOpenAiSettings).credentialConfigured);dependenciesPresent=(Test-Path -LiteralPath (Join-Path $script:Project 'engine/upstream/node_modules/@modelcontextprotocol/sdk/package.json'))}}
        network=(Get-ActiveRelay $actual)
        configuration=$config
        fileAccess=@{
            actual=$actual.FileAccess
            target=@{mode=$config.accessModes[$config.target.version]; allowedRoot=$config.roots[$config.target.version]}
            restartRequired=($actual.State -eq 'running' -and $actual.FileAccess -and $actual.Version.Id -eq $config.target.version -and
                ($actual.FileAccess.mode -ne $config.accessModes[$config.target.version] -or $actual.FileAccess.allowedRoot -ne $config.roots[$config.target.version]))
        }
        readiness=@{pollFailures=$actual.Health.PollFailures;control=$actual.Health.Control;discovery=$actual.Health.McpState;public='unknown';local=$actual.Health.Ready -eq 200; expectedTools=$expected; remoteInvocation='unverified'}
        transports=@(Get-LdcTransportDescriptors $actual.Health)
        gemini=(Get-LdcGeminiSnapshot)
        claude=(Get-LdcClaudeSnapshot)
        task=Get-LdcRecentTask
    }
}

function Get-LdcRecentTask {
    $task = Read-LdcJson $script:TaskPath
    if ($task.state -eq 'running') {
        $owner = Get-LdcProcess $task.owner
        if (!$owner -or (Get-LdcBirth $owner) -ne $task.birth) { $task.state = 'interrupted' }
    }
    $task
}

function Get-LdcEvents {
    Assert-LdcPlainPath $script:ActivityPath
    if (Test-Path -LiteralPath $script:ActivityPath -PathType Leaf) {
        foreach ($line in (Get-Content -LiteralPath $script:ActivityPath -Tail 40 -Encoding UTF8)) {
            if ($line -match '^(\S+) ([a-z-]+) version=([a-z0-9-]*) mode=([a-z]*) pid=(\d+) code=(-?\d+)$') {
                [ordered]@{utc=$Matches[1];kind=$Matches[2];version=$Matches[3];mode=$Matches[4];pid=[int]$Matches[5];code=[int]$Matches[6]}
            }
        }
    }
}

function Invoke-LdcMutation {
    param([string]$Operation,$Arguments,[switch]$Interactive)
    if (!$Interactive -and $Arguments.confirmed -isnot [bool]) { throw 'CONFIRMATION_REQUIRED' }
    if (!$Interactive -and !$Arguments.confirmed) { throw 'CONFIRMATION_REQUIRED' }
    Invoke-LdcLocked {
        $selection = Get-LdcSelection
        if ($Operation -in 'select','root.set','access.set','network.set','tunnel.set','version.install','version.remove','version.activate') {
            if ((!$Interactive -or $Arguments.revision) -and $Arguments.revision -cne (Get-LdcConfiguration).revision) { throw 'REVISION_CONFLICT' }
        }
        if($Operation -eq 'routes.recover'){
            if((Get-LdcRecentTask).state -eq 'running'){throw 'RECOVERY_UNCONFIRMED'}
            $first=Assert-IdleRoute $Arguments
            Start-Sleep -Seconds 2
            if($first -cne (Assert-IdleRoute $Arguments)){throw 'RECOVERY_UNCONFIRMED'}
        }
        $owner = Get-LdcProcess $PID
        $task = [ordered]@{id=[guid]::NewGuid().ToString('N'); operation=$Operation; state='running'; owner=$PID; birth=Get-LdcBirth $owner; startedUtc=[datetime]::UtcNow.ToString('o')}
        $script:LdcRequestTaskId = $task.id
        Write-LdcJson $script:TaskPath $task
        $script:LdcConfirmed = !$Interactive
        $task.state = 'failed'
        try {
            $code = 0
            switch ($Operation) {
                start { $code = Start-LdcTarget $selection.target }
                stop {
                    $current = Get-LdcObservation
                    if (!$Interactive -or $Arguments.confirmed -eq $true -or $current.State -ne 'running' -or (Confirm-LdcAction "停止 PID $($current.Pid) 及其子进程")) {
                        $code = Stop-LdcInstance $current
                    } else { $task.state = 'cancelled' }
                }
                'routes.recover' { $code = Invoke-LdcChange $null 'restart' }
                restart { $code = Invoke-LdcChange $null 'restart' }
                rollback { $code = Invoke-LdcChange $selection.rollback 'rollback' }
                select {
                    if (!$Arguments.version -or !$script:Versions.ContainsKey([string]$Arguments.version) -or $Arguments.mode -notin 'files','terminal') {
                        throw 'INVALID_ARGUMENT'
                    }
                    $code = Invoke-LdcChange ([pscustomobject]@{version=[string]$Arguments.version; mode=[string]$Arguments.mode}) 'select'
                }
                'root.set' {
                    if (!$Arguments.version -or !$script:Versions.ContainsKey([string]$Arguments.version) -or $Arguments.path -isnot [string] -or !$Arguments.path) {
                        throw 'INVALID_ARGUMENT'
                    }
                    if (!(Set-LdcRoot $script:Versions[$Arguments.version] $Arguments.path)) { $task.state = 'cancelled' }
                }
                'access.set' {
                    if ($Arguments.version -isnot [string] -or !$script:Versions.ContainsKey($Arguments.version) -or
                        $Arguments.mode -isnot [string]) { throw 'INVALID_ARGUMENT' }
                    if (!(Set-LdcAccessMode $script:Versions[$Arguments.version] $Arguments.mode)) { $task.state = 'cancelled' }
                }
                'network.set' { Set-LdcOpenAiProxy $Arguments.proxy }
                'tunnel.set' { Set-LdcOpenAiTunnelId ([string]$Arguments.tunnelId) }
                'credential.set' { Set-LdcOpenAiCredential ([string]$Arguments.secret) }
                'credential.clear' { Clear-LdcOpenAiCredential }
                'version.install' { $task.details = Install-LdcVersionPackage $Arguments }
                'version.remove' { $task.details = Remove-LdcVersionPackage ([string]$Arguments.id) }
                'version.activate' { $task.details = Invoke-LdcManagedActivation $Arguments }
                'credential.configure' { & $script:LdcOpenAiHelper -Action Configure }
                'credential.forget' { & $script:LdcOpenAiHelper -Action Forget }
            }
            if ($code -ne 0) { throw 'OPERATION_FAILED' }
            if ($script:LdcCancelled) { $task.state = 'cancelled' }
            if ($task.state -ne 'cancelled') { $task.state = 'completed' }
        } finally {
            $script:LdcConfirmed = $false
            $script:LdcCancelled = $false
            $task.finishedUtc = [datetime]::UtcNow.ToString('o')
            Write-LdcJson $script:TaskPath $task
        }
        $task
    }
}

function Invoke-LdcRequest {
    param($Request,[switch]$Interactive)
    $id = if ($Request.id -is [string] -and $Request.id -cmatch '^[a-zA-Z0-9-]{1,64}$') { $Request.id }
    $operation = [string]$Request.operation
    $script:LdcRequestTaskId = $null
    $maintenanceLock=$null
    $reply = [ordered]@{protocol=1; id=$id; ok=$false}
    try {
        if ($null -eq $id -or $operation -cnotmatch '^[a-z.]+$') { throw 'INVALID_REQUEST' }
        if ($Request.protocol -cne 1) { throw 'UNSUPPORTED_PROTOCOL' }
        if($operation -in 'routes.recover','routes.set','start','restart','rollback','version.activate','gemini.start','gemini.restart','claude.start','claude.restart','select','root.set','access.set','network.set','tunnel.set','version.install','version.remove','credential.set','credential.clear','gemini.proxy.set','gemini.config.set','gemini.tunnel.provider.set','gemini.tunnel.credential.set','gemini.tunnel.credential.clear','gemini.oauth.register','gemini.oauth.arm','gemini.oauth.revoke','claude.proxy.set','claude.config.set','claude.tunnel.provider.set','claude.tunnel.credential.set','claude.tunnel.credential.clear','claude.oauth.register','claude.oauth.arm','claude.oauth.revoke'){
            . (Join-Path $script:Project 'management/LDC-Installation.ps1')
            $maintenanceLock=Enter-LdcMaintenance $script:Project
            if(Test-Path -LiteralPath (Join-Path $script:Project '.ldc-maintenance.json')){throw 'RECOVERY_REQUIRED'}
        }
        if ($operation -in 'start','restart' -and $script:Instance.transport -eq 'openai' -and (!(Get-LdcOpenAiTunnelId) -or !(Test-Path -LiteralPath (Join-Path $script:Project 'engine/allowed-root.txt') -PathType Leaf))){throw 'PROVIDER_SETUP_REQUIRED'}
        if ($operation -in 'gemini.start','gemini.restart','claude.start','claude.restart' -and !(Test-Path -LiteralPath (Join-Path $script:GeminiPackageDir 'node_modules/@modelcontextprotocol/sdk/package.json'))){throw 'PROVIDER_SETUP_REQUIRED'}
        if ($Request.instance -and $Request.instance -cne $script:Instance.key) { throw 'INSTANCE_MISMATCH' }
        if ($script:Instance.transport -eq 'local-dev' -and $operation -in 'routes.check','routes.recover','network.set','network.prompt','tunnel.set','credential.set','credential.clear','credential.configure','credential.forget','diagnose') {
            throw 'UNSUPPORTED_ON_INSTANCE'
        }
        $reply.instance = $script:Instance.key
        $reply.result = switch ($operation) {
            capabilities { $operations=@('capabilities','routes.get','routes.set','routes.check','routes.recover','state','config.get','versions','events','logs','trace.query','task.get','extensions','diagnose','start','stop','restart','rollback','select','root.set','access.set','network.set','tunnel.set','credential.set','credential.clear','version.install','version.remove','version.verify','version.activate',
                'gemini.state','gemini.proxy.get','gemini.proxy.set','gemini.config.get','gemini.config.set','gemini.start','gemini.stop','gemini.restart',
                'gemini.tunnel.capabilities','gemini.tunnel.provider.get','gemini.tunnel.provider.set',
                'gemini.tunnel.credential.set','gemini.tunnel.credential.clear','gemini.tunnel.check',
                'gemini.oauth.status','gemini.oauth.register','gemini.oauth.arm','gemini.oauth.revoke','gemini.logs',
                'claude.state','claude.proxy.get','claude.proxy.set','claude.config.get','claude.config.set','claude.start','claude.stop','claude.restart',
                'claude.tunnel.capabilities','claude.tunnel.provider.get','claude.tunnel.provider.set',
                'claude.tunnel.credential.set','claude.tunnel.credential.clear','claude.tunnel.check',
                'claude.oauth.status','claude.oauth.register','claude.oauth.arm','claude.oauth.revoke','claude.logs')
                if ($script:Instance.transport -eq 'local-dev') { $operations = @($operations | Where-Object { $_ -notin 'routes.check','routes.recover','diagnose','network.set','tunnel.set','credential.set','credential.clear' }) }
                @{protocol=1; features=@('providerInitialization','proxyModes','adaptiveRoutes','maintenanceJournal'); operations=$operations; transports=@(Get-LdcTransportDescriptors $null)}
            }
            { $_ -in 'routes.get','routes.set','routes.check' } { Invoke-RouteControl $operation $Request.arguments }
            state { Get-LdcSnapshot }
            'config.get' { Get-LdcConfiguration }
            versions { ,@($script:Versions.Values | Sort-Object Id | Select-Object Id,Label,Status,FilesTools,TerminalTools) }
            'version.verify' { Test-LdcVersionIntegrity ([string]$Request.arguments.id) }
            events { ,@(Get-LdcEvents) }
            logs { Get-LdcLogs }
            'trace.query' { Get-LdcTraceQuery $Request.arguments }
            'task.get' {
                $task = Get-LdcRecentTask
                if ($Request.arguments.id -and $Request.arguments.id -ne $task.id) { throw 'TASK_NOT_FOUND' }
                $task
            }
            extensions { ,@(Get-LdcExtensions) }
            diagnose { Get-LdcOpenAiDiagnosis }
            { $_ -like 'gemini.*' } { Invoke-LdcGeminiOperation $operation $Request.arguments -Interactive:$Interactive }
            { $_ -like 'claude.*' } { Invoke-LdcClaudeOperation $operation $Request.arguments -Interactive:$Interactive }
            { $_ -in 'routes.recover','start','stop','restart','rollback','select','root.set','access.set','network.set','tunnel.set','credential.set','credential.clear','version.install','version.remove','version.activate' } { Invoke-LdcMutation $operation $Request.arguments -Interactive:$Interactive }
            { $_ -in 'credential.configure','credential.forget','network.prompt' } {
                if (!$Interactive) { throw 'INTERACTIVE_REQUIRED' }
                if ($_ -eq 'network.prompt') { Invoke-LdcLocked { & $script:LdcOpenAiHelper -Action Network } }
                else { Invoke-LdcMutation $operation $Request.arguments -Interactive }
            }
            default { throw 'UNKNOWN_OPERATION' }
        }
        $reply.ok = $true
    } catch {
        $code = $_.Exception.Message
        if ($code -cnotmatch '^(PROVIDER_SETUP_REQUIRED|INSTALL_BUSY|RECOVERY_REQUIRED|INSTANCE_MISMATCH|UNSUPPORTED_ON_INSTANCE|INVALID_REQUEST|INVALID_MANIFEST|INVALID_ARGUMENT|INVALID_ROOT|INVALID_ACCESS_MODE|ACCESS_BUSY|ACCESS_UNAVAILABLE|UNSUPPORTED_PROTOCOL|UNKNOWN_OPERATION|CONFIRMATION_REQUIRED|REVISION_CONFLICT|BUSY|INTERACTIVE_REQUIRED|TASK_NOT_FOUND|INVALID_PACKAGE|PACKAGE_HASH_MISMATCH|VERSION_EXISTS|VERSION_PROTECTED|VERSION_UNVERIFIED|UPGRADE_ROLLED_BACK|RECOVERY_FAILED|OPERATION_FAILED|ELEVATED_CONFIRMATION_REQUIRED|ISSUER_CHANGE_REQUIRES_REAUTHORIZE|OAUTH_GATEWAY_NOT_RUNNING|OAUTH_STATE_CORRUPTED|TUNNEL_NOT_RUNNING|INVALID_CONFIG|INVALID_TOOLS|INVALID_TUNNEL_CONFIGURATION|INVALID_HTTPS_ISSUER|NAMED_TOKEN_MISSING|INVALID_TUNNEL_CREDENTIAL|OAUTH_ISSUER_NOT_CONFIGURED|STOP_BEFORE_CHANGE|INSTANCE_BUSY|PROVIDER_DOES_NOT_USE_CREDENTIALS|GEMINI_PROXY_UNSUPPORTED|GEMINI_START_TIMEOUT|CLAUDE_PROXY_UNSUPPORTED|CLAUDE_START_TIMEOUT|HOST_STOPPING|ACCESS_RESTRICTED|NO_ALLOWED_ROUTE|RELAY_NOT_READY|RECOVERY_UNCONFIRMED)$') { $code = 'OPERATION_FAILED' }
        $msg = if ($script:LdcErrors.ContainsKey($code)) { $script:LdcErrors[$code] } else { $code }
        $reply.error = @{code=$code; message=$msg}
        if ($script:LdcRequestTaskId) { $reply.error.taskId = $script:LdcRequestTaskId }
        if ($Interactive) { Write-Host $_.Exception.Message }
        if ($code -eq 'OPERATION_FAILED' -and $script:Versions) {
            try {
                $reply.error.logPath = $script:Versions[(Get-LdcSelection).target.version].LogFile
            } catch {}
        }
    }
    if($maintenanceLock){$maintenanceLock.ReleaseMutex();$maintenanceLock.Dispose()}
    $reply
}

$script:LdcErrors = @{
    INSTANCE_MISMATCH='The request was addressed to a different instance.'
    UNSUPPORTED_ON_INSTANCE='This instance uses a loopback transport without hosted credentials or proxy settings.'
    INVALID_ROOT='授权目录必须是现有本机普通目录，可使用盘符根。详细错误见 management/runtime/root-validation.log。'
    INVALID_ACCESS_MODE='文件访问权限模式必须是 restricted 或 full。'
    ACCESS_BUSY='请先停止目标实例或等待其启动结束，再修改文件访问权限。'
    ACCESS_UNAVAILABLE='当前版本或开发代理不支持该文件访问权限设置。'
    INVALID_REQUEST='A valid request ID and operation are required.'
    INVALID_MANIFEST='An extension manifest is incompatible or invalid.'
    INVALID_ARGUMENT='The operation arguments are invalid.'
    UNSUPPORTED_PROTOCOL='This protocol version is unsupported.'
    UNKNOWN_OPERATION='The operation is not registered.'
    CONFIRMATION_REQUIRED='Explicit confirmation is required.'
    REVISION_CONFLICT='Configuration changed. Read the latest revision before retrying.'
    BUSY='Another management client owns the operation lock.'
    INTERACTIVE_REQUIRED='Use the interactive console for this operation.'
    TASK_NOT_FOUND='The requested task is no longer the latest task.'
    INVALID_PACKAGE='The version package or manifest failed validation.'
    PACKAGE_HASH_MISMATCH='The trusted SHA-256 and package contents do not match.'
    VERSION_EXISTS='The version is already registered or its managed directory exists.'
    VERSION_PROTECTED='The version is active, targeted, reserved, unknown, or not eligible for safe removal.'
    VERSION_UNVERIFIED='The target version has not passed the pinned integrity verification.'
    UPGRADE_ROLLED_BACK='Upgrade did not pass MCP readiness; the previous version was restored.'
    RECOVERY_FAILED='Upgrade and attempted recovery both failed; inspect actual process ownership and logs.'
    OPERATION_FAILED='The operation failed. Check status and the redacted logs.'
    ELEVATED_CONFIRMATION_REQUIRED='启用 Full 文件权限、完整终端模式或重置 OAuth 授权需要显式风险确认。'
    ISSUER_CHANGE_REQUIRES_REAUTHORIZE='更换公网 Issuer 将使现有 OAuth 授权失效，需勾选重置授权并重新关联对应客户端。'
    OAUTH_GATEWAY_NOT_RUNNING='OAuth 网关未运行，请先以 OAuth 模式启动对应远程 MCP 通道。'
    OAUTH_STATE_CORRUPTED='OAuth 状态文件已损坏（可能因异常断电导致），请点击「撤销授权」重置后重新预授权。'
    TUNNEL_NOT_RUNNING='公网隧道未运行，无法执行公网探测。'
    PROVIDER_SETUP_REQUIRED='请先通过 Setup 添加或修复此通道。'
    INSTALL_BUSY='安装正在维护，请稍后重试。'
    RECOVERY_REQUIRED='上次维护尚未结束，请从同一新版安装包运行恢复。'
    INVALID_CONFIG='目标配置无效，请检查权限模式、工具模式与授权目录。'
    INVALID_TOOLS='工具白名单无效。'
    INVALID_TUNNEL_CONFIGURATION='公网隧道配置无效，请检查提供商、HTTPS 域名与本地端口。'
    INVALID_HTTPS_ISSUER='公网 Issuer 必须是有效的公开 HTTPS 域名。'
    NAMED_TOKEN_MISSING='尚未配置 Cloudflare Named Tunnel Token，请先保存 DPAPI 凭据。'
    INVALID_TUNNEL_CREDENTIAL='隧道凭据格式无效。'
    OAUTH_ISSUER_NOT_CONFIGURED='尚未配置该通道的公网 HTTPS Issuer。'
    STOP_BEFORE_CHANGE='请先停止对应通道后再修改该配置。'
    INSTANCE_BUSY='通道实例锁被占用，请稍后重试。'
    PROVIDER_DOES_NOT_USE_CREDENTIALS='当前所选隧道提供商不需要独立凭据。'
    GEMINI_PROXY_UNSUPPORTED='当前 Node.js 不支持 Gemini 代理，请安装支持 http.setGlobalProxyFromEnv 的版本或关闭代理。'
    GEMINI_START_TIMEOUT='Gemini Host 启动超时，已回收未就绪子进程，请检查日志后重试。'
    CLAUDE_PROXY_UNSUPPORTED='当前 Node.js 不支持 Claude 代理，请安装支持 http.setGlobalProxyFromEnv 的版本或关闭代理。'
    CLAUDE_START_TIMEOUT='Claude Host 启动超时，已回收未就绪子进程，请检查日志后重试。'
    HOST_STOPPING='远程 MCP Host 正在停止中，请等待停止完成后再操作。'
}
