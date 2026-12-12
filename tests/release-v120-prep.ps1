#Requires -Version 5.1
# R4 disposable offline updater fixture: never targets an installed Local DC instance.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$updater=Join-Path $root 'scripts/Update-LDC-GUI.ps1'
$base=Join-Path (Join-Path $root 'test-runtime') ('v120-updater-'+[guid]::NewGuid().ToString('N'))
$installed=Join-Path $base 'installed'
$staged=Join-Path $base 'source'
$zip=Join-Path $base 'v120-fixture.zip'
function Put([string]$baseDir,[string]$rel,[string]$content) {
    $f=Join-Path $baseDir $rel
    $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $f))
    [IO.File]::WriteAllText($f,$content,[Text.UTF8Encoding]::new($false))
}
function Check([bool]$ok,[string]$label) {
    if(!$ok){throw ('V120_FIXTURE_FAIL '+$label)}
    Write-Output ('PASS '+$label)
}
function ExpectError([scriptblock]$run,[string]$expected) {
    try { & $run | Out-Null }
    catch {
        $reason=$_.Exception.Message
        if($reason.Contains($expected)){return}
        throw ('UNEXPECTED_UPDATER_ERROR '+$reason)
    }
    throw ('UPDATER_ERROR_NOT_RAISED '+$expected)
}
try {
    $null=[IO.Directory]::CreateDirectory($base)
    Put $installed 'GUI/LocalDC.Gui.exe' 'old-v1.1.1-binary'
    Put $installed 'management/LDC-CLI.ps1' 'old-cli'
    Put $installed 'engine/profile.local.yaml' 'tunnel_id: tunnel_testonly0001'
    Put $installed 'engine/allowed-root.txt' 'D:\test-only'
    Put $installed 'management/runtime/gemini/demo/credentials/token.dpapi' 'encrypted-fixture-marker'
    Put $installed 'management/versions.json' '{"defaults":{"version":"p6"},"rollback":{"version":"p6"},"versions":[{"id":"p6","label":"Local DC v1.1.1","status":"stable","directory":"engine","launcher":"LocalDC.ps1"}]}'
    Put $staged 'GUI/LocalDC.Gui.exe' 'new-v1.2.0-binary'
    Put $staged 'management/LDC-CLI.ps1' 'new-cli'
    Put $staged 'transports/gemini/host.mjs' '// synthetic host entry'
    Put $staged 'transports/gemini/package.json' '{"name":"ldc-gemini-transport"}'
    Put $staged 'transports/gemini/package-lock.json' '{"lockfileVersion":3}'
    Put $staged 'transports/gemini/manifest.json' '{"schema":1}'
    Put $staged 'LDC-RELEASE-MANIFEST.json' '{"version":"1.2.0","status":"release-candidate"}'
    1..20 | ForEach-Object {Put $staged ("docs/fixture-{0:d2}.txt" -f $_) 'test only'}
    Compress-Archive -Path (Join-Path $staged '*') -DestinationPath $zip
    $sha=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    $zipReader=[IO.Compression.ZipFile]::OpenRead($zip)
    try { Check ($zipReader.Entries.Count -ge 25) 'synthetic ZIP has required entries' }
    finally { $zipReader.Dispose() }
    ExpectError { & $updater -Target $installed -PackageZip $zip -ExpectedSha256 $sha -Accept -TestFailAfterFiles 3 } 'B7_UPDATE_ROLLED_BACK'
    Check (([IO.File]::ReadAllText((Join-Path $installed 'GUI/LocalDC.Gui.exe'))) -eq 'old-v1.1.1-binary') 'injected failure restores old GUI'
    Check (!(Test-Path -LiteralPath (Join-Path $installed 'transports/gemini/host.mjs'))) 'rollback removes newly added Gemini module'
    Check (([IO.File]::ReadAllText((Join-Path $installed 'management/runtime/gemini/demo/credentials/token.dpapi'))) -eq 'encrypted-fixture-marker') 'rollback preserves protected runtime token'
    & $updater -Target $installed -PackageZip $zip -ExpectedSha256 $sha -Accept | Out-Null
    Check (([IO.File]::ReadAllText((Join-Path $installed 'GUI/LocalDC.Gui.exe'))) -eq 'new-v1.2.0-binary') 'v1.2.0 upgrades GUI'
    Check (Test-Path -LiteralPath (Join-Path $installed 'transports/gemini/host.mjs')) 'v1.2.0 admits bounded Gemini production module'
    $reg=[IO.File]::ReadAllText((Join-Path $installed 'management/versions.json'))|ConvertFrom-Json
    Check (@($reg.versions|Where-Object {$_.id -eq 'p6' -and $_.label -eq 'Local DC v1.2.0'}).Count -eq 1) 'preserved p6 registry ID with updated GUI label'
    Check (([IO.File]::ReadAllText((Join-Path $installed 'management/runtime/gemini/demo/credentials/token.dpapi'))) -eq 'encrypted-fixture-marker') 'upgrade preserves Gemini credential marker'
    Check (([IO.File]::ReadAllText((Join-Path $installed 'engine/profile.local.yaml'))) -eq 'tunnel_id: tunnel_testonly0001') 'upgrade preserves existing ChatGPT profile'
    # Guard against replacing a live Gemini host launched as node.exe (not tunnel-client.exe).
    $hostPath=Join-Path $installed 'transports/gemini/host.mjs'
    $nodePath=(Get-Command node.exe -CommandType Application -ErrorAction Stop).Source
    $dummy=Start-Process -FilePath $nodePath -ArgumentList @('-e','"setInterval(() => {}, 1000)"',('"'+$hostPath+'"')) -PassThru -WindowStyle Hidden
    try {
        Start-Sleep -Milliseconds 600
        ExpectError { & $updater -Target $installed -PackageZip $zip -ExpectedSha256 $sha -Accept } 'INSTALL_RUNNING'
        Check (!$dummy.HasExited) 'updater refuses live Gemini host without terminating it'
    }
    finally {
        if(!$dummy.HasExited){$dummy.Kill();$null=$dummy.WaitForExit(5000)}
        $dummy.Dispose()
    }
    $bad=Join-Path $base 'bad-source'
    Copy-Item -LiteralPath $staged -Destination $bad -Recurse
    Put $bad 'transports/gemini/credentials/private.txt' 'blocked'
    $badzip=Join-Path $base 'bad.zip'
    Compress-Archive -Path (Join-Path $bad '*') -DestinationPath $badzip
    $badsha=(Get-FileHash -LiteralPath $badzip -Algorithm SHA256).Hash
    ExpectError { & $updater -Target $installed -PackageZip $badzip -ExpectedSha256 $badsha -Accept } 'PRIVATE_PATH_IN_UPDATE'
    Check (!(Test-Path -LiteralPath (Join-Path $installed 'transports/gemini/credentials/private.txt'))) 'private credential path rejected'
    Write-Output 'V120_DISPOSABLE_UPDATE_FIXTURE_PASS 11/11'
}
finally {
    if(Test-Path -LiteralPath $base){Remove-Item -LiteralPath $base -Recurse -Force}
}
