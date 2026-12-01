#Requires -Version 5.1
[CmdletBinding()]
param([switch]$SkipGuiPublish)
$ErrorActionPreference='Stop'
$project=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$source=Join-Path $project 'scripts/package-b7-rc.ps1'
if(@(& git -C $project status --porcelain).Count){throw 'REFUSE_DIRTY_RELEASE_SOURCE'}
$tag=(& git -C $project rev-parse --short=7 HEAD).Trim()
if($LASTEXITCODE -ne 0 -or $tag -notmatch '^[0-9a-f]{7}$'){throw 'GIT_HEAD_UNAVAILABLE'}
$id='LDC-v1.1.0-Windows-x64'
$stage=Join-Path $project ('dist/'+$id)
$zip=Join-Path $project ('dist/'+$id+'.zip')
if((Test-Path -LiteralPath $stage) -or (Test-Path -LiteralPath $zip)){throw 'REFUSE_OVERWRITE_RELEASE'}
& $source -SkipGuiPublish:$SkipGuiPublish -CandidateId $id
if(!(Test-Path -LiteralPath $zip -PathType Leaf)){throw 'PACKAGE_BUILD_FAILED'}
$sum=Join-Path $project ('dist/'+$id+'-SHA256SUMS.txt')
if(!(Test-Path -LiteralPath $sum)){throw 'RELEASE_CHECKSUM_MISSING'}
Copy-Item -LiteralPath $sum -Destination (Join-Path $project 'dist/SHA256SUMS.txt') -Force
Write-Output ('V110_SOURCE '+$tag)
Write-Output ('V110_PACKAGE '+$zip)
