#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$PackageZip,
    [Parameter(Mandatory = $true)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ExpectedSha256,
    [switch]$Accept,
    [switch]$RequireSignature,
    [string]$PublicKeyPath,
    [int]$TestFailAfterFiles = 0
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$maint = Join-Path (Split-Path -Parent $PSScriptRoot) 'management/LDC-Maintenance.ps1'
. $maint
Invoke-LdcOfflineUpgrade -Target $Target -PackageZip $PackageZip -ExpectedSha256 $ExpectedSha256 -Accept:$Accept -RequireSignature:$RequireSignature -PublicKeyPath $PublicKeyPath -TestFailAfterFiles $TestFailAfterFiles
