// tools/test/mutation/tools/maintainer-live/checks-config-rows.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Rows That Change The Configuration
 * DESCRIPTION:
 * The delay, scope and private-browsing checks against a scripted driver that
 * writes its configuration as the rows are clicked.
 * ==============================================================================
 */

import test from 'node:test';

import configKeys from '../../../../lib/_generated/config_keys.cjs';
import { assertPass, assertVerdict } from './lib/expect.cjs';

const { KEY } = configKeys;
const CONFIG = 'autohotkey/config.toml';
const LIVE = { pid: 100, reloaded: false };

/** A TOML file holding the given dotted keys. */
const toml = (entries) =>
	Object.entries(entries)
		.map(
			([key, value]) =>
				`${key
					.split('.')
					.map((part) => `"${part}"`)
					.join('.')} = ${value}\n`
		)
		.join('');

const DELAY_ROW = (ms) => `Tap-Holds > Escape > Tap delay: ${ms} ms`;
function delayWorld(o = {}) {
	const shown = o.shown ?? '200';
	const wanted = shown === '333' ? '444' : '333';
	const rows = o.rows ?? [
		`Tap-Holds > Escape > Tap delay: global (${shown} ms)`,
		DELAY_ROW(wanted),
		DELAY_ROW(wanted)
	];
	return {
		script: {
			run: { rows: [...rows], answer_inputbox: o.box ?? `shown=1 initial=${shown}` },
			quiesce: () => ({ pid: 100, reloaded: Boolean(o.reloaded) }),
			errors: o.errors
		}
	};
}
const delayPass = (shown, saved) =>
	`opened with ${shown}, saved ${saved} ms; the row shows it at once and after a new start`;

test('tap-delay-row passes when the delay shows at once and after a new start', async () => {
	await assertPass('tap-delay-row', delayWorld(), delayPass(200, 333));
});

test('tap-delay-row answers another value when the row already shows 333', async () => {
	await assertVerdict('tap-delay-row', delayWorld({ shown: '333' }), 'PASS', delayPass(333, 444));
});

for (const [name, o, detail] of [
	['no delay row', { rows: ['nothing'] }, 'the Escape key shows no delay row: nothing'],
	[
		'a box opening elsewhere',
		{ box: 'initial=50' },
		'the input box opened with "50", the row showed 200 ms'
	],
	['a restart', { reloaded: true }, 'OK restarted the driver, the delay applies live'],
	[
		'a stale row',
		{ rows: [DELAY_ROW(200), DELAY_ROW(200)] },
		`after OK the row reads: ${DELAY_ROW(200)}`
	],
	[
		'a lost delay',
		{ rows: [DELAY_ROW(200), DELAY_ROW(333), DELAY_ROW(200)] },
		`after a new start the row reads: ${DELAY_ROW(200)}`
	],
	['an error', { errors: ['[ERROR] d'] }, 'the log holds an error: [ERROR] d']
])
	test(`tap-delay-row fails on ${name}`, async () => {
		await assertVerdict('tap-delay-row', delayWorld(o), 'FAIL', detail);
	});

const RECOMMENDED = {
	'shortcuts.keyboard.meta_a': 1,
	'shortcuts.keyboard.meta_b': 1,
	'shortcuts.keyboard.meta_c': 1,
	'shortcuts.keyboard.primary_u': 1
};
const without = (...keys) =>
	Object.fromEntries(Object.entries(RECOMMENDED).filter(([key]) => !keys.includes(key)));

/**
 * The Win group world: each click writes the configuration it should.
 * @param {object} [o] Configurations the three clicks write instead.
 */
function groupWorld(o = {}) {
	const written = [
		o.recommended ?? RECOMMENDED,
		o.cleared ?? without('shortcuts.keyboard.meta_a'),
		o.restored ?? RECOMMENDED
	];
	let click = 0;
	return {
		script: {
			run: {
				rows: 'Shortcuts > Enable shortcuts  [checked]',
				click: (args, session) => session.write(CONFIG, toml(written[click++]))
			},
			errors: o.errors
		}
	};
}

test('keyboard-group-scope passes when Clear and Restore stay inside the Win group', async () => {
	await assertPass(
		'keyboard-group-scope',
		groupWorld(),
		'Win group cleared (1 keys) and restored; Ctrl, Ctrl+Shift and the rest untouched'
	);
});

test('keyboard-group-scope accepts a second keyboard table of the same group', async () => {
	await assertVerdict(
		'keyboard-group-scope',
		groupWorld({ cleared: { ...RECOMMENDED, 'shortcuts.keyboard_extra.meta_a': 2 } }),
		'PASS',
		'Win group cleared (1 keys) and restored; Ctrl, Ctrl+Shift and the rest untouched'
	);
});

test('keyboard-group-scope does not judge a preset without three Win slots', async () => {
	await assertVerdict(
		'keyboard-group-scope',
		groupWorld({
			recommended: {
				'shortcuts.keyboard.meta_a': 1,
				'shortcuts.keyboard.meta_b': 1,
				'x.shortcuts.keyboard.meta_c': 1
			}
		}),
		'NOT EXECUTED',
		'the recommended preset set 2 Win slots'
	);
});

for (const [name, o, detail] of [
	[
		'a Clear that changes nothing',
		{ cleared: RECOMMENDED },
		'Clear all in the Win group changed nothing'
	],
	[
		'a Clear outside its group',
		{ cleared: without('shortcuts.keyboard.meta_a', 'shortcuts.keyboard.primary_u') },
		'Clear all outside its group: shortcuts.keyboard.primary_u'
	],
	[
		'a key merely ending like a group key',
		{ cleared: { ...RECOMMENDED, 'other.shortcuts.keyboard.meta_a': 1 } },
		'Clear all outside its group: other.shortcuts.keyboard.meta_a'
	],
	[
		'a Restore that leaves keys off',
		{ restored: without('shortcuts.keyboard.meta_a', 'shortcuts.keyboard.meta_b') },
		'Restore did not return to the recommended values: shortcuts.keyboard.meta_a, shortcuts.keyboard.meta_b'
	],
	['an error', { errors: ['[ERROR] g'] }, 'the log holds an error: [ERROR] g']
])
	test(`keyboard-group-scope fails on ${name}`, async () => {
		await assertVerdict('keyboard-group-scope', groupWorld(o), 'FAIL', detail);
	});

const FILTER = KEY.METRICS_PRIVATE_FILTER_ENABLED;
const off = toml({ [FILTER]: false });
const on = toml({ [FILTER]: true });
const RETAINED = 'Menu selection retained until input initialization completes';

/** The click made while the second boot starts. */
function startupWorld(o = {}) {
	return {
		script: {
			clickReport: o.report ?? ['clicked\tIgnore private browsing'],
			files: { [CONFIG]: o.config ?? off },
			run: { dialogs: o.dialogs ?? 'dialogs=' },
			quiesce: (pid) => ({ pid, reloaded: false }),
			errors: o.errors,
			logs: [RETAINED]
		}
	};
}

test('private-browsing-click-during-startup passes on one toggle without a dialog', async () => {
	await assertPass(
		'private-browsing-click-during-startup',
		startupWorld(),
		'clicked before input readiness (retained 1x), toggled once (reload: false), no dialog, no error'
	);
});

for (const [name, o, detail] of [
	['no click report', { report: [] }, 'the click made during startup was not delivered: '],
	[
		'two reports',
		{ report: ['clicked\ta', 'clicked\tb'] },
		'the click made during startup was not delivered: clicked\ta | clicked\tb'
	],
	[
		'a failed click',
		{ report: ['failed\tno row'] },
		'the click made during startup was not delivered: failed\tno row'
	],
	['a filter still on', { config: on }, 'the filter reads true after one click, false expected'],
	['a dialog', { dialogs: 'dialogs=E' }, 'a dialog is on screen: dialogs=E'],
	['an error', { errors: ['[ERROR] s'] }, 'the log holds an error: [ERROR] s']
])
	test(`private-browsing-click-during-startup fails on ${name}`, async () => {
		await assertVerdict('private-browsing-click-during-startup', startupWorld(o), 'FAIL', detail);
	});

const DEFERRED = 'Menu command deferred: a configuration write is in progress';

/** The click made while a configuration write holds its lease. */
function writeWorld(o = {}) {
	const dialogs = [...(o.dialogs ?? ['dialogs=', 'dialogs='])];
	return {
		script: {
			files: { [CONFIG]: on },
			run: {
				dialogs: () => dialogs.shift(),
				click: (args, session) => o.early && session.write(CONFIG, off),
				lease_release: (args, session) => session.write(CONFIG, o.after ?? off)
			},
			quiesce: (pid) => ({ pid, reloaded: false }),
			errors: o.errors,
			logs: o.logs ?? [DEFERRED]
		}
	};
}

test('private-browsing-click-during-write passes when the click waits for the write', async () => {
	await assertPass(
		'private-browsing-click-during-write',
		writeWorld(),
		'deferred behind the write, applied once after it (reload: false), no dialog, no error'
	);
});

for (const [name, o, detail] of [
	[
		'a click applied under the lease',
		{ early: true },
		'the click was applied while the configuration write still held its lease'
	],
	[
		'an error window',
		{ dialogs: ['dialogs=E'] },
		'an error window opened while the write was in progress'
	],
	['a click lost', { after: on }, 'after the write ended the filter reads true, false expected'],
	['no deferral log', { logs: [] }, 'the click was not logged as deferred'],
	['an error', { errors: ['[ERROR] w'] }, 'the log holds an error: [ERROR] w']
])
	test(`private-browsing-click-during-write fails on ${name}`, async () => {
		await assertVerdict('private-browsing-click-during-write', writeWorld(o), 'FAIL', detail);
	});

const FILTERS = [FILTER, KEY.METRICS_SECURE_FILTER_ENABLED, KEY.METRICS_SYSTEM_AUTH_FILTER_ENABLED];
const allOff = (...still) =>
	toml(Object.fromEntries(FILTERS.map((key) => [key, still.includes(key)])));
const HANDED = '2 menu command(s) handed to the reload successor';
const REPLAYED = 'command from before the reload replays';

/** Three toggles and a Reload clicked before readiness. */
function replayWorld(o = {}) {
	return {
		script: {
			clickReport: o.report ?? ['clicked\ta', 'clicked\tb', 'clicked\tc', 'clicked\td'],
			files: { [CONFIG]: o.config ?? allOff() },
			run: { dialogs: o.dialogs ?? 'dialogs=' },
			quiesce: (pid) => ({ pid, reloaded: o.reloaded ?? true }),
			errors: o.errors,
			drivers: o.drivers,
			logs: [HANDED, REPLAYED, REPLAYED]
		}
	};
}
const replayPass = (one) =>
	`three toggles clicked before readiness with a Reload: all applied after the reload (handed 1 line(s), replayed 2); one driver: ${one}`;

test('menu-click-replay passes when the successor applies every toggle', async () => {
	await assertPass('menu-click-replay', replayWorld(), replayPass(true));
	await assertVerdict('menu-click-replay', replayWorld({ drivers: 2 }), 'PASS', replayPass(false));
});

for (const [name, o, detail] of [
	[
		'three reports',
		{ report: ['clicked\ta', 'clicked\tb', 'clicked\tc'] },
		'not every startup click was delivered: clicked\ta | clicked\tb | clicked\tc'
	],
	[
		'a failed click',
		{ report: ['clicked\ta', 'failed\tb', 'clicked\tc', 'clicked\td'] },
		'not every startup click was delivered: clicked\ta | failed\tb | clicked\tc | clicked\td'
	],
	['no reload', { reloaded: false }, 'the startup Reload click did not reload the driver'],
	['a dialog', { dialogs: 'dialogs=E' }, 'a dialog is on screen: dialogs=E'],
	['an error', { errors: ['[ERROR] r'] }, 'the log holds an error: [ERROR] r'],
	[
		'toggles lost',
		{ config: allOff(FILTERS[1], FILTERS[2]) },
		`${FILTERS[1]}, ${FILTERS[2]} not applied by the successor (handed: 1, replayed: 2)`
	]
])
	test(`menu-click-replay fails on ${name}`, async () => {
		await assertVerdict('menu-click-replay', replayWorld(o), 'FAIL', detail);
	});
