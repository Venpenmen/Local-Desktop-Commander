$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) }
$script:ManagerFile = Join-Path $PSScriptRoot 'LDC.ps1'
$script:Project = Split-Path -Parent $PSScriptRoot
$script:Shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:RegistryPath = Join-Path $PSScriptRoot 'versions.json'
$script:DataDir = Join-Path $PSScriptRoot 'runtime'
$script:SelectionPath = Join-Path $script:DataDir 'selection.json'
$script:PendingPath = Join-Path $script:DataDir 'pending.json'
$script:ActivityPath = Join-Path $script:DataDir 'activity.log'
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)

. (Join-Path $PSScriptRoot 'LDC-Instance.ps1')
$script:Instance = Resolve-LdcInstance $script:Project
. (Join-Path $PSScriptRoot 'LDC-LocalDev.ps1')
$script:TaskPath = Join-Path $script:DataDir 'task.json'
. (Join-Path $PSScriptRoot 'LDC-OpenAI.ps1')
. (Join-Path $PSScriptRoot 'LDC-RouteControl.ps1')
. (Join-Path $PSScriptRoot 'LDC-Gemini.ps1')
. (Join-Path $PSScriptRoot 'LDC-Claude.ps1')
. (Join-Path $PSScriptRoot 'LDC-Extensions.ps1')
. (Join-Path $PSScriptRoot 'LDC-VersionPackages.ps1')

# Only application code registers executable hooks. Manifests are metadata.
$script:LdcAdapters = [ordered]@{
    openai = @{
        describe = { param($health) Get-LdcOpenAiDescriptor $health }
        launch = { param($version,$mode) Invoke-LdcOpenAiLaunch $version $mode }
    }
}

if ($script:Instance.transport -eq 'local-dev') {
    $script:LdcAdapters.Clear()
    $script:LdcAdapters['local-dev'] = @{
        describe = { param($health) Get-LdcLocalDevDescriptor $health }
        launch = { param($version,$mode) Invoke-LdcLocalDevLaunch $version $mode }
    }
}

if (Test-Path -LiteralPath $script:GeminiHostScript -PathType Leaf) {
    $script:LdcAdapters['gemini'] = @{
        describe = { param($health) Get-LdcGeminiDescriptor }
        launch = { param($version,$mode) Start-LdcGemini @{} }
    }
    $script:LdcAdapters['claude'] = @{
        describe = { param($health) Get-LdcClaudeDescriptor }
        launch = { param($version,$mode) Start-LdcClaude @{} }
    }
}

function Get-LdcTransportDescriptors($ObservedHealth) {
    foreach ($id in $script:LdcAdapters.Keys) {
        $health = if ($id -eq $script:Instance.transport) { $ObservedHealth }
        $descriptor = & $script:LdcAdapters[$id].describe $health
        if ($descriptor.id -cne $id -or $descriptor.contract -ne 1 -or !$descriptor.engineProtocol -or !$descriptor.capabilities) {
            throw 'INVALID_MANIFEST'
        }
        $descriptor
    }
}

function Join-LdcPath {
    param([string]$Parent, [string]$Relative)
    if (!$Relative -or [IO.Path]::IsPathRooted($Relative) -or $Relative.Contains(':')) {
        throw '版本登记必须使用区内相对路径。'
    }
    $prefix = [IO.Path]::GetFullPath($Parent).TrimEnd('\') + '\'
    $full = [IO.Path]::GetFullPath((Join-Path $Parent $Relative))
    if (!$full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw '版本登记路径超出对应运行区。'
    }
    return $full
}

function Assert-LdcPlainPath {
    param([string]$Path)
    # A damaged or redirected runtime must not become a source of PID or log evidence.
    $cursor = $Path
    while ($cursor) {
        $item = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "拒绝重解析路径：$cursor"
        }
        if ($cursor -eq $script:Project) { return }
        $cursor = Split-Path -Parent $cursor
    }
    throw '运行文件不在项目内。'
}

function Read-LdcJson {
    param([string]$Path)
    Assert-LdcPlainPath $Path
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json)
    }
}

function Write-LdcText {
    param([string]$Path,[string]$Text)
    Assert-LdcPlainPath $Path
    $directory = Split-Path -Parent $Path
    $null = [IO.Directory]::CreateDirectory($directory)
    $temp = Join-Path $directory ('.ldc-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $backup = $temp + '.old'
    try {
        [IO.File]::WriteAllText($temp, $Text, $script:Utf8)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, $backup) }
        else { [IO.File]::Move($temp, $Path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        if ([IO.File]::Exists($backup)) { [IO.File]::Delete($backup) }
    }
}

function Write-LdcJson {
    param([string]$Path,$Value)
    Write-LdcText $Path ($Value | ConvertTo-Json -Depth 5)
}

function Write-LdcEvent {
    param([string]$Event,[string]$Version,[string]$RunMode,[int]$ProcessId=0,[int]$Code=0)
    Assert-LdcPlainPath $script:ActivityPath
    $null = [IO.Directory]::CreateDirectory($script:DataDir)
    try {
        Add-Content -LiteralPath $script:ActivityPath -Encoding UTF8 -ErrorAction Stop -Value (
            '{0:o} {1} version={2} mode={3} pid={4} code={5}' -f [datetime]::UtcNow,$Event,$Version,$RunMode,$ProcessId,$Code)
    } catch { Write-Host '管理操作日志暂时不可写。' }
}

function Initialize-LdcRegistry {
    $script:Registry = Read-LdcJson $script:RegistryPath
    $script:Tunnel = Join-LdcPath $script:Project $script:Registry.tunnelExecutable
    $script:Versions = @{}
    foreach ($row in $script:Registry.versions) {
        if ($row.id -notmatch '^[a-z0-9-]+$' -or $script:Versions.ContainsKey($row.id)) { throw '版本 ID 无效或重复。' }
        $directory = Join-LdcPath $script:Project $row.directory
        $runtime = Join-LdcPath $directory $row.runtime
        $script:Versions[$row.id] = [pscustomobject]@{
            Id=$row.id; Label=$row.label; Status=$row.status; Directory=$directory
            Launcher=Join-LdcPath $directory $row.launcher
            Profile=$(if ($script:Instance.transport -eq 'local-dev') { Join-LdcPath $directory 'proxy.local.json' } else { Join-LdcPath $directory $row.profile })
            Build=Join-LdcPath $directory $row.build
            PidFile=Join-Path $runtime 'tunnel.pid'; HealthFile=Join-Path $runtime 'health.url'
            LogFile=Join-Path $runtime 'tunnel.log'; EndpointFile=Join-Path $runtime 'proxy-url.json'
            RootConfig=$(if ($row.rootConfig) { Join-LdcPath $directory $row.rootConfig })
            AccessConfig=$(if ($row.rootConfig -eq 'allowed-root.txt' -and $row.rootValidator -eq 'stdio.mjs') { Join-LdcPath $directory 'access-mode.txt' })
            EffectiveAccess=Join-Path $runtime 'effective-access.json'
            Validator=$(if ($row.rootValidator) { Join-LdcPath $directory $row.rootValidator })
            FixedRoot=$(if ($row.fixedRoot) { [IO.Path]::GetFullPath((Join-Path $script:Project $row.fixedRoot)) })
            FilesTools=[int]$row.filesTools; TerminalTools=[int]$row.terminalTools
        }
    }
}

function Get-LdcSelection {
    $value = Read-LdcJson $script:SelectionPath
    if ($value.schema -and $value.schema -ne 1) { throw "Unsupported selection schema." }
    if (!$value) { $value = [pscustomobject]@{schema=1;target=$script:Registry.defaults; rollback=$script:Registry.rollback} }
    foreach ($item in $value.target,$value.rollback) {
        if (!$item -or !$item.version -or !$script:Versions.ContainsKey($item.version) -or $item.mode -notin 'files','terminal') {
            throw '管理目标或回滚记录无效。请检查 management/runtime/selection.json 和版本登记。'
        }
    }
    if (!$value.schema) { $value | Add-Member -NotePropertyName schema -NotePropertyValue 1 -Force }
    return $value
}

function Get-LdcTokens {
    param([string]$CommandLine)
    if (!$CommandLine) { return }
    $pos = 0
    foreach ($match in [regex]::Matches($CommandLine, '\G\s*(?:"([^"]*)"|([^"\s]+))(?=\s|$)')) {
        $pos = $match.Index + $match.Length
        if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }
    }
    if ($CommandLine.Substring($pos).Trim()) { throw '无法解析进程命令行。' }
}

function Get-LdcFlag {
    param([string[]]$Tokens,[string]$Name)
    $matches = @(for ($i=0; $i -lt $Tokens.Length; $i++) { if ($Tokens[$i] -eq $Name) { $i } })
    if ($matches.Count -ne 1 -or $matches[0] -ge ($Tokens.Length-1)) { return }
    return $Tokens[($matches[0]+1)]
}

function Get-LdcProcess {
    param([int]$ProcessId)
    Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId"
}

function Get-LdcTunnelProcesses {
    Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'" |
        Where-Object { $_.ExecutablePath -eq $script:Tunnel }
}

function Get-LdcBirth {
    param($Process)
    ([datetime]$Process.CreationDate).ToUniversalTime().Ticks
}

function Get-LdcListenerOwners {
    param([int]$Port)
    Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty OwningProcess -Unique
}

function Read-LdcLoopback([string]$Url) {
    $request = [Net.HttpWebRequest]::Create($Url)
    $request.Proxy = $null
    $request.AllowAutoRedirect = $false
    $request.Timeout = 2000
    $request.ReadWriteTimeout = 2000
    $response = $request.GetResponse()
    try {
        $reader = New-Object IO.StreamReader($response.GetResponseStream())
        try { return @{ StatusCode=[int]$response.StatusCode; Content=$reader.ReadToEnd() } }
        finally { $reader.Dispose() }
    } finally { $response.Dispose() }
}
function Get-LdcHealth {
    param([string]$Url)
    $report = @{Health=0;Ready=0;McpHttp=0;McpState='未观测';Tools=$null;Complete=$false;Control='未知';ControlStatus='未知';PollFailures=$null}
    foreach ($endpoint in 'healthz','readyz','health/control-plane','health/mcp') {
        try {
            $reply = Read-LdcLoopback "$Url/$endpoint"
            switch ($endpoint) {
                'healthz' { $report.Health = [int]$reply.StatusCode }
                'readyz'  { $report.Ready = [int]$reply.StatusCode }
                'health/control-plane' {
                    $control = $reply.Content | ConvertFrom-Json
                    if ($control.state -match '^[a-z_]+$') { $report.Control = $control.state }
                    if ($control.status -match '^[a-z_]+$') { $report.ControlStatus = $control.status }
                    $report.PollFailures = $control.details.consecutive_failures
                }
                'health/mcp' {
                    $mcp = $reply.Content | ConvertFrom-Json
                    $report.McpHttp = [int]$reply.StatusCode
                    if ($mcp.state -match '^[a-z_]+$') { $report.McpState = $mcp.state }
                    $report.Tools = $mcp.details.tools_list.retained_count
                    $report.Complete = $mcp.details.tools_list.complete -eq $true
                }
            }
        } catch { }
    }
    return $report
}

function Get-LdcMode {
    param($Process,$Version,$Health)
    $parent = Get-LdcProcess $Process.ParentProcessId
    if ($parent -and (Get-LdcBirth $parent) -le (Get-LdcBirth $Process) -and $parent.ExecutablePath -eq $script:Shell) {
        try {
            $args = @(Get-LdcTokens $parent.CommandLine)
            $entry = Get-LdcFlag $args '-File'
            if ($entry -eq $Version.Launcher -and 'Start' -in $args) {
                if ('-Terminal' -in $args) { return 'terminal' }
                return 'files'
            }
            if ($entry -eq $script:ManagerFile -and (Get-LdcFlag $args '-Action') -eq 'Launch' -and
                (Get-LdcFlag $args '-VersionId') -eq $Version.Id) {
                $mode = Get-LdcFlag $args '-Mode'
                if ($mode -in 'files','terminal') { return $mode }
            }
        } catch { }
    }
    if ($Health -and $Health.Complete -and $Version.FilesTools -ne $Version.TerminalTools) {
        if ($Health.Tools -eq $Version.FilesTools) { return 'files' }
        if ($Health.Tools -eq $Version.TerminalTools) { return 'terminal' }
    }
    return 'unknown'
}

function Get-LdcObservation {
    param([switch]$IncludeHealth)
    $items = @(Get-LdcTunnelProcesses)
    if (!$items.Count) { return [pscustomobject]@{State='stopped'} }
    if ($items.Count -ne 1) { return [pscustomobject]@{State='unsafe'; Reason='检测到多个项目隧道，无法唯一识别。'} }
    $process = $items[0]
    $state = [pscustomobject]@{State='unsafe'; Reason=''; Pid=[int]$process.ProcessId; Birth=Get-LdcBirth $process
        Version=$null; Mode='unknown'; Health=$null; Url=$null; FileAccess=$null}
    try {
        $args = @(Get-LdcTokens $process.CommandLine)
        if ($args[0] -ne $script:Tunnel) { throw '进程启动标识不匹配。' }
        $local = $script:Instance.transport -eq 'local-dev'
        if ($local) {
            if ($args.Count -lt 3 -or $args[1] -ne 'dev' -or $args[2] -ne 'proxy' -or
                (Get-LdcFlag $args '--listen') -ne '127.0.0.1:0' -or
                (Get-LdcFlag $args '--health-listen-addr') -ne '127.0.0.1:0') { throw '本地代理启动标识不匹配。' }
            $endpoint = Get-LdcFlag $args '--url-file'
            $versions = @($script:Versions.Values | Where-Object EndpointFile -eq $endpoint)
        } else {
            if ($args.Count -lt 2 -or $args[1] -ne 'run') { throw '进程启动标识不匹配。' }
            $profile = Get-LdcFlag $args '--profile-file'
            $versions = @($script:Versions.Values | Where-Object Profile -eq $profile)
        }
        if ($versions.Count -ne 1) { throw '该隧道未登记，使用其原启动窗口管理。' }
        $version = $versions[0]
        if ($local) {
            $expectedEngine = if ($version.Id -eq 'p6') { 'node engine/stdio.mjs --tunnel' }
                else { 'node versions/' + $version.Id + '/stdio.mjs --tunnel' }
            if ((Get-LdcFlag $args '--mcp-command') -cne $expectedEngine) {
                throw '本地引擎版本入口与已注册版本不符。'
            }
        }
        $state.Version = $version
        $healthFlag = if ($local) { '--health-url-file' } else { '--health.url-file' }
        if ((Get-LdcFlag $args $healthFlag) -ne $version.HealthFile) {
            throw '健康检查路径与登记运行目录不符。'
        }
        if (!$local -and ((Get-LdcFlag $args '--pid.file') -ne $version.PidFile -or
            (Get-LdcFlag $args '--log.file') -ne $version.LogFile)) {
            throw '进程参数与登记运行目录不符。'
        }
        # A missing engine or profile is recoverable. Validate the argument paths and runtime,
        # without requiring the version's payload to be present to stop its process.
        foreach ($path in $script:Tunnel,$version.Profile,$version.PidFile,$version.HealthFile,$version.LogFile) {
            Assert-LdcPlainPath $path
        }
        if (!(Test-Path -LiteralPath $version.PidFile -PathType Leaf)) { throw 'PID 文件尚未生成，当前不能安全停止。' }
        $pidItem = Get-Item -LiteralPath $version.PidFile -Force
        if ($pidItem.LastWriteTimeUtc.Ticks -lt $state.Birth -or
            [IO.File]::ReadAllText($version.PidFile).Trim() -ne [string]$state.Pid) {
            throw 'PID 文件过期或与进程不符。'
        }
        if (Test-Path -LiteralPath $version.HealthFile -PathType Leaf) {
            $healthItem = Get-Item -LiteralPath $version.HealthFile -Force
            $url = [IO.File]::ReadAllText($version.HealthFile).Trim()
            if ($healthItem.LastWriteTimeUtc.Ticks -lt $state.Birth -or
                $url -notmatch '^http://127\.0\.0\.1:([1-9][0-9]{0,4})/?$' -or [int]$Matches[1] -gt 65535) {
                throw '健康地址过期或格式不符。'
            }
            # Never send a health request to a different process using a recycled port.
            $owners = @(Get-LdcListenerOwners ([uri]$url).Port)
            if ($owners.Count -and ($owners.Count -ne 1 -or [int]$owners[0] -ne $state.Pid)) {
                throw '健康地址的监听者与隧道 PID 不符。'
            }
            if ($owners.Count -eq 1) {
                $state.Url = $url.TrimEnd('/')
                if ($IncludeHealth) { $state.Health = Get-LdcHealth $state.Url }
            }
        }
        $state.Mode = Get-LdcMode $process $version $state.Health
        $state.State = 'running'
        $state.FileAccess = Get-LdcEffectiveAccess $state
    } catch {
        $state.Reason = $_.Exception.Message
    }
    return $state
}

function Format-LdcMode {
    param([string]$Name)
    switch ($Name) {
        files { '文件模式' }
        terminal { '完整终端模式' }
        default { '未知' }
    }
}

function Show-LdcStatus {
    param($Observation,[switch]$Detail)
    Write-Host "实例：$($script:Instance.id) · $($script:Instance.transport)"
    try { $selection = Get-LdcSelection } catch { Write-Host ('选择记录：' + $_.Exception.Message) }
    if ($selection) {
        $v = $script:Versions[$selection.target.version]
        $r = $script:Versions[$selection.rollback.version]
        Write-Host ("目标：{0} · {1} · {2}" -f $v.Label,(Format-LdcMode $selection.target.mode),$v.Status)
        Write-Host ("回滚：{0} · {1}" -f $r.Label,(Format-LdcMode $selection.rollback.mode))
    }
    if ($Observation.State -eq 'stopped') {
        $pending = Read-LdcJson $script:PendingPath
        if (Test-LdcPending $pending) { Write-Host '实际：正在启动或等待凭据。' }
        else { Write-Host '实际：未运行。' }
        return
    }
    $version = $Observation.Version
    $label = if ($version) { $version.Label } else { '未知或未登记版本' }
    if ($Observation.State -eq 'unsafe') {
        Write-Host ("实际：{0} · PID {1} · 身份证据不足：{2}" -f $label,$Observation.Pid,$Observation.Reason)
        return
    }
    $modeLabel = Format-LdcMode $Observation.Mode
    Write-Host "实际：$label · $modeLabel · PID $($Observation.Pid) · 进程运行中"
    $expected = switch ($Observation.Mode) { files { $version.FilesTools }; terminal { $version.TerminalTools }; default { '?' } }
    if ($Observation.Health) {
        $h = $Observation.Health
        $found = if ($h.Complete) { $h.Tools } else { '待发现' }
        Write-Host ("healthz={0}  readyz={1}  最近 MCP 发现快照 HTTP={2} / {3}  工具={4}/{5}" -f $h.Health,$h.Ready,$h.McpHttp,$h.McpState,$found,$expected)
        if ($h.Complete -and $expected -ne '?' -and $h.Tools -ne $expected) { Write-Warning ('MCP 工具数量不符，实际={0}，预期={1}。请核对启动模式。' -f $h.Tools,$expected) }
        Write-Host "控制平面：$($h.ControlStatus) / $($h.Control)；连续轮询失败：$($h.PollFailures)"
        if ($h.Complete -and $expected -ne '?' -and $h.Tools -ne $expected) { Write-Host '工具数量与启动模式不符，远程验收仍待确认。' }
        if (!$h.Complete) { Write-Host '当前快照未完整发现。它不代表最近普通 Chat 调用结果；必要时从普通 Chat 实测。' }
    } else { Write-Host "healthz、readyz 和 MCP 尚未观测；预期工具 $expected。" }
    if ($Detail) {
        Write-Host "进程启动 UTC：$([datetime]::new($Observation.Birth, [DateTimeKind]::Utc).ToString('o'))"
        Write-Host "运行日志：$($version.LogFile)"
        Write-Host "文件权限：实际 $($Observation.FileAccess.mode)，配置 $(Get-LdcAccessMode $version)；受限根 $(Get-LdcConfiguredRoot $version)"
    }
}

function Get-LdcConfiguredRoot {
    param($Version)
    if (!$Version.RootConfig) { return $Version.FixedRoot }
    Assert-LdcPlainPath $Version.RootConfig
    if (Test-Path -LiteralPath $Version.RootConfig -PathType Leaf) { return [IO.File]::ReadAllText($Version.RootConfig).Trim() }
    return $Version.FixedRoot
}

function Get-LdcAccessMode($Version) {
    if (!$Version.AccessConfig) { return 'restricted' }
    Assert-LdcPlainPath $Version.AccessConfig
    if (!(Test-Path -LiteralPath $Version.AccessConfig)) { return 'restricted' }
    $mode = [IO.File]::ReadAllText($Version.AccessConfig).Trim()
    if ($mode -cnotin 'restricted','full') { throw 'INVALID_ACCESS_MODE' }
    $mode
}

function Get-LdcEffectiveAccess($Observation) {
    try {
        $path = $Observation.Version.EffectiveAccess
        $entry = Read-LdcJson $path
        if (!$entry -or $entry.accessMode -cnotin 'restricted','full' -or $entry.pid -le 0 -or !$entry.allowedRoot) { return }
        $engine = Get-LdcProcess $entry.pid
        if (!$engine -or !$engine.ExecutablePath -or [IO.Path]::GetFileName($engine.ExecutablePath) -ne 'node.exe') { return }
        $birth = Get-LdcBirth $engine
        if ($birth -lt $Observation.Birth -or (Get-Item -LiteralPath $path).LastWriteTimeUtc.Ticks -lt $birth) { return }
        $args = @(Get-LdcTokens $engine.CommandLine)
        if ($args.Count -lt 3 -or $args[1] -notmatch '(^|[\\/])stdio\.mjs$' -or '--tunnel' -notin $args) { return }
        $cursor = $engine
        for ($i=0; $i -lt 5; $i++) {
            $parent = Get-LdcProcess $cursor.ParentProcessId
            if (!$parent -or (Get-LdcBirth $parent) -gt (Get-LdcBirth $cursor)) { return }
            if ($parent.ProcessId -eq $Observation.Pid -and (Get-LdcBirth $parent) -eq $Observation.Birth) {
                return @{mode=$entry.accessMode; allowedRoot=$entry.allowedRoot}
            }
            $cursor = $parent
        }
    } catch { }
}

function Assert-LdcAccessConfigWritable($Version) {
    $active = Get-LdcObservation
    $pending = Read-LdcJson $script:PendingPath
    if (($active.State -ne 'stopped' -and (!$active.Version -or $active.Version.Id -eq $Version.Id)) -or
        ($pending.version -eq $Version.Id -and (Test-LdcPending $pending))) {
        throw 'ACCESS_BUSY'
    }
}

function Set-LdcAccessMode($Version,[string]$Mode) {
    if ($Mode -cnotin 'restricted','full') { throw 'INVALID_ACCESS_MODE' }
    if (!$Version.AccessConfig -or ($Mode -eq 'full' -and $script:Instance.transport -eq 'local-dev')) { throw 'ACCESS_UNAVAILABLE' }
    Assert-LdcAccessConfigWritable $Version
    Assert-LdcPlainPath $Version.Validator
    Assert-LdcInstanceRoot (Invoke-LdcRootProbe $Version.Validator)
    $message = '启用受限文件访问，启动后恢复原授权目录'
    if ($Mode -eq 'full') { $message = '启用完全文件访问。文件工具可访问当前 Windows 用户有权访问的所有本地路径' }
    if (!(Confirm-LdcAction $message)) { return $false }
    Write-LdcText $Version.AccessConfig ($Mode + [Environment]::NewLine)
    Write-LdcEvent 'access-updated' $Version.Id 'files'
    Write-Host '已保存，下次启动生效。'
    return $true
}

function Invoke-LdcRootProbe {
    param([string]$Validator)
    $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $ErrorActionPreference = 'Continue'
    $oldEncoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = $script:Utf8
        $output = @(& $node $Validator --check-root 2>&1)
    } finally { [Console]::OutputEncoding = $oldEncoding }
    if ($LASTEXITCODE -ne 0 -or $output.Count -ne 1 -or $output[0] -isnot [string]) {
        try {
            $diagnostic = Join-Path $script:DataDir 'root-validation.log'
            Write-LdcText $diagnostic (($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
        } catch {}
        throw 'INVALID_ROOT'
    }
    $root = $output[0]
    return [string]$root
}

function Confirm-LdcAction {
    param([string]$Question)
    if ($script:LdcConfirmed) { return $true }
    $answer = (Read-Host "$Question [输入 Y 确认，其余取消]") -eq 'Y'
    $script:LdcCancelled = !$answer
    return $answer
}

function Set-LdcRoot {
    param($Version,[string]$Proposed)
    if (!$Version.RootConfig -or !$Version.Validator) { throw '此版本使用固定授权目录。' }
    Assert-LdcAccessConfigWritable $Version
    Assert-LdcPlainPath $Version.Validator
    $stage = Join-Path $script:DataDir ('root-check-' + [guid]::NewGuid().ToString('N'))
    Assert-LdcPlainPath $stage
    $null = [IO.Directory]::CreateDirectory($stage)
    $validator = Join-Path $stage 'stdio.mjs'
    $config = Join-Path $stage 'allowed-root.txt'
    try {
        # The registered validator's --check-root branch needs only its sibling config.
        [IO.File]::Copy($Version.Validator,$validator)
        [IO.File]::WriteAllText($config,$Proposed,$script:Utf8)
        $normalized = Invoke-LdcRootProbe $validator
        Assert-LdcInstanceRoot $normalized
        Write-Host "当前配置：$(Get-LdcConfiguredRoot $Version)"
        if (!(Confirm-LdcAction "将 $($Version.Label) 的文件授权目录改为 $normalized（重新启动后生效）")) { return $false }
        Write-LdcText $Version.RootConfig ($normalized + [Environment]::NewLine)
        Write-LdcEvent 'root-updated' $Version.Id 'files'
        Write-Host '已保存。重新启动该版本后生效。终端仍使用当前 Windows 用户权限。'
        return $true
    } finally {
        [IO.File]::Delete($validator)
        [IO.File]::Delete($config)
        [IO.Directory]::Delete($stage)
    }
}

function Assert-LdcInstanceRoot([string]$Path) {
    if ($script:Instance.transport -ne 'local-dev') { return }
    $workspace = Join-Path $script:Project 'engine/workspace'
    Assert-LdcPlainPath $workspace
    if ($Path -ne $workspace -and !$Path.StartsWith($workspace + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw '测试实例仅可授权本工作区的 engine/workspace 或其子目录。'
    }
}

function Assert-LdcLaunchable {
    param($Version)
    foreach ($path in $script:Tunnel,$Version.Launcher,$Version.Profile,$Version.Build) {
        Assert-LdcPlainPath $path
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "缺少启动文件：$path" }
    }
    if ($script:Instance.transport -eq 'local-dev') { $null = Get-LdcLocalDevDuration $Version }
    $null = Get-Command node -CommandType Application
    if ($Version.Validator) {
        Assert-LdcPlainPath $Version.Validator
        Assert-LdcPlainPath $Version.RootConfig
        Assert-LdcInstanceRoot (Invoke-LdcRootProbe $Version.Validator)
        if ((Get-LdcAccessMode $Version) -eq 'full' -and $script:Instance.transport -eq 'local-dev') { throw 'ACCESS_UNAVAILABLE' }
    } elseif ($Version.FixedRoot -and !(Test-Path -LiteralPath $Version.FixedRoot -PathType Container)) {
        throw '固定授权目录不存在。'
    }
}

function Get-LdcOutcomePath {
    param([string]$LaunchToken)
    if ($LaunchToken -notmatch '^[a-f0-9]{32}$') { throw '启动记录无效。' }
    Join-Path $script:DataDir ("launch-$LaunchToken.json")
}

function Test-LdcPending {
    param($Pending)
    if (!$Pending -or $Pending.token -notmatch '^[a-f0-9]{32}$' -or !$Pending.pid) { return $false }
    if (Read-LdcJson (Get-LdcOutcomePath $Pending.token)) { return $false }
    $worker = Get-LdcProcess ([int]$Pending.pid)
    if (!$worker -or $worker.ExecutablePath -ne $script:Shell -or (Get-LdcBirth $worker) -ne [long]$Pending.birth) { return $false }
    try {
        $args = @(Get-LdcTokens $worker.CommandLine)
        return ((Get-LdcFlag $args '-File') -eq $script:ManagerFile -and
            (Get-LdcFlag $args '-Action') -eq 'Launch' -and (Get-LdcFlag $args '-Token') -eq $Pending.token)
    } catch { return $false }
}

function Start-LdcWorker {
    param($Version,[string]$RunMode,[string]$LaunchToken)
    $args = @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',('"{0}"' -f $script:ManagerFile),
        '-Action','Launch','-VersionId',$Version.Id,'-Mode',$RunMode,'-Token',$LaunchToken)
    $window = if ($script:Instance.transport -eq 'local-dev') { 'Hidden' } else { 'Normal' }
    Start-Process -FilePath $script:Shell -ArgumentList $args -WorkingDirectory $Version.Directory -WindowStyle $window -PassThru
}

function Invoke-LdcWorker {
    param([string]$SelectedVersion,[string]$RunMode,[string]$LaunchToken)
    $version = $script:Versions[$SelectedVersion]
    if (!$version -or $RunMode -notin 'files','terminal') { throw '启动目标无效。' }
    $outcome = Get-LdcOutcomePath $LaunchToken
    $code = 1
    try {
        Assert-LdcLaunchable $version
        Assert-LdcPlainPath $script:Instance.temporary
        $null = [IO.Directory]::CreateDirectory($script:Instance.temporary)
        $env:LOCAL_DC_TRANSPORT = $script:Instance.transport
        $env:TEMP = $script:Instance.temporary
        $env:TMP = $script:Instance.temporary
        Write-Host ("正在启动 {0} · {1}" -f $version.Label,(Format-LdcMode $RunMode))

        if ($RunMode -eq 'terminal') {
            Write-Host '终端命令具有当前 Windows 用户权限；文件授权目录仅约束文件工具。'

        }
        if ($script:Instance.transport -eq 'local-dev') { & $script:LdcAdapters['local-dev'].launch $version $RunMode }
        else { & $script:LdcAdapters.openai.launch $version $RunMode }
        $code = $LASTEXITCODE
    } catch {
        Write-Host ('启动入口失败：' + $_.Exception.Message)
    } finally {
        $workerBirth = 0L
        try {
            $selfProc = Get-LdcProcess $PID
            if ($selfProc) { $workerBirth = [long](Get-LdcBirth $selfProc) }
        } catch { }
        Write-LdcJson $outcome @{
            token = $LaunchToken
            version = $version.Id
            mode = $RunMode
            exitCode = [int]$code
            workerPid = [int]$PID
            workerBirth = $workerBirth
            utc = [datetime]::UtcNow.ToString('o')
        }
        Write-LdcEvent 'worker-exit' $version.Id $RunMode 0 $code
    }
    if ($code -ne 0) {
        Write-Host "退出码 $code。诊断见 $($version.LogFile)。认证失败时核对现有密钥、所属组织及权限。可在菜单 9 回滚。"
        $skipPause = [Console]::IsInputRedirected
        $tokenStopFlag = Join-Path $script:DataDir ("stop-requested-$LaunchToken.json")
        if (Test-Path -LiteralPath $tokenStopFlag -PathType Leaf) {
            try {
                $stopFlag = Read-LdcJson $tokenStopFlag
                if ($stopFlag -and $stopFlag.token -ceq $LaunchToken -and $stopFlag.utc) {
                    $flagUtc = [datetime]::Parse([string]$stopFlag.utc).ToUniversalTime()
                    if (([datetime]::UtcNow - $flagUtc).TotalSeconds -le 60) { $skipPause = $true }
                }
            } catch { }
            try { Remove-Item -LiteralPath $tokenStopFlag -Force -ErrorAction SilentlyContinue } catch { }
        }
        # Best-effort sweep of expired token-scoped stop markers older than 60s.
        try {
            $expireBefore = [datetime]::UtcNow.AddSeconds(-60)
            foreach ($oldFlag in (Get-ChildItem -LiteralPath $script:DataDir -Filter 'stop-requested-*.json' -File -ErrorAction SilentlyContinue)) {
                if ($oldFlag.LastWriteTimeUtc -lt $expireBefore) {
                    Remove-Item -LiteralPath $oldFlag.FullName -Force -ErrorAction SilentlyContinue
                }
            }
        } catch { }
        if ($script:Instance.transport -eq 'openai' -and !$skipPause) { $null = Read-Host '按 Enter 关闭启动窗口' }
    }
    return $code
}

function Clear-LdcStaleLaunchWrappers {
    try {
        $allProcs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
        if ($allProcs.Count -eq 0) { return }
        $activePendingPid = 0
        $activePendingToken = ''
        $pending = Read-LdcJson $script:PendingPath
        if (Test-LdcPending $pending) {
            $activePendingPid = [int]$pending.pid
            $activePendingToken = [string]$pending.token
        }
        $wrappers = @($allProcs | Where-Object {
            $_.Name -ieq 'powershell.exe' -and $_.ProcessId -ne $PID -and
            $_.ExecutablePath -eq $script:Shell -and $_.CommandLine
        })
        foreach ($w in $wrappers) {
            $tokens = @()
            try { $tokens = @(Get-LdcTokens $w.CommandLine) } catch { continue }
            $fileArg = Get-LdcFlag $tokens '-File'
            $actionArg = Get-LdcFlag $tokens '-Action'
            $tok = Get-LdcFlag $tokens '-Token'
            if ($fileArg -ne $script:ManagerFile -or $actionArg -ne 'Launch' -or $tok -notmatch '^[a-f0-9]{32}$') { continue }
            if (($activePendingPid -gt 0 -and [int]$w.ProcessId -eq $activePendingPid) -or
                ($activePendingToken -and $tok -ceq $activePendingToken)) { continue }

            $outcomePath = Join-Path $script:DataDir ("launch-$tok.json")
            if (!(Test-Path -LiteralPath $outcomePath -PathType Leaf)) { continue }
            $outcome = $null
            try { $outcome = Read-LdcJson $outcomePath } catch { continue }
            if (!$outcome) { continue }
            if ($outcome.PSObject.Properties['token'] -and $outcome.token -and $outcome.token -cne $tok) { continue }

            $birth = 0L
            try { $birth = [long](Get-LdcBirth $w) } catch { continue }
            if ($outcome.PSObject.Properties['workerPid'] -and $outcome.workerPid -and [int]$outcome.workerPid -gt 0 -and
                [int]$outcome.workerPid -ne [int]$w.ProcessId) { continue }
            if ($outcome.PSObject.Properties['workerBirth'] -and $outcome.workerBirth -and [long]$outcome.workerBirth -gt 0 -and
                [long]$outcome.workerBirth -ne $birth) { continue }

            $children = @($allProcs | Where-Object { $_.ParentProcessId -eq $w.ProcessId })
            if (@($children | Where-Object { $_.Name -ine 'conhost.exe' }).Count -gt 0) { continue }

            # Final identity and child-process re-check immediately before terminating.
            $recheck = Get-LdcProcess ([int]$w.ProcessId)
            if (!$recheck -or $recheck.ExecutablePath -ne $script:Shell) { continue }
            $reBirth = 0L
            try { $reBirth = [long](Get-LdcBirth $recheck) } catch { continue }
            if ($reBirth -ne $birth) { continue }
            $reTokens = @()
            try { $reTokens = @(Get-LdcTokens $recheck.CommandLine) } catch { continue }
            if ((Get-LdcFlag $reTokens '-File') -ne $script:ManagerFile -or
                (Get-LdcFlag $reTokens '-Action') -ne 'Launch' -or
                (Get-LdcFlag $reTokens '-Token') -cne $tok) { continue }
            $reChildren = @(Get-CimInstance Win32_Process -Filter ("ParentProcessId=" + [int]$w.ProcessId) -ErrorAction SilentlyContinue)
            if (@($reChildren | Where-Object { $_.Name -ine 'conhost.exe' }).Count -gt 0) { continue }

            try {
                Stop-Process -Id ([int]$w.ProcessId) -Force -ErrorAction SilentlyContinue
            } catch { }
        }
    } catch { }
}

function Wait-LdcLauncherSlot {
    $name = if ($script:Instance.transport -eq 'local-dev') { Get-LdcDevLaunchMutexName } else { $script:Registry.launchMutex }
    if (!$name) { return }
    $mutex = New-Object Threading.Mutex($false, [string]$name)
    $ready = $false
    try {
        try { $ready = $mutex.WaitOne(6000) } catch [Threading.AbandonedMutexException] { $ready = $true }
        if (!$ready) { throw '上一个启动窗口还未释放隧道，请稍后重试。' }
    } finally {
        if ($ready) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Start-LdcTarget {
    param($Target)
    $observed = Get-LdcObservation -IncludeHealth
    if ($observed.State -ne 'stopped') {
        Show-LdcStatus $observed
        if ($observed.State -eq 'running' -and $observed.Version.Id -eq $Target.version -and $observed.Mode -eq $Target.mode) {
            Write-Host '目标实例已运行。'
            return 0
        }
        Write-Host '已有其他或无法确认的实例。请通过管理菜单确认切换。'
        return 1
    }
    $pending = Read-LdcJson $script:PendingPath
    if (Test-LdcPending $pending) {
        Write-Host "已有启动窗口（PID $($pending.pid)），请在那里完成凭据输入或关闭失败的启动。"
        return 0
    }
    $version = $script:Versions[$Target.version]
    try {
        Assert-LdcLaunchable $version
        Wait-LdcLauncherSlot
    } catch {
        Write-LdcEvent 'start-preflight-failed' $version.Id $Target.mode 0 1
        throw "$($_.Exception.Message) 日志位置：$($version.LogFile)"
    }
    $launchToken = [guid]::NewGuid().ToString('N')
    Write-Host ("启动目标：{0} · {1} · {2}" -f $version.Label,(Format-LdcMode $Target.mode),$version.Status)
    $worker = Start-LdcWorker $version $Target.mode $launchToken
    try {
        $wmi = Get-LdcProcess $worker.Id
        $birth = if ($wmi) { Get-LdcBirth $wmi } else { 0 }
        Write-LdcJson $script:PendingPath @{token=$launchToken;version=$version.Id;mode=$Target.mode;pid=$worker.Id;birth=$birth}
        Write-LdcEvent 'start-request' $version.Id $Target.mode $worker.Id
        $deadline = [datetime]::UtcNow.AddSeconds(12)
        do {
            $result = Read-LdcJson (Get-LdcOutcomePath $launchToken)
            if ($result -or $worker.HasExited) {
                $code = if ($result) { [int]$result.exitCode } else { [int]$worker.ExitCode }
                Write-LdcEvent 'start-failed' $version.Id $Target.mode $worker.Id $code
                Write-Host "启动窗口已退出或报告故障，退出码 $code。日志：$($version.LogFile)。可在菜单 9 回滚。"
                return 1
            }
            $observed = Get-LdcObservation
            if ($observed.State -eq 'running' -and $observed.Version.Id -eq $version.Id -and ($observed.Mode -eq $Target.mode -or $observed.Mode -eq 'unknown')) {
                Show-LdcStatus (Get-LdcObservation -IncludeHealth)
                Write-Host "日志：$($version.LogFile)。如工具数未更新，请刷新原 ChatGPT 插件。"
                return 0
            }
            Start-Sleep -Milliseconds 350
        } while ([datetime]::UtcNow -lt $deadline)
        Write-Host "启动窗口 PID $($worker.Id) 仍在预检、等待凭据或初始化。管理窗口已结束等待，可在启动窗口用 Ctrl+C 取消。请查看该窗口，或用菜单 7 查询状态。日志：$($version.LogFile)"
        return 0
    } finally {
        $worker.Dispose()
    }
}

function Stop-LdcInstance {
    param($Observed)
    if ($Observed.State -eq 'stopped') {
        if (Test-LdcPending (Read-LdcJson $script:PendingPath)) {
            Write-Host '启动窗口仍在等待凭据或 PID 生成。请在启动窗口取消，然后复查状态。'
            return 1
        }
        Clear-LdcStaleLaunchWrappers
        Write-Host '服务未运行。'
        return 0
    }
    if ($Observed.State -ne 'running') { throw "拒绝停止：$($Observed.Reason)" }
    try { $owned = Get-Process -Id $Observed.Pid -ErrorAction Stop } catch { throw '原进程已消失。请刷新状态后再决定。' }
    try {
        $null = $owned.Handle
        $current = Get-LdcObservation
        if ($owned.HasExited -or $current.State -ne 'running' -or $current.Pid -ne $Observed.Pid -or
            $current.Birth -ne $Observed.Birth -or $current.Version.Id -ne $Observed.Version.Id) {
            throw '拒绝停止：进程身份或状态已变化。'
        }
        $pending = Read-LdcJson $script:PendingPath
        if ($pending -and $pending.token -match '^[a-f0-9]{32}$') {
            $tokenStopFlag = Join-Path $script:DataDir ("stop-requested-$($pending.token).json")
            try {
                Write-LdcJson $tokenStopFlag @{
                    token = [string]$pending.token
                    workerPid = if ($pending.pid) { [int]$pending.pid } else { 0 }
                    targetPid = [int]$Observed.Pid
                    utc = [datetime]::UtcNow.ToString('o')
                }
            } catch { }
        }
        & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $owned.Id /T /F | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw '停止失败，请用状态入口核验。' }
        if (!$owned.WaitForExit(6000)) { throw '停止后进程仍存活，拒绝继续切换。' }
        if ((Get-LdcObservation).State -ne 'stopped') { throw '停止后另有项目隧道出现，拒绝继续切换。' }
        Write-LdcEvent 'stopped' $Observed.Version.Id $Observed.Mode $Observed.Pid
        $waitDeadline = [datetime]::UtcNow.AddMilliseconds(1000)
        $targetTok = if ($pending -and $pending.token -match '^[a-f0-9]{32}$') { [string]$pending.token } else { '' }
        while ($targetTok -and [datetime]::UtcNow -lt $waitDeadline) {
            Start-Sleep -Milliseconds 150
            $remaining = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object {
                $_.ProcessId -ne $PID -and $_.CommandLine -and
                $_.CommandLine.IndexOf($script:ManagerFile, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and
                $_.CommandLine.IndexOf($targetTok, [StringComparison]::OrdinalIgnoreCase) -ge 0
            })
            if ($remaining.Count -eq 0) { break }
        }
        Clear-LdcStaleLaunchWrappers
        Write-Host "已确认 PID $($Observed.Pid) 退出。"
        return 0
    } finally {
        $owned.Dispose()
    }
}

function Invoke-LdcChange {
    param($Target,[ValidateSet('select','restart','rollback')][string]$Kind)
    $observed = Get-LdcObservation -IncludeHealth
    if ($observed.State -eq 'unsafe') { throw "拒绝切换：$($observed.Reason)" }
    if ($observed.State -eq 'stopped' -and (Test-LdcPending (Read-LdcJson $script:PendingPath))) {
        throw '启动窗口仍在等待凭据或初始化，请先完成或取消。'
    }
    if ($Kind -eq 'restart') {
        if ($observed.State -ne 'running' -or $observed.Mode -eq 'unknown') {
            throw '只有已确认版本和模式的运行实例可以重启。'
        }
        $Target = [pscustomobject]@{version=$observed.Version.Id;mode=$observed.Mode}
    }
    $selection = Get-LdcSelection
    $version = $script:Versions[$Target.version]
    $same = $observed.State -eq 'running' -and $observed.Version.Id -eq $Target.version -and $observed.Mode -eq $Target.mode
    $verb = switch ($Kind) { select { '选择' }; restart { '重启' }; rollback { '回滚至' } }
    $message = "$verb $($version.Label) · $(Format-LdcMode $Target.mode)"
    if ($observed.State -eq 'running' -and (!$same -or $Kind -eq 'restart')) {
        $message += "，将结束 PID $($observed.Pid) 的服务及其子进程"
    }
    if ($Target.mode -eq 'terminal') { $message += '；终端具有当前 Windows 用户权限' }
    if (!(Confirm-LdcAction $message)) { return 0 }
    $launch = $Kind -ne 'select' -or ($observed.State -eq 'running' -and !$same)
    if ($launch -and (!$same -or $Kind -eq 'restart')) {
        Assert-LdcLaunchable $version
        if ($observed.State -eq 'running') {
            if ((Stop-LdcInstance $observed) -ne 0) { return 1 }
            if ($Kind -ne 'rollback' -and $observed.Version.Id -ne $Target.version -and $observed.Mode -ne 'unknown' -and
                $observed.Health -and $observed.Health.Health -eq 200 -and $observed.Health.Ready -eq 200) {
                $selection.rollback = [pscustomobject]@{version=$observed.Version.Id;mode=$observed.Mode}
            }
        }
        $selection.target = $Target
        Write-LdcJson $script:SelectionPath $selection
        return (Start-LdcTarget $Target)
    }
    $selection.target = $Target
    Write-LdcJson $script:SelectionPath $selection
    Write-Host '已保存此目标，供下次启动使用。'
    return 0
}

function Get-LdcLogSummary {
    param([string]$Path)
    Assert-LdcPlainPath $Path
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    foreach ($line in (Get-Content -LiteralPath $Path -Tail 20 -Encoding UTF8)) {
        try {
            $event = $line | ConvertFrom-Json -ErrorAction Stop
            $message = [string]$(if ($event.msg) { $event.msg } else { $event.message })
            if (!$message) { continue }
            $stamp = if ([string]$event.time -match '^[0-9:.TZ+-]{10,40}$') { $event.time } else { '' }
            $level = if ([string]$event.level -match '^[A-Za-z]{3,8}$') { $event.level } else { '' }
            if ($message -match '(?i)authorization|bearer|api[ _-]*key|credential|secret|sk-[a-z0-9_-]+') {
                "$stamp $level [认证或凭据信息已隐藏]"
            } else {
                "$stamp $level $($message -replace '[\x00-\x1f\x7f]', ' ')"
            }
        } catch { }
    }
}

function Get-LdcLogs {
    $observed = Get-LdcObservation
    $version = if ($observed.Version) { $observed.Version } else { $script:Versions[(Get-LdcSelection).target.version] }
    @{tunnelPath=$version.LogFile;activityPath=$script:ActivityPath;tunnel=@(Get-LdcLogSummary $version.LogFile);events=@(Get-LdcEvents)}
}

function Get-LdcEngineProcessState {
    param([int]$ProcessId,[string]$BirthUtc)
    if ($ProcessId -le 0) { return 'dead' }
    $proc = Get-LdcProcess $ProcessId
    if (!$proc) { return 'dead' }
    if ([string]::IsNullOrWhiteSpace($BirthUtc)) { return 'unknown' }
    try {
        $expected = [datetimeoffset]::Parse($BirthUtc).UtcDateTime
        $actual = ([datetime]$proc.CreationDate).ToUniversalTime()
        if ([math]::Abs(($expected - $actual).TotalSeconds) -le 15) { return 'alive' }
        return 'dead'
    } catch { return 'unknown' }
}

function Test-LdcEngineProcessAlive {
    param([int]$ProcessId,[string]$BirthUtc)
    return ((Get-LdcEngineProcessState $ProcessId $BirthUtc) -eq 'alive')
}

function Test-LdcSessionHasCalls {
    param([string]$CurrentPath, [string]$ArchivePath)
    $hasCalls = $false
    $totalBytes = 0L
    foreach ($p in @($CurrentPath, $ArchivePath)) {
        if (!$p -or !(Test-Path -LiteralPath $p -PathType Leaf)) { continue }
        try {
            $fi = [IO.FileInfo]::new($p)
            $len = [long]$fi.Length
            $totalBytes += $len
            if ($hasCalls) { continue }
            if ($len -gt 8192) {
                $hasCalls = $true
            } elseif ($len -gt 0) {
                $rawText = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)
                if ($rawText -match '"(?:tool_name|request_id|execution_id)"\s*:\s*"[^"]+"') {
                    $hasCalls = $true
                }
            }
        } catch {
            # Fail safe: treat unreadable file as having calls so it is not archived prematurely.
            $hasCalls = $true
        }
    }
    return [pscustomobject]@{ HasCalls = $hasCalls; TotalBytes = $totalBytes }
}

function Get-LdcTraceQuery {
    param($Arguments)
    $limit = 200
    if ($Arguments -and $null -ne $Arguments.limit) {
        if ($Arguments.limit -isnot [int] -and $Arguments.limit -isnot [long]) { throw 'INVALID_ARGUMENT' }
        $limit = [int]$Arguments.limit
        if ($limit -lt 1 -or $limit -gt 1000) { throw 'INVALID_ARGUMENT' }
    }
    $sinceSeq = 0
    if ($Arguments -and $null -ne $Arguments.sinceSeq) {
        if ($Arguments.sinceSeq -isnot [int] -and $Arguments.sinceSeq -isnot [long]) { throw 'INVALID_ARGUMENT' }
        $sinceSeq = [int]$Arguments.sinceSeq
        if ($sinceSeq -lt 0) { throw 'INVALID_ARGUMENT' }
    }
    $usePerEngineCursor = $false
    $sinceSeqMap = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([System.StringComparer]::Ordinal)
    if ($Arguments -and $null -ne $Arguments.sinceSeqByEngine) {
        $rawMap = $Arguments.sinceSeqByEngine
        if ($rawMap -is [System.Collections.IDictionary]) {
            $usePerEngineCursor = $true
            foreach ($k in $rawMap.Keys) {
                $val = $rawMap[$k]
                if ($val -isnot [int] -and $val -isnot [long]) { throw 'INVALID_ARGUMENT' }
                $iv = [int]$val
                if ($iv -lt 0) { throw 'INVALID_ARGUMENT' }
                $sinceSeqMap[[string]$k] = $iv
            }
        } elseif ($rawMap -is [psobject]) {
            $usePerEngineCursor = $true
            foreach ($prop in $rawMap.PSObject.Properties) {
                $val = $prop.Value
                if ($val -isnot [int] -and $val -isnot [long]) { throw 'INVALID_ARGUMENT' }
                $iv = [int]$val
                if ($iv -lt 0) { throw 'INVALID_ARGUMENT' }
                $sinceSeqMap[[string]$prop.Name] = $iv
            }
        } else {
            throw 'INVALID_ARGUMENT'
        }
    }
    $providerFilter = if ($Arguments -and $Arguments.provider -is [string] -and $Arguments.provider.Trim()) { $Arguments.provider.Trim() } else { $null }
    $toolFilter = if ($Arguments -and $Arguments.tool -is [string] -and $Arguments.tool.Trim()) { $Arguments.tool.Trim() } else { $null }
    $statusFilter = if ($Arguments -and $Arguments.status -is [string] -and $Arguments.status.Trim()) { $Arguments.status.Trim() } else { $null }

    $observed = Get-LdcObservation
    $version = if ($observed.Version) { $observed.Version } else { $script:Versions[(Get-LdcSelection).target.version] }
    $runtimeDir = Split-Path -Parent $version.LogFile
    $obsDir = Join-Path $runtimeDir 'observability'
    Assert-LdcPlainPath $obsDir

    $obsDirs = New-Object System.Collections.Generic.List[string]
    $seenDirs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($seenDirs.Add($obsDir)) { $obsDirs.Add($obsDir) }
    if ($script:GeminiRuntimeDir -and $script:GeminiInstanceId -and $script:GeminiHostScript -and
        (Test-Path -LiteralPath $script:GeminiHostScript -PathType Leaf)) {
        $geminiObsDir = Join-Path $script:GeminiRuntimeDir "$($script:GeminiInstanceId)\install\engine\test-runtime\observability"
        if (Test-Path -LiteralPath $geminiObsDir -PathType Container) {
            Assert-LdcPlainPath $geminiObsDir
            if ($seenDirs.Add($geminiObsDir)) { $obsDirs.Add($geminiObsDir) }
        }
    }
    if ($script:ClaudeRuntimeDir -and $script:ClaudeInstanceId -and $script:ClaudeHostScript -and
        (Test-Path -LiteralPath $script:ClaudeHostScript -PathType Leaf)) {
        $claudeObsDir = Join-Path $script:ClaudeRuntimeDir "$($script:ClaudeInstanceId)\install\engine\test-runtime\observability"
        if (Test-Path -LiteralPath $claudeObsDir -PathType Container) {
            Assert-LdcPlainPath $claudeObsDir
            if ($seenDirs.Add($claudeObsDir)) { $obsDirs.Add($claudeObsDir) }
        }
    }

    $sourcesFile = Join-Path $obsDir 'sources.json'
    Assert-LdcPlainPath $sourcesFile
    if (Test-Path -LiteralPath $sourcesFile -PathType Leaf) {
        try {
            $srcCfg = Read-LdcJson $sourcesFile
            $cfgDirs = if ($srcCfg -is [System.Array]) { $srcCfg } elseif ($srcCfg -and $srcCfg.dirs) { @($srcCfg.dirs) } else { @() }
            foreach ($d in $cfgDirs) {
                if ($d -is [string] -and $d.Trim()) {
                    $trimmed = $d.Trim()
                    Assert-LdcPlainPath $trimmed
                    if ($seenDirs.Add($trimmed)) { $obsDirs.Add($trimmed) }
                }
            }
        } catch { }
    }
    if ($Arguments -and $null -ne $Arguments.extraDirs) {
        if ($Arguments.extraDirs -isnot [System.Collections.IEnumerable] -or $Arguments.extraDirs -is [string]) { throw 'INVALID_ARGUMENT' }
        foreach ($d in $Arguments.extraDirs) {
            if ($d -isnot [string] -or !$d.Trim()) { throw 'INVALID_ARGUMENT' }
            $trimmed = $d.Trim()
            Assert-LdcPlainPath $trimmed
            if ($seenDirs.Add($trimmed)) { $obsDirs.Add($trimmed) }
        }
    }

    $dirsOnly = ($Arguments -and $Arguments.dirsOnly -eq $true)
    if ($dirsOnly) {
        return [ordered]@{
            schema = 1
            instance = $script:Instance.key
            observabilityDir = $obsDir
            observabilityDirs = $obsDirs.ToArray()
            dirsOnly = $true
        }
    }

    $activeFiles = New-Object System.Collections.Generic.List[string]
    $sourceFiles = New-Object System.Collections.Generic.List[string]
    $archiveThresholdUtc = [datetime]::UtcNow.AddSeconds(-60)

    foreach ($dir in $obsDirs) {
        if (!(Test-Path -LiteralPath $dir -PathType Container)) { continue }

        # Best-effort non-destructive smart auto-archive for exited engines:
        # - Live or unknown engines are never archived.
        # - Empty start/stop-only sessions keep only the 2 newest exited files.
        # - Sessions with tool calls always keep the 4 newest exited files; positions 5..12 stay if <= 7 days and <= 4 MiB total.
        try {
            $allEventFiles = @(Get-ChildItem -LiteralPath $dir -Filter 'events.*.jsonl' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^events\.(\d+(?:_[a-f0-9]+)?)\.jsonl$' } |
                Sort-Object -Property LastWriteTimeUtc -Descending)
            if ($allEventFiles.Count -gt 2) {
                $archiveDir = Join-Path $dir 'archive'
                $maxEmptyKeep = 2
                $minCallKeep = 4
                $maxCallKeep = 12
                $maxCallAgeUtc = [datetime]::UtcNow.AddDays(-7)
                $maxCallBytes = 4L * 1024L * 1024L
                $emptyKept = 0
                $callKept = 0
                $callKeptBytes = 0L

                foreach ($evFile in $allEventFiles) {
                    if ($evFile.Name -notmatch '^events\.(\d+(?:_[a-f0-9]+)?)\.jsonl$') { continue }
                    $evKey = $Matches[1]
                    $evPid = [int](($evKey -split '_')[0])
                    $activeMatch = Join-Path $dir ("active.$evKey.json")
                    $birthUtc = ''
                    if (Test-Path -LiteralPath $activeMatch -PathType Leaf) {
                        try {
                            $aSnap = Read-LdcJson $activeMatch
                            if ($aSnap -and $aSnap.engine_birth_utc) { $birthUtc = [string]$aSnap.engine_birth_utc }
                        } catch { }
                    }
                    $stateCheck = 'dead'
                    try { $stateCheck = Get-LdcEngineProcessState $evPid $birthUtc } catch { $stateCheck = 'unknown' }
                    if ($stateCheck -eq 'alive' -or $stateCheck -eq 'unknown') { continue }

                    $rotFile = Join-Path $dir ("events.$evKey.1.jsonl")
                    $sessionInfo = Test-LdcSessionHasCalls -CurrentPath $evFile.FullName -ArchivePath $rotFile
                    $hasCalls = [bool]$sessionInfo.HasCalls
                    $sessionBytes = [long]$sessionInfo.TotalBytes

                    $shouldArchive = $false
                    if ($hasCalls) {
                        if ($callKept -lt $minCallKeep) {
                            $callKept++
                            $callKeptBytes += $sessionBytes
                        } elseif ($callKept -lt $maxCallKeep -and $evFile.LastWriteTimeUtc -ge $maxCallAgeUtc -and ($callKeptBytes + $sessionBytes) -le $maxCallBytes) {
                            $callKept++
                            $callKeptBytes += $sessionBytes
                        } elseif ($evFile.LastWriteTimeUtc -le $archiveThresholdUtc) {
                            $shouldArchive = $true
                        }
                    } else {
                        if ($emptyKept -lt $maxEmptyKeep) {
                            $emptyKept++
                        } elseif ($evFile.LastWriteTimeUtc -le $archiveThresholdUtc) {
                            $shouldArchive = $true
                        }
                    }

                    if (!$shouldArchive) { continue }
                    Assert-LdcPlainPath $archiveDir
                    $null = [IO.Directory]::CreateDirectory($archiveDir)
                    Assert-LdcPlainPath $archiveDir
                    foreach ($moveName in @("events.$evKey.jsonl", "events.$evKey.1.jsonl", "active.$evKey.json")) {
                        $srcMove = Join-Path $dir $moveName
                        if (Test-Path -LiteralPath $srcMove -PathType Leaf) {
                            Assert-LdcPlainPath $srcMove
                            $dstMove = Join-Path $archiveDir $moveName
                            try {
                                if ([IO.File]::Exists($dstMove)) {
                                    $dstMove = Join-Path $archiveDir ("$moveName." + [guid]::NewGuid().ToString('N').Substring(0, 8))
                                }
                                Assert-LdcPlainPath $dstMove
                                [IO.File]::Move($srcMove, $dstMove)
                            } catch { }
                        }
                    }
                }
            }
        } catch { }

        foreach ($item in (Get-ChildItem -LiteralPath $dir -Filter 'active.*.json' -File -ErrorAction SilentlyContinue)) {
            Assert-LdcPlainPath $item.FullName
            $activeFiles.Add($item.FullName)
        }
        $activeLegacyPath = Join-Path $dir 'active.json'
        Assert-LdcPlainPath $activeLegacyPath
        if (Test-Path -LiteralPath $activeLegacyPath -PathType Leaf) {
            $activeFiles.Add($activeLegacyPath)
        }

        # Collect per-engine event files sorted newest first (archive before active within each engine).
        $pidGroups = @{}
        foreach ($ef in (Get-ChildItem -LiteralPath $dir -Filter 'events.*.jsonl' -File -ErrorAction SilentlyContinue)) {
            Assert-LdcPlainPath $ef.FullName
            if ($ef.Name -match '^events\.(\d+(?:_[a-f0-9]+)?)\.1\.jsonl$') {
                $k = $Matches[1]
                if (!$pidGroups.ContainsKey($k)) { $pidGroups[$k] = @{ archive = $null; current = $null; latest = $ef.LastWriteTimeUtc } }
                $pidGroups[$k].archive = $ef.FullName
                if ($ef.LastWriteTimeUtc -gt $pidGroups[$k].latest) { $pidGroups[$k].latest = $ef.LastWriteTimeUtc }
            } elseif ($ef.Name -match '^events\.(\d+(?:_[a-f0-9]+)?)\.jsonl$') {
                $k = $Matches[1]
                if (!$pidGroups.ContainsKey($k)) { $pidGroups[$k] = @{ archive = $null; current = $null; latest = $ef.LastWriteTimeUtc } }
                $pidGroups[$k].current = $ef.FullName
                if ($ef.LastWriteTimeUtc -gt $pidGroups[$k].latest) { $pidGroups[$k].latest = $ef.LastWriteTimeUtc }
            }
        }
        $sortedKeys = @($pidGroups.Keys | Sort-Object -Property @{ Expression = { $pidGroups[$_].latest } } -Descending)
        if ($sinceSeq -eq 0 -and !$usePerEngineCursor -and $sortedKeys.Count -gt 12) {
            # Prioritize live/unknown engines and sessions with real tool calls so empty sessions never evict them.
            $priorityKeys = New-Object System.Collections.Generic.List[string]
            $emptyKeys = New-Object System.Collections.Generic.List[string]
            foreach ($k in $sortedKeys) {
                $isPriority = $false
                $evPid = [int](($k -split '_')[0])
                $activeMatch = Join-Path $dir ("active.$k.json")
                $birthUtc = ''
                if (Test-Path -LiteralPath $activeMatch -PathType Leaf) {
                    try {
                        $aSnap = Read-LdcJson $activeMatch
                        if ($aSnap -and $aSnap.engine_birth_utc) { $birthUtc = [string]$aSnap.engine_birth_utc }
                    } catch { }
                }
                $st = 'dead'
                try { $st = Get-LdcEngineProcessState $evPid $birthUtc } catch { $st = 'unknown' }
                if ($st -eq 'alive' -or $st -eq 'unknown') {
                    $isPriority = $true
                } else {
                    $si = Test-LdcSessionHasCalls -CurrentPath $pidGroups[$k].current -ArchivePath $pidGroups[$k].archive
                    if ($si.HasCalls) { $isPriority = $true }
                }
                if ($isPriority) { $priorityKeys.Add($k) } else { $emptyKeys.Add($k) }
            }
            $selected = New-Object System.Collections.Generic.List[string]
            foreach ($k in $priorityKeys) {
                if ($selected.Count -ge 12) { break }
                $selected.Add($k)
            }
            foreach ($k in $emptyKeys) {
                if ($selected.Count -ge 12) { break }
                $selected.Add($k)
            }
            $sortedKeys = $selected.ToArray()
        }
        foreach ($k in $sortedKeys) {
            if ($pidGroups[$k].archive) { $sourceFiles.Add($pidGroups[$k].archive) }
            if ($pidGroups[$k].current) { $sourceFiles.Add($pidGroups[$k].current) }
        }
        $legacyArchive = Join-Path $dir 'events.1.jsonl'
        $legacyCurrent = Join-Path $dir 'events.jsonl'
        Assert-LdcPlainPath $legacyArchive
        Assert-LdcPlainPath $legacyCurrent
        if (Test-Path -LiteralPath $legacyArchive -PathType Leaf) { $sourceFiles.Add($legacyArchive) }
        if (Test-Path -LiteralPath $legacyCurrent -PathType Leaf) { $sourceFiles.Add($legacyCurrent) }
    }

    $engines = New-Object System.Collections.Generic.List[object]
    $mergedRequests = New-Object System.Collections.Generic.List[object]
    $mergedExecutions = New-Object System.Collections.Generic.List[object]
    $anyEngineAlive = $false
    $primaryActive = $null

    foreach ($af in $activeFiles) {
        try {
            $snap = Read-LdcJson $af
            if (!$snap) { continue }
            $engineState = 'dead'
            if ($snap.engine_pid) {
                $engineState = Get-LdcEngineProcessState ([int]$snap.engine_pid) ([string]$snap.engine_birth_utc)
            }
            $alive = ($engineState -eq 'alive')
            if ($alive) { $anyEngineAlive = $true }
            $engineKey = if ($snap.engine_key -is [string] -and $snap.engine_key) { $snap.engine_key } elseif ($snap.engine_pid) { [string]$snap.engine_pid } else { '0' }
            $snap | Add-Member -NotePropertyName engineKey -NotePropertyValue $engineKey -Force
            $snap | Add-Member -NotePropertyName engineState -NotePropertyValue $engineState -Force
            $snap | Add-Member -NotePropertyName engineAlive -NotePropertyValue $alive -Force
            foreach ($req in @($snap.active_requests)) {
                if ($engineState -eq 'dead') {
                    $req | Add-Member -NotePropertyName status -NotePropertyValue 'interrupted' -Force
                } elseif ($engineState -eq 'unknown') {
                    $req | Add-Member -NotePropertyName status -NotePropertyValue 'unknown' -Force
                }
                $req | Add-Member -NotePropertyName engine_pid -NotePropertyValue $snap.engine_pid -Force
                $mergedRequests.Add($req)
            }
            foreach ($exec in @($snap.active_executions)) {
                if ($engineState -eq 'dead') {
                    $exec | Add-Member -NotePropertyName status -NotePropertyValue 'interrupted' -Force
                } elseif ($engineState -eq 'unknown') {
                    $exec | Add-Member -NotePropertyName status -NotePropertyValue 'unknown' -Force
                }
                $exec | Add-Member -NotePropertyName engine_pid -NotePropertyValue $snap.engine_pid -Force
                $mergedExecutions.Add($exec)
            }
            $engines.Add($snap)
            if ($null -eq $primaryActive -or $alive) { $primaryActive = $snap }
        } catch { }
    }

    $activeSummary = if ($engines.Count -gt 0) {
        [ordered]@{
            schema = 1
            engine_pid = if ($primaryActive) { $primaryActive.engine_pid } else { $null }
            engine_birth_utc = if ($primaryActive) { $primaryActive.engine_birth_utc } else { $null }
            active_requests = $mergedRequests.ToArray()
            active_executions = $mergedExecutions.ToArray()
        }
    } else { $null }

    $sensitiveRegex = '(?i)\bauthorization\s*[:=]\s*(?:bearer|basic|digest|token)\s+[^\s,;''"`]+|\b(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}|\b(?:authorization|x-api-key|api[ _-]*key|credential|secret|password|passwd|pwd|access[ _-]*token|refresh[ _-]*token|id[ _-]*token|token)\b\s*(?::|=|\s)\s*(?:(?:bearer|basic)\s+)?[^\s,;''"`]+|\b(?:sk-[a-z0-9_-]{10,}|ghp_[a-z0-9]{20,}|github_pat_[a-z0-9_]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b'
    $events = New-Object System.Collections.Generic.List[object]
    $seenIds = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    $lastSeq = 0
    $lastSeqByEngine = [ordered]@{}
    $tailCount = [math]::Min([math]::Max($limit * 4, 400), 4000)

    foreach ($srcFile in $sourceFiles) {
        foreach ($line in (Get-Content -LiteralPath $srcFile -Tail $tailCount -Encoding UTF8)) {
            if (!$line -or !$line.Trim()) { continue }
            try {
                $ev = $line | ConvertFrom-Json -ErrorAction Stop
                if ($ev.event_id -is [string] -and $ev.event_id -and !$seenIds.Add($ev.event_id)) { continue }
                $engineCursorKey = if ($ev.engine_key -is [string] -and $ev.engine_key) { $ev.engine_key } elseif ($null -ne $ev.engine_pid) { [string]$ev.engine_pid } else { '0' }
                $pidKey = if ($null -ne $ev.engine_pid) { [string]$ev.engine_pid } else { '0' }
                if ($ev.seq -is [int] -or $ev.seq -is [long]) {
                    $evSeq = [int]$ev.seq
                    if ($evSeq -gt $lastSeq) { $lastSeq = $evSeq }
                    if (!$lastSeqByEngine.Contains($engineCursorKey) -or $evSeq -gt [int]$lastSeqByEngine[$engineCursorKey]) {
                        $lastSeqByEngine[$engineCursorKey] = $evSeq
                    }
                    if ($usePerEngineCursor) {
                        if ($sinceSeqMap.ContainsKey($engineCursorKey) -and $evSeq -le $sinceSeqMap[$engineCursorKey]) { continue }
                        if ($engineCursorKey -ne $pidKey -and $sinceSeqMap.ContainsKey($pidKey) -and $evSeq -le $sinceSeqMap[$pidKey]) { continue }
                    } elseif ($sinceSeq -gt 0 -and $evSeq -le $sinceSeq) {
                        continue
                    }
                }
                if ($providerFilter -and $ev.provider -cne $providerFilter) { continue }
                if ($toolFilter -and $ev.tool_name -cne $toolFilter) { continue }
                if ($statusFilter -and $ev.status -cne $statusFilter) { continue }
                if ($ev.error_summary -is [string] -and $ev.error_summary -match $sensitiveRegex) {
                    $ev.error_summary = [regex]::Replace($ev.error_summary, $sensitiveRegex, '[认证或凭据信息已隐藏]')
                }
                $events.Add($ev)
            } catch { }
        }
    }

    [object[]]$ordered = if ($events.Count -gt 1) {
        @($events.ToArray() | Sort-Object -Property @{Expression={ try { [datetimeoffset]::Parse([string]$_.timestamp).UtcTicks } catch { [long]0 } }}, @{Expression={[int]$_.engine_pid}}, @{Expression={[int]$_.seq}})
    } elseif ($events.Count -eq 1) {
        @($events[0])
    } else {
        @()
    }
    [object[]]$slice = if ($ordered.Length -gt $limit) {
        $start = $ordered.Length - $limit
        $ordered[$start..($ordered.Length - 1)]
    } else {
        $ordered
    }

    [ordered]@{
        schema = 1
        instance = $script:Instance.key
        observabilityDir = $obsDir
        observabilityDirs = $obsDirs.ToArray()
        engineAlive = $anyEngineAlive
        engines = $engines.ToArray()
        active = $activeSummary
        events = $slice
        totalReturned = $slice.Length
        lastSeq = $lastSeq
        lastSeqByEngine = $lastSeqByEngine
    }
}

function Show-LdcLogs {
    $logs = Get-LdcLogs
    Write-Host "隧道日志：$($logs.tunnelPath)"
    $logs.tunnel | Out-Host
    Write-Host "管理操作：$($logs.activityPath)"
    $logs.events | Out-Host
}
function Invoke-LdcLocked {
    param([scriptblock]$LockedAction)
    $lock = New-Object Threading.Mutex($false, "Local\LDC-management-$($script:Instance.key)")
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
