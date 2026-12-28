// tools/test/mutation/tools/maintainer-live/checks-capsword.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, CapsWord And Menu Rows
 * DESCRIPTION:
 * A scripted CapsWord that ends on the events a person would use, the inert
 * number-row choices and the key-combination pair row.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { assertPass, assertVerdict, neutral, runCheck } from './lib/expect.cjs';

/**
 * A CapsWord the typist drives: blind letters follow its state, and every other
 * event ends it. `o` bends it.
 * @param {object} [o] on (starts on), keeps (event that does not end it), lower
 *     (types lower case), sticks (stays upper after ending).
 */
function capsWorld(o = {}) {
	let on = o.on ?? false;
	let text = '';
	return {
		pids: o.pids,
		script: {
			run: {
				capsword_state: () => `enabled=${on ? 1 : 0}`,
				capsword_toggle: () => {
					on = !on;
				},
				edit_open: () => {
					text = '';
				},
				edit_value: () => `value=${text}`
			},
			type: (lines) => {
				for (const [kind, arg] of lines) {
					const letter = kind === 'key' && /^\{Blind\}([a-z])$/.exec(arg);
					if (letter) {
						const upper = (on && !o.lower) || o.sticks;
						text += upper ? letter[1].toUpperCase() : letter[1];
						continue;
					}
					const event =
						kind === 'mouse' ||
						(kind === 'wait' && Number(arg) > 1000) ||
						kind === 'text' ||
						(kind === 'key' && !arg.includes(' up}'));
					if (event && !o.keeps?.({ kind, arg })) on = false;
				}
			}
		}
	};
}
const NAMES = [
	'the Space',
	'the Tab',
	'the Enter',
	'the comma',
	'the semicolon',
	'the period',
	'the no-break space',
	'the narrow no-break space',
	'the Space held over the next key',
	'a left click',
	'a right click',
	'the 2 s delay'
];
const CAPS_PASS = `CapsWord ended on 12 events: ${NAMES.join(', ')}`;

test('capsword-auto-off passes when every event ends CapsWord', async () => {
	await assertPass('capsword-auto-off', capsWorld(), CAPS_PASS);
});

test('capsword-auto-off switches a CapsWord already on back on', async () => {
	await assertVerdict('capsword-auto-off', capsWorld({ on: true }), 'PASS', CAPS_PASS);
});

test('capsword-auto-off is not executed beside another driver', async () => {
	const { verdict, lines } = await runCheck('capsword-auto-off', capsWorld({ pids: [4, 5] }));
	assert.deepEqual(
		{ ...verdict },
		{
			state: 'NOT EXECUTED',
			detail:
				'another driver runs on this desktop (pid 4, 5); CapsWord toggles the real CapsLock, which that driver would see'
		}
	);
	assert.deepEqual(lines, []);
});

test('capsword-auto-off reports a first word that is not capitals', async () => {
	await assertVerdict(
		'capsword-auto-off',
		capsWorld({ lower: true }),
		'FAIL',
		NAMES.map(
			(name) =>
				`${name}: the first word is "ab${name.includes('held') ? 'x' : ''}cd", expected capitals`
		).join('; ')
	);
});

test('capsword-auto-off reports capitals that carry on after an event', async () => {
	await assertVerdict(
		'capsword-auto-off',
		capsWorld({ sticks: true }),
		'FAIL',
		NAMES.map(
			(name) =>
				`${name}: the word after it is "AB${name.includes('held') ? 'X' : ''}CD", expected lower case`
		).join('; ')
	);
});

test('capsword-auto-off reports a key that leaves CapsWord on, and switches it off', async () => {
	const keeps = ({ arg }) => arg === '{Blind}{SC00F}';
	const { verdict, lines } = await runCheck('capsword-auto-off', capsWorld({ keeps }));
	assert.equal(
		verdict.detail,
		'the Tab: the word after it is "ABCD", expected lower case; the Tab: CapsWord was still on right after it; the Tab: CapsWord is still on'
	);
	const after = lines.filter((line) => line.includes('capsword_toggle')).length;
	const clean = await runCheck('capsword-auto-off', capsWorld());
	assert.equal(after, clean.lines.filter((line) => line.includes('capsword_toggle')).length + 1);
});

const ROWS = (order, o = {}) => {
	const digits = order === 'digits';
	const wanted = digits ? 'Digits first' : 'Symbols first';
	const other = digits ? 'Symbols first' : 'Digits first';
	const inert = 'No effect  [checked]  [disabled]';
	return [
		`Layout > Row > ${wanted} ${o.wanted ?? inert}`,
		`Layout > Row > ${o.other ?? other}`,
		`Layout > Row > ${o.native ?? 'Native order'}`,
		`Layout > Row > ${o.edges ?? `The three edge keys ${inert}`}`
	].join(' | ');
};
const inertWorld = (o = {}) => ({
	script: (name) => ({ run: { rows: ROWS(name.includes('digits') ? 'digits' : 'symbols', o) } })
});

test('number-row-inert-choice passes on ticked, dimmed and suffixed choices', async () => {
	await assertPass(
		'number-row-inert-choice',
		inertWorld(),
		'the inert choices are ticked, dimmed and suffixed: Digits first No effect  [checked]  [disabled] | Symbols first No effect  [checked]  [disabled]'
	);
});

const both = (problem) => `digits: ${problem}; symbols: ${problem}`;

for (const [name, wanted] of [
	['no suffix', 'x [checked]  [disabled]'],
	['no tick', 'No effect  [disabled]'],
	['not dimmed', 'No effect  [checked]']
])
	test(`number-row-inert-choice fails on a chosen order with ${name}`, async () => {
		const reads = (order, label) =>
			`${order}: the chosen order reads "Layout > Row > ${label} ${wanted}", expected ticked, dimmed and suffixed`;
		await assertVerdict(
			'number-row-inert-choice',
			inertWorld({ wanted }),
			'FAIL',
			`${reads('digits', 'Digits first')}; ${reads('symbols', 'Symbols first')}`
		);
	});

for (const [name, edges] of [
	['no suffix', 'three edge keys  [checked]  [disabled]'],
	['no tick', 'three edge keys No effect  [disabled]'],
	['not dimmed', 'three edge keys No effect  [checked]']
])
	test(`number-row-inert-choice fails on edge keys with ${name}`, async () => {
		await assertVerdict(
			'number-row-inert-choice',
			inertWorld({ edges }),
			'FAIL',
			both(
				`the edge-keys choice reads "Layout > Row > ${edges}", expected ticked, dimmed and suffixed`
			)
		);
	});

test('number-row-inert-choice fails on a second tick', async () => {
	const native = 'Layout > Row > Native order [checked]';
	const tick = (order, other) =>
		`${order}: the other order is ticked too: "Layout > Row > ${other} [checked]"; ${order}: Native order is still ticked: "${native}"`;
	await assertVerdict(
		'number-row-inert-choice',
		{
			script: (name) => {
				const digits = name.includes('digits');
				const other = `${digits ? 'Symbols' : 'Digits'} first [checked]`;
				return {
					run: {
						rows: ROWS(digits ? 'digits' : 'symbols', { other, native: 'Native order [checked]' })
					}
				};
			}
		},
		'FAIL',
		`${tick('digits', 'Symbols first')}; ${tick('symbols', 'Digits first')}`
	);
});

const ROW_BEFORE = 'Keys > Escape + Tab: none | ';
const ROW_AFTER = 'Keys > Escape + Tab: CapsWord | ';
const ROW_HOLD = 'Keys > Escape + Tab: CapsWord, hold | ';
const SAVED = '"shortcuts"."key_combinations"."escape_tab" = "caps_word"\n';
function pairWorld(o = {}) {
	return {
		script: {
			run: {
				rows: [...(o.rows ?? [ROW_BEFORE, ROW_AFTER, ROW_HOLD])],
				pair_assign: (args, session) => session.write('autohotkey/config.toml', o.config ?? SAVED)
			},
			quiesce: () => ({ pid: 100, reloaded: Boolean(o.reloaded) }),
			errors: o.errors
		}
	};
}

test('keycombo-pair-saved passes when the row follows at once and after a start', async () => {
	await assertPass(
		'keycombo-pair-saved',
		pairWorld(),
		'tap saved (shortcuts.key_combinations.escape_tab) and shown: Keys > Escape + Tab: CapsWord; with its hold after a new start: Keys > Escape + Tab: CapsWord, hold'
	);
});

for (const [name, o, detail] of [
	[
		'two matching rows',
		{ rows: ['a | b'] },
		'not one pair row matches "^Escape \\+ Tab: " before the assignment: "a | b"'
	],
	['a restart', { reloaded: true }, 'the assignment restarted the driver, it applies live'],
	[
		'nothing saved',
		{ config: '"shortcuts"."key_combinations"."x" = "copy"\n' },
		'no key-combination entry of the configuration holds caps_word'
	],
	[
		'a value saved elsewhere',
		{ config: 'other = "caps_word"\n' },
		'no key-combination entry of the configuration holds caps_word'
	],
	[
		'an unchanged row',
		{ rows: [ROW_AFTER, ROW_AFTER] },
		`the pair row reads "${ROW_AFTER}" after the assignment (before: "${ROW_AFTER}")`
	],
	[
		'a row naming something else',
		{ rows: [ROW_BEFORE, 'Escape + Tab: copy'] },
		`the pair row reads "Escape + Tab: copy" after the assignment (before: "${ROW_BEFORE}")`
	],
	[
		'a hold lost',
		{ rows: [ROW_BEFORE, ROW_AFTER, ROW_AFTER] },
		`the pair row did not change after its hold was assigned: "${ROW_AFTER}"`
	],
	['an error', { errors: ['[ERROR] p'] }, 'the log holds an error: [ERROR] p']
])
	test(`keycombo-pair-saved fails on ${name}`, async () => {
		await assertVerdict('keycombo-pair-saved', pairWorld(o), 'FAIL', detail);
	});
