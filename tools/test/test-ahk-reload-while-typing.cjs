// tools/test/test-ahk-reload-while-typing.cjs

/**
 * ==============================================================================
 * MODULE: Typing Through A Windows Reload
 * DESCRIPTION:
 * Reloads the real driver under Wine while another process presses a key every
 * few milliseconds. A key struck during the previous driver's exit used to wait
 * for the thread that ran it, and the exit for that key: presses were lost at each
 * reload, and on hosted Windows the next driver gave up and left none
 * (reload-leaves-no-driver, 2026-12-23).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'typing through a Windows reload';
const BENCHMARK = path.join(__dirname, '../dev/bench-ahk-reload.cjs');
const RELOADS = 3;
const TIMEOUT_MS = 240_000;
// Two to five presses were lost at each reload before the fix. One in the whole run
// is left to the instant between the last hotkey and its suspension.
const LOST_AT_MOST = 1;

const missing = wine.unavailable();
if (missing) {
	reportNotExecuted(LABEL, missing);
	process.exit(0);
}

const session = wine.openSession(1);
const { env } = session.desktops[0];
try {
	const run = spawnSync(process.execPath, [BENCHMARK, `--reloads=${RELOADS}`, '--wine'], {
		env: { ...env, ERGOPTI_AHK_EXE: session.ahk },
		encoding: 'utf8',
		timeout: TIMEOUT_MS
	});
	assert.equal(run.status, 0, `every reload must end with a driver:\n${run.stdout}${run.stderr}`);
	const reloads = run.stdout
		.trim()
		.split('\n')
		.map((line) => JSON.parse(line));
	assert.equal(reloads.length, RELOADS);
	const lost = reloads.reduce((sum, reload) => sum + reload.lost, 0);
	assert(lost <= LOST_AT_MOST, `${lost} presses came out nowhere:\n${run.stdout}`);
	assert(
		reloads.every((reload) => !reload.asked),
		`AutoHotkey asked whether to wait for the previous driver:\n${run.stdout}`
	);
	console.log(`[OK] ${LABEL}: ${RELOADS} reloads, ${lost} press(es) lost.`);
} finally {
	session.dispose();
}
