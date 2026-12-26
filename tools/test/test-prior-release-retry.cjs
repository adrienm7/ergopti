// tools/test/test-prior-release-retry.cjs

/**
 * ==============================================================================
 * MODULE: The Retry Of The Prior Release's Start
 * DESCRIPTION:
 * The compiled upgrade check starts the published prior release, which refuses to
 * end when a log line came in between its last write and its exit. That program can
 * no longer change, so the runner starts it again for that refusal, and for no other.
 *
 * FEATURES & RATIONALE:
 * 1. The runner's own loop runs here, cut out of the script, in the real PowerShell:
 *    only the start of the release is replaced.
 * 2. A retry too many would hide a broken release, so each other failure must stay
 *    one, at its first start.
 * 3. The second start gets a new profile: the first may have written half of one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const RUNNER = path.join(__dirname, 'run-compiled-save-upgrade.ps1');
const FIRST = '    $priorLoggerRefusal = ';
const AFTER = '    $priorLogs = @(Read-StartupLogs)';
const REFUSAL = 'startup-smoke-logger-refusal: phase=pending_debt lines=1';

/**
 * The loop that starts the prior release, as the runner holds it.
 * @returns {string}
 */
function retryLoop() {
	const source = fs.readFileSync(RUNNER, 'utf8').replaceAll('\r\n', '\n');
	for (const mark of [FIRST, AFTER])
		assert.equal(source.split(mark).length, 2, `the runner must hold « ${mark.trim()} » once`);
	return source.slice(source.indexOf(FIRST), source.indexOf(AFTER));
}

/**
 * Runs the loop over a release that ends each start as told.
 * @param {{said: string, cleaned?: boolean}[]} failures What each failing start leaves:
 *   its output, and whether its processes were cleaned up. The next start succeeds.
 * @returns {{starts: number, stale: number, native: string|null, error: string}} `stale`
 *   counts the starts that found the profile of the one before.
 */
function run(failures) {
	const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-prior-retry-'));
	try {
		const script = path.join(sandbox, 'loop.ps1');
		fs.writeFileSync(path.join(sandbox, 'failures.json'), JSON.stringify({ failures }));
		fs.writeFileSync(
			script,
			`$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$sandbox = '${sandbox}'
$profileRoot = Join-Path $sandbox 'profile'
$localAppData = Join-Path $sandbox 'local'
$configDir = Join-Path $profileRoot 'config'
$configFile = Join-Path $configDir 'config.toml'
$priorExe = 'prior.exe'
$state = @{ cleanup_acknowledged = $true }
$failures = @((Get-Content -LiteralPath (Join-Path $sandbox 'failures.json') -Raw | ConvertFrom-Json).failures)
$seen = @{ starts = 0; stale = 0 }
function Invoke-OwnedBoot([string]$Executable, [string]$Name) {
    $seen.starts++
    $left = Join-Path $localAppData 'half-written'
    if (Test-Path -LiteralPath $left) { $seen.stale++ }
    if (!(Test-Path -LiteralPath $configFile)) { throw 'the start has no configuration' }
    if ($seen.starts -gt $failures.Count) { return "$Executable $Name" }
    $failure = $failures[$seen.starts - 1]
    [IO.File]::WriteAllText($left, '')
    [IO.File]::WriteAllText((Join-Path $sandbox "$Name.stdout.txt"), $failure.said)
    $state.cleanup_acknowledged = $failure.cleaned
    throw "start $($seen.starts) failed"
}
$priorNative = $null
$failed = ''
try {
${retryLoop()}
} catch { $failed = $_.Exception.Message }
[IO.File]::WriteAllText((Join-Path $sandbox 'result.json'), (@{ starts = $seen.starts; stale = $seen.stale;
    native = $priorNative; error = $failed } | ConvertTo-Json))
`.replaceAll('$PSScriptRoot', `'${__dirname}'`)
		);
		const child = spawnSync('pwsh', ['-NoProfile', '-NonInteractive', '-File', script], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.ifError(child.error);
		assert.equal(child.status, 0, child.stdout + child.stderr);
		return JSON.parse(fs.readFileSync(path.join(sandbox, 'result.json'), 'utf8'));
	} finally {
		fs.rmSync(sandbox, { recursive: true, force: true });
	}
}

const refused = { said: `boot\n${REFUSAL}\n`, cleaned: true };
const STARTED = 'prior.exe prior';

assert.deepEqual(run([]), { starts: 1, stale: 0, native: STARTED, error: '' });
assert.deepEqual(
	run([refused, refused]),
	{ starts: 3, stale: 0, native: STARTED, error: '' },
	'the log refusal starts the release again, each time from a new profile'
);
assert.deepEqual(
	run([refused, refused, refused]),
	{ starts: 3, stale: 0, native: null, error: 'start 3 failed' },
	'three refusals are a failure'
);
for (const [what, failure] of [
	['another failure', { said: 'a crash', cleaned: true }],
	[
		'another refusal of the logger',
		{ said: REFUSAL.replace('pending_debt', 'closed'), cleaned: true }
	],
	['a start whose processes may still run', { ...refused, cleaned: false }]
])
	assert.deepEqual(
		run([failure]),
		{ starts: 1, stale: 0, native: null, error: 'start 1 failed' },
		`${what} is never started again`
	);
console.log(
	'[OK] the prior release starts again for its own log refusal only, from a new profile.'
);
