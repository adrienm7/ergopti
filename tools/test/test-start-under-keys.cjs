// tools/test/test-start-under-keys.cjs

/**
 * ==============================================================================
 * MODULE: Keys Struck While A Driver Starts
 * DESCRIPTION:
 * Starts the real Windows driver under Wine while keys are struck during the whole
 * start, and requires each start to end with a driver that lives, serves a hotkey, a
 * tap-hold and its own clock, and leaves no key down.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey reads the keys of the hotkeys written with `::` before it can judge
 *    their `#HotIf`: a key struck in between made it read a null address. Windows
 *    ends such a program, and Wine left a driver that ended at the end of its boot.
 * 2. The driver is only a command line here (start-under-keys.cjs): whatever engine
 *    replaces it takes the same test.
 * 3. The odds are part of the test. A fault as frequent as this one was may be missed
 *    by so many starts with less than the odds below.
 * 4. The instrument is tried first on two small programs with the same hotkeys:
 *    written they must kill it, or a green run would prove nothing, and created by the
 *    script they must not. On a loaded machine the fault is rarer: the first program is
 *    started again, by whole rounds, until the instrument has seen it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { app } = require('../lib/product/identifiers.cjs');
const { createDriver } = require('../dev/ahk/bench-ahk-reload.cjs');
const { interpreterPath, removeStart } = require('../dev/ahk/bench-ahk-keystroke.cjs');
const {
	PROBES,
	faultsOf,
	oddsOfMissing,
	startUnderKeys
} = require('../diagnostics/windows/start-under-keys.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('./lib/ahk-startup-fixture.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'keys struck while a driver starts';
const DRIVERS = 2;
const STARTS_EACH = 8;
// Every answer is asked at some starts; the others end once the keys are served.
const PROBE_EVERY = 4;
// Before the cure 18 starts of the driver went wrong of 24, and 10 of the small program of 40.
const DRIVER_RATE = 0.5;
const SMALL_RATE = 0.2;
const SMALL_STARTS = 32;
const SMALL_ROUNDS = 4;
const ACCEPTED_ODDS = 0.001;
const TRAY_ICON = '\n\t\tA_IconHidden := false';

// CapsLock waits for a second tap, so its lone tap needs the driver's own clock.
const TAP_HOLD = `[_meta]
schema_version = 1

[tap_hold.keys.caps_lock]
tap_action = "backspace"
tap_action_2 = "escape"
hold_modifier = "ctrl"
`;

// As many hotkeys as a keyboard driver has: a program of one hotkey is ready too fast.
const MODIFIERS = ['', '+', '^', '!', '#', '+^', '+!', '^!', '#+', '#^', '#!'];
const OTHER_KEYS = [...'ertyuiopdfghjklxc'];
const OTHERS = OTHER_KEYS.flatMap((key) => MODIFIERS.map((modifier) => `${modifier}${key}`));
// As the driver does. AutoHotkey asks whether to go on, and serves nothing meanwhile, once
// it receives more hotkeys in two seconds than the limit; its own way of sending takes its
// keyboard hook out for each send, and may not get it back on a loaded machine.
const AS_THE_DRIVER = 'A_MaxHotkeysPerInterval := 100000\nSendMode("Event")';
const WRITTEN = `#Requires AutoHotkey v2.0
Persistent
${AS_THE_DRIVER}
Yes() => true
#HotIf Yes()
${PROBES.hotkey.key}::SendText("i")
${OTHERS.map((name) => `${name}::return`).join('\n')}
`;
const FROM_SCRIPT = `#Requires AutoHotkey v2.0
Persistent
${AS_THE_DRIVER}
Suspend(true)
HotIf((*) => true)
Hotkey("${PROBES.hotkey.key}", (*) => SendText("i"))
for Name in ${JSON.stringify(OTHERS)}
	Hotkey(Name, (*) => 0)
Suspend(false)
`;

const commandOf = (ahk, script) =>
	`"${interpreterPath(ahk, true)}" /ErrorStdOut "${interpreterPath(script, true)}"`;

/** Starts the real driver, in a configuration of its own. */
async function driverStarts({ ahk, env }) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-start-keys-'));
	const { code: tree, fixture } = createDriver(scratch, { wine: true });
	try {
		removeStart(tree.windows, TRAY_ICON);
		fs.writeFileSync(path.join(fixture, 'config', 'autohotkey', 'tap_hold.toml'), TAP_HOLD);
		return await startUnderKeys({
			command: commandOf(ahk, path.join(tree.windows, app.ahk)),
			folder: interpreterPath(tree.windows, true),
			...{ ahk, env, probes: PROBES, wine: true, starts: STARTS_EACH, probeEvery: PROBE_EVERY },
			variables: { LOCALAPPDATA: interpreterPath(fixture, true) }
		});
	} finally {
		tree.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

/** Starts a small program. */
async function smallStarts({ ahk, env }, source) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-start-keys-'));
	try {
		const script = path.join(scratch, 'small.ahk');
		fs.writeFileSync(script, source);
		return await startUnderKeys({
			...{ command: commandOf(ahk, script), folder: interpreterPath(scratch, true) },
			...{ ahk, env, probes: PROBES, wine: true, starts: SMALL_STARTS },
			// It has no tap-hold to ask for.
			probeEvery: SMALL_STARTS + 1
		});
	} finally {
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

/** The rounds of the program that must die, up to the first one in which it did. */
async function untilSeen(on) {
	for (let round = 1; round <= SMALL_ROUNDS; round += 1)
		if ((await smallStarts(on, WRITTEN)).some(({ crashed }) => crashed)) return round;
	return null;
}

/** The starts that went wrong, each with why. */
const wrong = (starts) =>
	starts.flatMap((start, index) => {
		const faults = faultsOf(start);
		return faults.length > 0 ? [`start ${index + 1}: ${faults.join('; ')}`] : [];
	});

async function main() {
	const odds = oddsOfMissing(DRIVER_RATE, DRIVERS * STARTS_EACH);
	const smallOdds = oddsOfMissing(SMALL_RATE, SMALL_STARTS);
	for (const miss of [odds, smallOdds])
		assert(miss < ACCEPTED_ODDS, `so few starts miss the fault with odds ${miss}`);
	const session = wine.openSession(DRIVERS + 2);
	let results;
	try {
		const on = session.desktops.map(({ env }) => ({ ahk: session.ahk, env }));
		results = await Promise.all([
			untilSeen(on[DRIVERS]),
			smallStarts(on[DRIVERS + 1], FROM_SCRIPT),
			...on.slice(0, DRIVERS).map(driverStarts)
		]);
	} finally {
		session.dispose();
	}
	const [seen, ...others] = results;
	assert(seen, `the instrument missed the fault in ${SMALL_ROUNDS * SMALL_STARTS} starts`);
	const [fromScript, ...drivers] = others.map(wrong);
	assert.deepEqual(fromScript, [], 'a hotkey created by the script must start');
	const faults = drivers.flat();
	assert(
		faults.length === 0,
		`${faults.length} of ${DRIVERS * STARTS_EACH} starts went wrong:\n  ${faults.join('\n  ')}`
	);
	console.log(
		`[OK] ${LABEL}: ${DRIVERS * STARTS_EACH} starts (odds of a miss: ${odds.toExponential(1)}).`
	);
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error.message);
		process.exitCode = 1;
	});
