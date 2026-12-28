// tools/test/mutation/tools/maintainer-live/checks-tray.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Tray Switches
 * DESCRIPTION:
 * Each switch must act at the next key with the same driver running: a scripted
 * screen passes, and every moment that types something else is named.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

/**
 * A driver whose edit control holds the next of `typed` at each read.
 * @param {string[]} typed What the screen holds, one per moment.
 * @param {object} [o] quiesce, errors, logs, skip, rows, click.
 */
function screen(typed, o = {}) {
	const values = typed.map((value) => `value=${value}`);
	return {
		skip: o.skip,
		script: {
			errors: o.errors,
			quiesce: o.quiesce ?? ((pid) => ({ pid, reloaded: false })),
			run: {
				rows: o.rows ?? 'Hotstrings > Enable hotstrings  [checked]',
				edit_value: values,
				click_confirming: o.click
			}
		}
	};
}

const SWITCHES = {
	'hotstring-switches-live': [
		['at the start', 'ASA '],
		['the master off', 'asa '],
		['the master on', 'ASA '],
		['the section off', 'asa '],
		['the section on', 'ASA '],
		['the Space off', 'asa '],
		['the Space off, a comma', 'ASA,'],
		['after Clear all', 'asa,'],
		['after Restore', 'ASA ']
	],
	'shortcuts-live': [
		['at the start', 'WORD'],
		['the category off', 'word'],
		['the category on', 'WORD'],
		['after Clear all', 'word']
	]
};

for (const [id, moments] of Object.entries(SWITCHES)) {
	const good = moments.map(([, value]) => value);
	const seen = moments.map(([moment, value]) => `${moment}: "${value}"`).join('; ');

	test(`${id} passes when each switch acts at the next key`, async () => {
		await assertPass(id, screen(good), seen);
	});

	test(`${id} names each moment that types something else`, async () => {
		await assertVerdict(
			id,
			screen(good.map(() => 'zz')),
			'FAIL',
			moments.map(([moment, value]) => `${moment}: typed "zz", "${value}" expected`).join('; ')
		);
	});
}

test('a switch that restarts the driver is named at each click', async () => {
	let pid = 100;
	const { verdict, lines } = await runCheck(
		'shortcuts-live',
		screen(
			SWITCHES['shortcuts-live'].map(([, value]) => value),
			{ quiesce: () => ({ pid: ++pid, reloaded: pid > 101 }) }
		)
	);
	assert.equal(
		verdict.detail,
		['the category off', 'the category on', 'Clear all']
			.map((label) => `${label} restarted the driver`)
			.join('; ')
	);
	assert.deepEqual(
		lines.filter((line) => line.includes('quiesce')).map((line) => line.split(' ')[2]),
		['100', '101', '102', '103']
	);
});

test('an error the driver logged fails a check that typed well', async () => {
	await assertVerdict(
		'shortcuts-live',
		screen(
			SWITCHES['shortcuts-live'].map(([, value]) => value),
			{ errors: ['[ERROR] k', 'x'] }
		),
		'FAIL',
		'the log holds an error: [ERROR] k'
	);
});

test('a check that types real keys is not executed beside another driver', async () => {
	for (const id of ['hotstring-switches-live', 'logs-export']) {
		const { verdict, lines } = await runCheck(id, { skip: 'busy' });
		assert.deepEqual({ ...verdict }, { state: 'NOT EXECUTED', detail: 'busy' });
		assert.deepEqual(lines, []);
	}
});

const EMU = 'emulation-live';
const EMU_GOOD = ['ctri', 'qwer', 'ctri', 'qwer', 'ctri'];
const EMU_SEEN = [
	'emulated: "ctri"',
	'the base layers off: "qwer"',
	'the base layers on: "ctri"',
	'the category off: "qwer"',
	'the category on: "ctri"'
].join('; ');

test('the layout switches act at the next letter', async () => {
	await assertPass(EMU, screen(EMU_GOOD), EMU_SEEN);
});

for (const [name, emulated] of [
	['native letters', 'qwer'],
	['too few characters', 'cti'],
	['too many characters', 'ctrie']
])
	test(`an emulation that types ${name} fails`, async () => {
		await assertVerdict(
			EMU,
			screen([emulated, 'qwer', emulated, 'qwer', emulated]),
			'FAIL',
			`the Ergopti emulation typed "${emulated}"`
		);
	});

const METRICS = 'metrics-live';
const OFF_LINE = 'Metrics switched off live';
/** The driver logs each switching off, unless `silent` names the round. */
function metricsWorld(silent = []) {
	let clicks = 0;
	return screen(['abc', 'abc'], {
		click: (args, session) => {
			clicks += 1;
			const round = clicks / 2;
			if (clicks % 2 === 0 && !silent.includes(round)) session.logs.push(`${round} ${OFF_LINE}`);
		}
	});
}

test('Metrics go off and on twice without a restart', async () => {
	await assertPass(
		METRICS,
		metricsWorld(),
		'Metrics on (first): "abc"; Metrics on (second): "abc"'
	);
});

test('each round whose switching off is not logged is named', async () => {
	await assertVerdict(
		METRICS,
		metricsWorld([1, 2]),
		'FAIL',
		'first: the log does not say Metrics went off; second: the log does not say Metrics went off'
	);
	const { lines } = await runCheck(METRICS, metricsWorld([1]));
	assert.ok(lines.includes('metricsswitch: sleep 250 x60') || lines.includes('sleep 250 x60'));
});
