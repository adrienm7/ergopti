// tools/test/test-ahk-key-struck-in-a-tap.cjs

/**
 * ==============================================================================
 * MODULE: A Key Struck Again As Its Own Tap Types
 * DESCRIPTION:
 * Boots the real Windows driver under Wine, taps each tap-hold key, strikes it again
 * at the instant the driver types the tap, and requires that the driver takes that
 * press too: the key itself never reaches the system, and its hold is served.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey takes its keyboard hook out while it sends in its Input mode. Caps
 *    Lock struck in that instant went through as Caps Lock, and the capitals stayed
 *    locked, once in twenty presses given right after the tap.
 * 2. Nothing is left to chance: a keyboard hook of the test sees the key the tap types
 *    and strikes from inside that call, before AutoHotkey can set its own hook back.
 * 3. Every key has a double tap. Without one the driver waits for the release by the
 *    physical state of the key, which a key struck by a program never changes. Both
 *    ways type their tap with the same send.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { app } = require('../lib/product/identifiers.cjs');
const { interpreterPath } = require('../dev/ahk/bench-ahk-keystroke.cjs');
const { besideTheDriver } = require('./lib/ahk-live-driver.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'a tap-hold key struck again as its tap types';
const STRIKER = path.join(__dirname, '..', 'diagnostics', 'windows/strike-in-a-tap.ahk');
// A loaded machine boots the driver in minutes.
const LIFETIME_MS = 420_000;
const LEDGER = 'ERGOPTI_STRUCK_IN_A_TAP_LEDGER';

/** The keys: Windows' names of their scan code and virtual key, their hold and its own. */
const KEYS = [
	{ id: 'caps_lock', sc: 0x3a, vk: 0x14, hold: 'ctrl', held: 0x11 },
	{ id: 'left_alt', sc: 0x38, vk: 0x12, hold: 'ctrl', held: 0x11 },
	{ id: 'left_ctrl', sc: 0x1d, vk: 0x11, hold: 'shift', held: 0x10 }
];
const ROUNDS = 3;

const settings = () =>
	[
		'[_meta]\nschema_version = 1\n',
		...KEYS.map(({ id, hold }) =>
			[
				`[tap_hold.keys.${id}]`,
				'tap_action = "enter"',
				'tap_action_2 = "escape"',
				`hold_modifier = "${hold}"\n`
			].join('\n')
		)
	].join('\n');

/** The driver, ended by the striker. */
const driverScript = () => `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_StruckInATapEnd, 200)
SetTimer(() => ProcessClose(ProcessExist()), -${LIFETIME_MS})
#Include ${app.ahk}
_StruckInATapEnd() {
	if FileExist(EnvGet("${LEDGER}") . ".end")
		ExitApp()
}
`;

/** The script that strikes, told which keys. */
const strikerScript = () => `\uFEFF#Requires AutoHotkey v2.0+
LIFETIME_MS := ${LIFETIME_MS}, ROUNDS := ${ROUNDS}, Ledger := EnvGet("${LEDGER}")
STRUCK_KEYS := [${KEYS.map(({ id, sc, vk, held }) => `{Id: "${id}", Sc: ${sc}, Vk: ${vk}, Held: ${held}}`).join(', ')}]
#Include ${interpreterPath(STRIKER, true)}
`;

/** What the driver did with each press struck again. */
async function asked({ ahk, env: desktop }) {
	const report = await besideTheDriver({
		...{ ahk, desktop, ledger: LEDGER, driver: driverScript(), beside: strikerScript() },
		configure: (folder) => fs.writeFileSync(path.join(folder, 'tap_hold.toml'), settings()),
		explain: () => 'the striker wrote no report'
	});
	return report.map((line) => {
		const [id, ...answers] = line.trim().split(' ');
		const [tapped, passed, held, stillDown, stillHeld, capitals] = answers.map(Number);
		return { id, tapped, passed, held, stillDown, stillHeld, capitals };
	});
}

async function main() {
	const session = wine.openSession(1);
	let answers;
	try {
		answers = await asked({ ahk: session.ahk, env: session.desktops[0].env });
	} finally {
		session.dispose();
	}
	const served = { tapped: 1, passed: 0, held: 1, stillDown: 0, stillHeld: 0, capitals: 0 };
	assert.deepEqual(
		answers,
		KEYS.flatMap(({ id }) => Array.from({ length: ROUNDS }, () => ({ id, ...served })))
	);
	console.log(`[OK] ${LABEL}: ${answers.length} presses.`);
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error.message);
		process.exitCode = 1;
	});
