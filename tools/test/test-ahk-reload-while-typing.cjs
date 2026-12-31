// tools/test/test-ahk-reload-while-typing.cjs

/**
 * ==============================================================================
 * MODULE: Typing Through A Windows Reload
 * DESCRIPTION:
 * Reloads the real driver under Wine while another process presses a key every
 * few milliseconds, and counts the presses that came out nowhere.
 *
 * FEATURES & RATIONALE:
 * 1. A press the hook takes during the exit starts a hotkey on a thread that ends.
 *    Two to five were lost at each reload (2026-12-23), then one at each reload whose
 *    exit was slow: a fast machine hid it, and a loaded one lost two.
 * 2. The second run therefore holds the exit back where it asks its gates. The driver
 *    that kept its hook there loses a press at every reload of that run.
 * 3. The third run makes each key slow to serve, as a loaded PC does: the successor's
 *    request then interrupts the hotkey of a press, which an exit accepted at once
 *    would end. One reload in three lost it (2026-12-24).
 * 4. The fourth run gives the driver an object that never lets go. A driver had logged
 *    its last line and then stayed for good while AutoHotkey freed the script's objects;
 *    the successor asked the user whether to wait (real Windows, 2026-12-30).
 * 5. The fifth run holds the launch call until the successor has asked, as a loaded PC
 *    can. The request, which is never repeated, was refused: no reload came, and
 *    AutoHotkey asked the user whether to wait (2026-12-31).
 * 6. Wine has no WebView2, so the crash that once left no driver is not covered here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { runReloads } = require('../dev/ahk/bench-ahk-reload.cjs');
const { SLOW_KEY_MS, lostPresses, slowKeys } = require('../dev/ahk/ahk-reload-trace.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'typing through a Windows reload';
const RELOADS = 3;
const EVERY_MS = 120;
// The first gate of the exit, and more than a loaded PC takes to pass them all.
const LIFECYCLE = 'core/lifecycle/engine/lifecycle.ahk';
const FIRST_GATE = '\t\tLeftHoldReleased := false\n';
const SLOW_GATES_MS = 600;
const EXIT = 'Ergopti_OnShutdown(reason, code) {\n';
const LAUNCHER = 'core/lifecycle/engine/reload/successor.ahk';
const LAUNCHED = '\tRun(Target, WorkingDir, Options, &ProcessId)\n';
const MEASURES_AT_MOST = 3;
// The request falls between two keys now and then.
const SLOW_KEY_RELOADS = 6;

/**
 * Adds code after a line that a private copy of the driver holds once.
 * @param {string} windows
 * @param {string} name The source file.
 * @param {string} anchor
 * @param {string} added
 */
function addAfter(windows, name, anchor, added) {
	const file = path.join(windows, name);
	const source = fs.readFileSync(file, 'utf8');
	assert.equal(source.split(anchor).length, 2, `${name} must hold ${anchor.trim()} once`);
	fs.writeFileSync(
		file,
		source.replace(anchor, () => anchor + added)
	);
}

/**
 * Makes the exit of a private copy of the driver slow, before its first gate.
 * @param {string} windows
 */
function slowGates(windows) {
	addAfter(windows, LIFECYCLE, FIRST_GATE, `\t\tDllCall("Sleep", "UInt", ${SLOW_GATES_MS})\n`);
}

/**
 * Holds the launch call of a private copy of the driver until its successor has asked.
 * @param {string} windows
 */
function heldLaunch(windows) {
	addAfter(windows, LIFECYCLE, EXIT, '\t\tLaunchHeld.Asked := true\n');
	addAfter(windows, LAUNCHER, LAUNCHED, '\twhile !LaunchHeld.Asked\n\t\tSleep(20)\n');
	fs.appendFileSync(
		path.join(windows, LIFECYCLE),
		'\nclass LaunchHeld {\n\tstatic Asked := false\n}\n'
	);
}

/**
 * Gives a private copy of the driver an object whose release never ends.
 * @param {string} windows
 */
function heldObject(windows) {
	fs.appendFileSync(
		path.join(windows, LIFECYCLE),
		'\nclass NeverLetsGo {\n\t__Delete() {\n\t\tloop\n\t\t\tDllCall("Sleep", "UInt", 50)\n\t}\n}\n' +
			'global _NeverLetsGo := NeverLetsGo()\n'
	);
}

/**
 * Measures until a run can be judged: a window that takes the focus also takes presses,
 * so its count proves nothing. A run that can be judged is never measured again.
 * @param {object} options As runReloads takes them.
 * @param {(windows: string) => void} [alter]
 * @returns {Promise<{gaps: object[], typed: string, served: boolean}>} The last run.
 */
async function measure(options, alter) {
	let run;
	for (let attempt = 1; attempt <= MEASURES_AT_MOST; attempt += 1) {
		run = await runReloads(options, alter);
		if (run.gaps.every((gap) => gap.unfocused === 0 && !gap.asked)) return run;
		console.log(
			`Measure ${attempt} proves nothing, a window took the focus: ${JSON.stringify(run.gaps)}`
		);
	}
	return run;
}

async function main() {
	const session = wine.openSession(1);
	Object.assign(process.env, session.desktops[0].env, { ERGOPTI_AHK_EXE: session.ahk });
	try {
		for (const [exit, alter, reloads = RELOADS] of [
			['as shipped', undefined],
			[`held back ${SLOW_GATES_MS} ms`, slowGates],
			[`with keys served in ${SLOW_KEY_MS} ms`, slowKeys, SLOW_KEY_RELOADS],
			['with an object that never lets go', heldObject],
			['asked for before the launch returned', heldLaunch]
		]) {
			const { gaps, typed, served } = await measure(
				{ reloads, every: EVERY_MS, prepared: false, wine: true },
				alter
			);
			const report = gaps.map((gap) => JSON.stringify(gap)).join('\n');
			assert(
				gaps.every((gap) => gap.unfocused === 0),
				`another window took the focus, so the count of lost presses proves nothing:\n${report}`
			);
			const lost = lostPresses(typed).length;
			assert.equal(lost, 0, `exit ${exit}: ${lost} presses came out nowhere:\n${report}`);
			assert(
				gaps.every((gap) => !gap.asked),
				`AutoHotkey asked whether to wait for the previous driver:\n${report}`
			);
			assert(served, 'the last driver must serve the keys');
			console.log(`[OK] ${LABEL}, exit ${exit}: ${reloads} reloads, ${lost} press(es) lost.`);
		}
	} finally {
		session.dispose();
	}
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
