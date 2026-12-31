// tools/test/test-windows-builder-boundaries.cjs
/**
 * Native Windows builders treat their paths and manifests literally
 * (2026-10-28 audit, remaining finding 5).
 *
 * Push-Location without -LiteralPath reads [ ] in a checkout path as a wildcard
 * and fails, or enters another directory. `-ne` coerces, so a manifest whose
 * schema_version is the string "1" passed for the integer 1. Both behaviours
 * are measured on the real PowerShell where the host has one.
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const REPO_ROOT = path.resolve(__dirname, '..', '..');
const BUILD_DIR = path.join(REPO_ROOT, 'tools', 'build');

const builders = fs
	.readdirSync(BUILD_DIR, { recursive: true })
	.map((file) => file.split(path.sep).join('/'))
	.filter((name) => name.endsWith('.ps1'));
assert.ok(builders.length >= 3, 'the builder census must find the native builders');

let pushes = 0;
for (const name of builders) {
	const source = fs.readFileSync(path.join(BUILD_DIR, name), 'utf8');
	for (const line of source.split('\n')) {
		if (!/^\s*(Push-Location|Set-Location)\b/.test(line)) continue;
		pushes += 1;
		assert.match(line, /-LiteralPath\b/, `${name}: a builder path is literal: ${line.trim()}`);
	}
}
assert.ok(pushes >= 3, 'the census must see the builders changing directory');

// Every version a builder reads from JSON (a pin, a receipt, the identity a
// built exe prints) is refused unless it is an integer, the nav owner's guard
// below being the one whose behaviour is measured. The PAC and Lua export
// builders compared theirs with a bare -ne, so the strings "1" and "20700"
// passed for the integers (builder-version-kind).
let versionComparisons = 0;
for (const name of builders) {
	const source = fs.readFileSync(path.join(BUILD_DIR, name), 'utf8');
	for (const match of source.matchAll(/(\$\w+\.\w*version) -ne (\d+)\b/g)) {
		versionComparisons += 1;
		const [, field, value] = match;
		const strict = `(${field} -isnot [int] -and ${field} -isnot [long]) -or ${field} -ne ${value}`;
		assert.ok(
			source.includes(strict),
			`${name}: ${field} must be refused unless it is an integer, as in: ${strict}`
		);
	}
}
assert.ok(versionComparisons >= 5, 'the census must see the builders checking their versions');

const navOwner = fs.readFileSync(
	path.join(BUILD_DIR, 'windows/build_windows_nav_owner.ps1'),
	'utf8'
);
const schemaGuard = navOwner.match(/^\s*if \((.*schema_version.*)\) \{$/m);
assert.ok(schemaGuard, 'the provenance schema guard must exist');

// Windows PowerShell 5.1 parses a JSON integer as [int] and PowerShell 7, which
// the hosted runners use, as [long]: the guard runs on both, and the explicit
// [long] case reproduces the runners' parse on a host that only has 5.1. The
// host toolchain gate guarantees pwsh off Windows.
const POWERSHELL_HOSTS = process.platform === 'win32' ? ['powershell.exe', 'pwsh'] : ['pwsh'];

{
	const scratch = fs.realpathSync(
		fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-builder-boundary-'))
	);
	try {
		const bracketed = path.join(scratch, 'check[1]out');
		fs.mkdirSync(bracketed);
		const script = path.join(scratch, 'probe.ps1');
		const quoted = bracketed.replace(/'/g, "''");
		fs.writeFileSync(
			script,
			`$ErrorActionPreference = 'Stop'
$buildDir = '${quoted}'
Push-Location -LiteralPath $buildDir
try { if ((Get-Location).ProviderPath -cne $buildDir) { throw 'Wrong directory' } } finally { Pop-Location }
$SchemaVersion = 1
$cases = @(
 @{ Manifest = '{"schema_version":1}' | ConvertFrom-Json; Refused = $false },
 @{ Manifest = [pscustomobject]@{ schema_version = [int]1 }; Refused = $false },
 @{ Manifest = [pscustomobject]@{ schema_version = [long]1 }; Refused = $false },
 @{ Manifest = '{"schema_version":"1"}' | ConvertFrom-Json; Refused = $true },
 @{ Manifest = '{"schema_version":2}' | ConvertFrom-Json; Refused = $true },
 @{ Manifest = '{"schema_version":1.0}' | ConvertFrom-Json; Refused = $true }
)
foreach ($case in $cases) {
 $manifest = $case.Manifest
 $refused = [bool](${schemaGuard[1]})
 if ($refused -ne $case.Refused) { throw "Schema guard disagrees on $($manifest | ConvertTo-Json -Compress)" }
}
Write-Output '[OK] literal builder paths and strict schema kind'
`
		);
		let ran = 0;
		for (const host of POWERSHELL_HOSTS) {
			const result = spawnSync(host, ['-NoProfile', '-NonInteractive', '-File', script], {
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				windowsHide: true
			});
			if (host === 'pwsh' && process.platform === 'win32' && result.error?.code === 'ENOENT')
				continue;
			ran += 1;
			assert.equal(
				result.status,
				0,
				`${host}: ${result.stderr || result.error?.message || result.stdout}`
			);
			assert.match(result.stdout, /\[OK\]/);
		}
		assert.ok(ran >= 1, 'the schema guard must run on at least one PowerShell host');
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

console.log('[OK] native builders treat paths and manifests literally.');
