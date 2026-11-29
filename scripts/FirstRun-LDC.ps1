$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Write-Host 'Local Desktop Commander v1.0.1 | First-run setup'
try {
 $node=& node --version
 if($LASTEXITCODE){throw 'Node.js not found. Install Node.js first from https://nodejs.org/en/download/'}
 Write-Host "Node.js: $node"
 $npm=& npm.cmd --version
 if($LASTEXITCODE){throw 'npm.cmd not found'}
 Write-Host "npm: $npm"
 if(!(Test-Path (Join-Path $root 'transports/openai/bin/tunnel-client.exe'))){throw 'Missing tunnel client: download full release ZIP, not source ZIP'}
 if(!(Test-Path (Join-Path $root 'engine/upstream/dist/index.js'))){throw 'Missing compiled engine: download full release ZIP'}
 $sdk=Join-Path $root 'engine/upstream/node_modules/@modelcontextprotocol/sdk/package.json'
 if(!(Test-Path $sdk)){
  Write-Host 'Installing locked runtime dependencies with npm.cmd ci...'
  Push-Location (Join-Path $root 'engine/upstream')
  try { & npm.cmd ci --omit=dev --ignore-scripts --no-audit; if($LASTEXITCODE){throw 'npm ci failed; check network or proxy and retry'} } finally { Pop-Location }
 }
 if(!(Test-Path $sdk)){throw 'Missing runtime dependencies after installation'}
 $profile=Join-Path $root 'engine/profile.local.yaml'
 if(Test-Path $profile){
  Write-Host 'Existing configuration detected. Keeping authorized root, Tunnel ID, proxy and key.'
  return
 }
 $workspace=Join-Path $root 'engine/workspace'
 New-Item -ItemType Directory -Path $workspace -Force | Out-Null
 $directory=Read-Host "Authorized directory [Enter for $workspace]"
 if(!$directory){$directory=$workspace}
 $id=Read-Host 'Paste Tunnel ID created in OpenAI Platform (tunnel_...)'
 & (Join-Path $root 'scripts/configure.ps1') -AuthorizedDirectory $directory -TunnelId $id -Mode files
 if(!(Test-Path $profile)){throw 'Configuration not saved. Run Setup-LDC.cmd again and confirm with Y'}
 Write-Host 'SETUP_PASS: local runtime installed and Tunnel configured.'
 Write-Host 'Next: LDC management menu 12 -> enter Runtime Key, 11 -> proxy (if needed), 1 -> start.'
 Write-Host 'Then connect the same Tunnel in ChatGPT Plugins and test read_file.'
} catch {
 Write-Host ("SETUP_FAILED: "+$_.Exception.Message) -ForegroundColor Red
 exit 1
}
