// tools/test/mutation/tools/maintainer-live/checks-backspace.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Gestures Row And The Undo Backspace
 * DESCRIPTION:
 * The one Info row of the Gestures menu, and the Backspace that restores what
 * was typed, in three hosts and for every terminator.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

const LOCALE = products.fillCatalogue(
	JSON.parse(fs.readFileSync(repoPaths.abs('i18n', 'data', 'locales', 'en.json'), 'utf8'))
);
const CAPTION = LOCALE['menu.gestures.recommended_info'];
const TITLE = LOCALE['menu.gestures.info_title_windows'];
const REASON = LOCALE['menu.gestures.recommended_reason_windows'];
const BUTTONS = ['button.ok', 'menu.gestures.auto_configure', 'menu.gestures.manual_tutorial'].map(
	(key) => LOCALE[key]
);
const GESTURES = 'gestures-info-row';
const ROW = `Tray Gestures > ${CAPTION}`;
const OFF = `Tray Gestures > ${CAPTION} — Category off  [disabled]`;
const clean = (text) => text.replace(/\s+/g, ' ').trim();

/**
 * A Gestures menu with its Info row. `o` bends it.
 * @param {object} [o] rows (one answer per read), title, text, dialogs, errors.
 */
function gestureWorld(o = {}) {
	const reads = [...(o.rows ?? [ROW])];
	// Another menu's row of the same caption must not count.
	const answer = (row) => `Tray Other > ${CAPTION} | ${row} | Gestures > Sub > ${CAPTION}`;
	const text = o.text ?? `${clean(REASON).replace(/ /, '   ')}  ${BUTTONS.join(' ')}`;
	return {
		script: {
			errors: o.errors,
			run: {
				rows: (args) =>
					args[0].startsWith('^Enable')
						? 'Tray > Enable gestures  [checked]'
						: answer(reads.shift()),
				click_read_window: `title=${o.title ?? TITLE} text=${text}`,
				dialogs: o.dialogs ?? 'dialogs='
			}
		}
	};
}
const GESTURE_PASS = `one "${CAPTION}" row; it opened "${TITLE}" with the Windows reason`;

test('the Gestures menu has one Info row that explains itself', async () => {
	await assertPass(GESTURES, gestureWorld(), GESTURE_PASS);
});

test('a dimmed Info row is read again once the category is on', async () => {
	const { verdict, lines } = await runCheck(GESTURES, gestureWorld({ rows: [OFF, ROW] }));
	assert.equal(verdict.detail, GESTURE_PASS);
	assert.ok(lines.some((line) => line.includes('Enable gestures')));
});

for (const [name, o, detail] of [
	[
		'two rows',
		{ rows: [`${ROW} | ${ROW}`] },
		`2 "${CAPTION}" rows in the Gestures menu: ${ROW} | ${ROW}`
	],
	[
		'a row still dimmed',
		{ rows: [OFF, `Tray Gestures > ${CAPTION}  [disabled]`] },
		`with the gestures on the row reads "${CAPTION}", disabled: true`
	],
	[
		'a row still suffixed',
		{ rows: [`Tray Gestures > ${CAPTION} — x`] },
		`with the gestures on the row reads "${CAPTION} — x", disabled: false`
	],
	['another title', { title: 'Oops' }, `the dialog is titled "Oops", "${TITLE}" expected`],
	[
		'another reason',
		{ text: BUTTONS.join(' ') },
		`the dialog shows "${BUTTONS.join(' ')}", not the Windows reason`
	],
	[
		'a missing button',
		{ text: `${clean(REASON)} ${BUTTONS.slice(1).join(' ')}` },
		`the dialog has no "${BUTTONS[0]}" button`
	],
	['a dialog left', { dialogs: 'dialogs=x' }, 'a dialog stays open after OK: dialogs=x'],
	['an error', { errors: ['[ERROR] g'] }, 'the log holds an error: [ERROR] g']
])
	test(`the Info row check fails on ${name}`, async () => {
		await assertVerdict(GESTURES, gestureWorld(o), 'FAIL', detail);
	});

const UNDO = 'backspace-undo-hosts';
const HOSTS = [
	'edit after the Space',
	'edit after the Backspace',
	'Notepad after the Space',
	'Notepad after the Backspace',
	'console after the Space',
	'console after the Backspace'
];
const SOUND = ['sur ', 'sru ', 'sur ', 'sru ', 'sur ', 'sru '];
function undoWorld(o = {}) {
	const read = [...(o.read ?? SOUND)].map((value) => `value=${value}`);
	const next = () => read.shift();
	return {
		skip: o.skip,
		script: { errors: o.errors, run: { edit_value: next, app_value: next, ...o.run } }
	};
}
const seenOf = (values) => HOSTS.map((host, i) => `${host} "${values[i]}"`).join(', ');

test('one Backspace restores sru in an edit, in Notepad and in a console', async () => {
	await assertPass(UNDO, undoWorld(), seenOf(SOUND));
});

test('each host that holds something else is named', async () => {
	const read = ['a', 'b', 'c', 'd', 'e', 'f'];
	const problems = HOSTS.map(
		(host, i) => `${host} holds "${read[i]}", "${SOUND[i]}" expected`
	).join('; ');
	await assertVerdict(UNDO, undoWorld({ read }), 'FAIL', `${problems} (${seenOf(read)})`);
});

test('the undo check reports an error and is not judged beside another driver', async () => {
	await assertVerdict(
		UNDO,
		undoWorld({ errors: ['[ERROR] u'] }),
		'FAIL',
		`the log holds an error: [ERROR] u (${seenOf(SOUND)})`
	);
	await assertVerdict(UNDO, undoWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

for (const [command, closer] of [
	['edit_value', 'edit_close'],
	['app_value', 'app_close']
])
	test(`the undo check still runs ${closer} when reading the host fails`, async () => {
		const failing = new Error(`${command}: gone`);
		const edits = SOUND.map((value) => `value=${value}`);
		const run = command === 'edit_value' ? { edit_value: failing } : { app_value: failing };
		if (command === 'app_value') run.edit_value = edits.slice(0, 2);
		const { makeWorld } = (await import('./lib/world.cjs')).default;
		const world = makeWorld(undoWorld({ run }));
		try {
			await assert.rejects(world.run(UNDO), /gone/);
			assert.match(world.lines().at(-1), new RegExp(`run ${closer}`));
		} finally {
			world.dispose();
		}
	});

const RULES = 'backspace-restore-rules';
const ON = ['asa ', 'asa,', 'asa\\n', 'c', 'ASA', 'ASA'];
const OFFS = ['ASA', 'c’es'];
const NAMES = [
	'asa Space',
	'asa comma',
	'asa Enter',
	'c★',
	'asa Space, a Backspace 1.5 s later',
	'asa Space, Escape, Backspace',
	'option off, asa Space',
	'option off, c★'
];
function rulesWorld(o = {}) {
	return {
		skip: o.skip,
		script: (name) => ({
			errors: o.errors,
			run: {
				edit_value: (name === 'restore-on' ? (o.on ?? ON) : (o.off ?? OFFS)).map(
					(value) => `value=${value}`
				)
			}
		})
	};
}
const held = [...ON, ...OFFS];

test('the undo keeps its window, its Escape and its option', async () => {
	await assertPass(RULES, rulesWorld(), NAMES.map((n, i) => `${n}="${held[i]}"`).join(', '));
});

test('each case that types something else is named', async () => {
	const on = ON.map(() => 'x');
	const off = OFFS.map(() => 'y');
	const all = [...on, ...off];
	await assertVerdict(
		RULES,
		rulesWorld({ on, off }),
		'FAIL',
		NAMES.map((name, i) => `${name}: "${all[i]}", "${held[i]}" expected`).join('; ')
	);
});

test('the restore rules report each driver error and need a quiet desktop', async () => {
	await assertVerdict(
		RULES,
		rulesWorld({ errors: ['[ERROR] r'] }),
		'FAIL',
		'the log holds an error: [ERROR] r; the log holds an error: [ERROR] r'
	);
	await assertVerdict(RULES, rulesWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});
