// tools/test/support/ahk-timing-runtime.cjs

/**
 * Exercise real runner timings, including the throwing-callback path.
 * The child has no driver includes or input hooks and intentionally exits 1.
 */
'use strict';

const { abs: repoAbs } = require('#paths');
const { HANG_BOUND_MS } = require('../lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { validateAhkSuiteManifest } = require('../validate-ahk-suite-manifest.cjs');

module.exports = function checkNativeTimings(runtimePath) {
	if (process.platform !== 'win32') return;
	const ahk =
		runtimePath === undefined
			? [
					'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe',
					'C:/Program Files/AutoHotkey/v2/AutoHotkey.exe',
					'C:/Program Files (x86)/AutoHotkey/v2/AutoHotkey.exe'
				].find((candidate) => fs.existsSync(candidate))
			: runtimePath;
	assert.ok(
		ahk && fs.existsSync(ahk),
		'native timing verification requires the actual AutoHotkey v2 binary on Windows'
	);
	const fixture = repoAbs('ergoptia.windows', 'tests/fixtures/framework_timings_fixture.ahk');
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-timings-'));
	try {
		// The framework clears a sibling results file at startup. Keep even that
		// legacy side effect inside the exclusive fixture directory, not the checkout.
		const fixtureDirectory = path.join(temporary, 'fixtures');
		fs.mkdirSync(fixtureDirectory);
		const privateFixture = path.join(fixtureDirectory, path.basename(fixture));
		fs.copyFileSync(fixture, privateFixture);
		fs.copyFileSync(
			path.resolve(path.dirname(fixture), '../test_framework.ahk'),
			path.join(temporary, 'test_framework.ahk')
		);
		const resultsFile = path.join(temporary, 'results.txt');
		const result = spawnSync(ahk, ['/ErrorStdOut', privateFixture], {
			windowsHide: true,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: {
				...process.env,
				TEMP: temporary,
				TMP: temporary,
				ERGOPTI_AHK_RESULTS_FILE: resultsFile
			}
		});
		assert.ifError(result.error);
		assert.equal(
			result.status,
			1,
			`the deliberate callback failure must be reported: ${result.stdout}\n${result.stderr}`
		);
		assert.match(result.stdout, /# 4 passed, 3 failed\./);
		assert.match(
			result.stdout,
			/not ok 4 - isolation fixture throwing Critical.*intentional Critical fixture failure/
		);
		assert.match(result.stdout, /^ok 5 - isolation fixture timer after exception\r?$/m);
		assert.match(
			result.stdout,
			/not ok 6 - isolation fixture returned Critical.*Test LEAKED Critical/
		);
		assert.match(result.stdout, /^ok 7 - isolation fixture timer after return\r?$/m);
		const durations = [...result.stdout.matchAll(/^# duration_ms (\d+) (\d+(?:\.\d+)?)\r?$/gm)].map(
			(match) => ({ index: Number(match[1]), ms: Number(match[2]) })
		);
		assert.deepEqual(
			durations.map((row) => row.index),
			[1, 2, 3, 4, 5, 6, 7],
			'every completed callback, including a failure, must emit its measured duration'
		);
		assert.ok(durations.every((row) => Number.isFinite(row.ms) && row.ms >= 0));
		assert.ok(durations[1].ms >= 50, 'the 80 ms sleep must be included in the measured callback');
		assert.ok(durations[2].ms >= 20, 'the throwing callback must retain its time before failure');
		const manifest = validateAhkSuiteManifest(fs.readFileSync(resultsFile, 'utf8'));
		assert.equal(manifest.complete, true, manifest.errors.join('\n'));
		assert.equal(manifest.timed_count, 7);
		assert.equal(manifest.failed, 3);
		assert.deepEqual(
			manifest.executed.map((row) => row.duration_ms),
			durations.map((row) => row.ms),
			'canonical TAP and stdout must carry the same native measurements'
		);
	} finally {
		fs.rmSync(temporary, { recursive: true, force: true });
	}
};
