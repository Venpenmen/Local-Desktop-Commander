#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$scriptPath = Join-Path $project 'scripts\package-b7-rc.ps1'

# 1. PowerShell 5.1 AST syntax check
$tokens = $null
$errors = $null
[void][Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
if ($errors -and $errors.Count -gt 0) {
    throw ('PARSE_ERROR: ' + ($errors | ForEach-Object { $_.Message } | Out-String))
}

# 2. Validate path normalization & relative-entry extraction logic across edge cases
function Get-NormalizedStagePaths([string]$outputDirectory, [string]$candidateId) {
    $normOut = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($outputDirectory)).TrimEnd('\','/')
    $stage = [IO.Path]::GetFullPath((Join-Path $normOut $candidateId)).TrimEnd('\','/')
    $prefix = $stage + [IO.Path]::DirectorySeparatorChar
    return @{ out = $normOut; stage = $stage; prefix = $prefix }
}

$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ('ldc-v122-pkgpath-' + [guid]::NewGuid().ToString('N').Substring(0,8))
$prevLocation = Get-Location
try {
    $null = [IO.Directory]::CreateDirectory($tmpRoot)
    Set-Location -LiteralPath $tmpRoot

    $cases = @(
        @{ name = 'relative'; input = 'dist/rel-out'; cand = 'LDC-v1.2.2-Test' },
        @{ name = 'relative-trailing-slash'; input = 'dist/rel-out2/'; cand = 'LDC-v1.2.2-Test' },
        @{ name = 'absolute'; input = (Join-Path $tmpRoot 'abs-out'); cand = 'LDC-v1.2.2-Test' },
        @{ name = 'absolute-trailing-backslash'; input = ((Join-Path $tmpRoot 'abs-out2') + '\'); cand = 'LDC-v1.2.2-Test' },
        @{ name = 'chinese-and-spaces'; input = '中文 目录/输出 包'; cand = 'LDC-v1.2.2-Test' },
        @{ name = 'dotdot'; input = 'sub/dir/../../norm-out'; cand = 'LDC-v1.2.2-Test' }
    )

    foreach ($c in $cases) {
        $r = Get-NormalizedStagePaths $c.input $c.cand
        $sampleFile = [IO.Path]::GetFullPath((Join-Path $r.stage 'docs\b7-installation.md'))
        if (!$sampleFile.StartsWith($r.prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw ("CASE_PREFIX_FAIL: " + $c.name + " file=" + $sampleFile + " prefix=" + $r.prefix)
        }
        $rel = $sampleFile.Substring($r.prefix.Length).Replace('\','/')
        if ($rel -cne 'docs/b7-installation.md') {
            throw ("CASE_REL_FAIL: " + $c.name + " got=" + $rel)
        }
        Write-Output ("PASS " + $c.name + " -> " + $rel)
    }

    # Verify out-of-stage path is rejected
    $base = Get-NormalizedStagePaths 'dist/safe' 'LDC-v1.2.2-Test'
    $evil = [IO.Path]::GetFullPath((Join-Path $base.out 'LDC-v1.2.2-Test-evil\docs\b7-installation.md'))
    if ($evil.StartsWith($base.prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'OUT_OF_STAGE_CHECK_FAILED'
    }
    Write-Output 'PASS out-of-stage-rejected'
    Write-Output 'V122_PACKAGE_PATH_PASS'
} finally {
    Set-Location -LiteralPath $prevLocation
    if (Test-Path -LiteralPath $tmpRoot) {
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
