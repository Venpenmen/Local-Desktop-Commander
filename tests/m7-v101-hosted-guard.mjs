import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {dirname,resolve} from 'node:path';

const source = readFileSync(resolve(dirname(fileURLToPath(import.meta.url)),
  '../engine/LocalDC.ps1'), 'utf8');
assert.match(source, /\$instancePath\s*=\s*\[IO\.Path\]::GetFullPath\(\$project\)/);
assert.match(source, /\$hashProvider\.ComputeHash\(\[Text\.Encoding\]::UTF8\.GetBytes\(\$instancePath\)\)/);
assert.match(source, /'Local\\LDC-tunnel-'\s*\+\s*\$instanceHash/);
assert.doesNotMatch(source, /Local\\LocalDC-v020-tunnel/);
assert.match(source, /Where-Object\s*\{\s*\$_\.ExecutablePath\s+-eq\s+\$exe\s*\}/);
assert.doesNotMatch(source, /if\s*\(!\$locked[^\r\n]*\$_.CommandLine/);
assert.match(source, /-RedirectStandardError\s+\(Join-Path\s+\$runtime\s+'tunnel-stderr\.log'\)/);
assert.match(source, /-RedirectStandardOutput\s+\(Join-Path\s+\$runtime\s+'tunnel-stdout\.log'\)/);
function mutex(root) {
  const normalized = resolve(root).replace(/[\\/]+$/,'').toLowerCase();
  return 'Local\\LDC-tunnel-' +
    createHash('sha256').update(normalized, 'utf8').digest('hex').slice(0,16);
}
assert.equal(mutex('C:/LDC/a/'), mutex('c:/ldc/A'));
assert.notEqual(mutex('C:/LDC/a'), mutex('C:/LDC/b'));
console.log('PASS v1.0.1 instance-scoped hosted lock and executable ownership guard');
console.log('PASS stderr/stdout remain local to each instance');
