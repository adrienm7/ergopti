// tools/test/mutation/tools/build/phone_shared_class.test.js

/**
 * ==============================================================================
 * MODULE: Shared Data Of The Android Keyboard Tests
 * DESCRIPTION:
 * Runs make-data.cjs ({ergoptia.android}/tools) on small shared files, and holds the
 * whole Java class it writes: each constant with its type, its name and its value.
 *
 * ROOT CAUSE ENCODED:
 * The keyboard compiles this class and checks nothing of it. A list of another type
 * stops the build, but a setting left out of the table is refused on the phone, which
 * then goes back to its default each time it starts.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';

import { load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const { plantSharedData, TOUCH } = createRequire(import.meta.url)(
	'../../../lib/mutation-android-tools-data.cjs'
);

const ROWS = [
	{ id: 'sound', type: 'switch', default: true },
	{ id: 'height', type: 'slider', min: 1, max: 9, default: 5, perMode: true },
	{ id: 'delay', type: 'slider', min: 0, max: 1, default: 0.5 },
	{ id: 'theme', type: 'choice', default: 'dark', choices: 'look.themes' },
	{ id: 'days', type: 'choice', default: 7, choices: 'clipboard.days' }
];

/** The class made of these files, by the name and the content of each class inside. */
function shared(t, files = {}) {
	const box = sandbox(t);
	plantSharedData(box.plant);
	box.plant(`${TOUCH}/settings/pages.json`, { pages: { main: [{ rows: ROWS }], more: [] } });
	for (const [name, value] of Object.entries(files)) box.plant(`${TOUCH}/${name}.json`, value);
	const { exports } = load(toolOf('android', 'make-data.cjs'), {
		fakes: { fs, '#paths': box.paths }
	});
	const text = exports.sharedClass();
	const classes = text.matchAll(
		/^\tstatic final class (\w+) \{\n([^]*?)\n\t\tprivate \1\(\) \{\}\n\t\}$/gm
	);
	const inside = Object.fromEntries(
		[...classes].map(([, name, lines]) => [name, lines.split('\n').map((line) => line.trim())])
	);
	return { text, inside, pages: exports.settingsPages };
}

test('every shared file is a class of its own in one Java file', (t) => {
	const { text, inside } = shared(t);
	assert.deepEqual(Object.keys(inside), [
		...['Shapes', 'Arrangements', 'Look', 'Themes', 'Hotstrings', 'Typing', 'Practice', 'Morse'],
		...['Chords', 'Loops', 'Dates', 'CapsWord', 'Emoji', 'Mail', 'Gestures'],
		...['Strikes', 'Drawn', 'Dictation', 'Choices', 'Profiles', 'Clipboard'],
		...['Settings', 'Statistics', 'Workflows', 'Sequences', 'WrapSymbols'],
		...['Defaults', 'Tuning', 'Texts']
	]);
	assert.match(
		text,
		/^package keyboard;\n\n\/\*\* Written by make-data\.cjs [^\n]+ \*\/\nfinal class Shared \{\n\tstatic final class Shapes \{\n/
	);
	assert.ok(text.endsWith('\n\t\tprivate Texts() {}\n\t}\n\tprivate Shared() {}\n}\n'));
	// One line of Java for each class that follows another.
	assert.equal(text.match(/^\t\}\n\t(?:static final class|private Shared)/gm).length, 29);
});

test('a list of objects is a list for each field, and a comment is no constant', (t) => {
	const { inside } = shared(t, {
		look: {
			...{ _comment: 'why', $schema: 'x', under_score: 1 },
			accents: ['#0a0b0c', '#ffffff'],
			themes: [
				{ id: 'dark', name: 'Dark', tints: ['#000000', '#111111'] },
				{ id: 'light', name: 'Light', tints: ['#222222'] }
			]
		}
	});
	assert.deepEqual(inside.Look, [
		'static final int UNDER_SCORE = 1;',
		'static final int[] ACCENTS = { 0xff0a0b0c, 0xffffffff };',
		'static final String[] THEMES_ID = { "dark", "light" };',
		'static final String[] THEMES_NAME = { "Dark", "Light" };',
		'static final int[][] THEMES_TINTS = { { 0xff000000, 0xff111111 }, { 0xff222222 } };'
	]);
});

test('numbers are whole or not, and a color among texts is one of them', (t) => {
	const { inside } = shared(t, {
		shapes: {
			...{ whole: 3, parts: [1.5, 2], texts: ['#0a0b0c', 'a'] },
			keyWidth2: { spareRows: 1 }
		}
	});
	assert.deepEqual(inside.Shapes, [
		'static final int WHOLE = 3;',
		'static final float[] PARTS = { 1.5f, 2f };',
		'static final String[] TEXTS = { "#0a0b0c", "a" };',
		'static final int KEY_WIDTH2_SPARE_ROWS = 1;'
	]);
});

test('the judge of the stored values knows each setting by its kind', (t) => {
	const { inside } = shared(t);
	assert.deepEqual(inside.Settings, [
		'static final String[] SWITCHES = { "sound" };',
		// One for each mode of the keyboard, which the sign says.
		'static final String[] SLIDERS_ID = { "height*", "delay" };',
		'static final int[] SLIDERS_LEAST = { 1, 0 };',
		'static final int[] SLIDERS_MOST = { 9, 1 };',
		'static final String[] CHOICES_ID = { "theme" };',
		'static final String[][] CHOICES_VALUES = { { "dark" } };',
		'static final String[] COUNTS_ID = { "days" };',
		'static final int[][] COUNTS_VALUES = { { 7 } };'
	]);
	assert.deepEqual(inside.Defaults, [
		'static final boolean SOUND = true;',
		'static final int HEIGHT = 5;',
		'static final float DELAY = 0.5f;',
		'static final String THEME = "dark";',
		'static final int DAYS = 7;'
	]);
});

test('the pages hold the choices themselves, and the pairs the name of their group', (t) => {
	const { inside, pages } = shared(t);
	const [{ rows }] = pages().main;
	assert.deepEqual(rows[3].choices, [{ id: 'dark', name: 'Dark' }]);
	assert.deepEqual(rows[4].choices, [{ id: 7, name: 'A week' }]);
	assert.ok(!('choices' in rows[0]));
	assert.deepEqual(inside.WrapSymbols, [
		'static final String[] GROUPS_ID = { "quotes" };',
		'static final boolean[] GROUPS_USUAL = { true };',
		'static final String[] PAIRS_LEFT = { "«" };',
		'static final String[] PAIRS_RIGHT = { "»" };',
		'static final String[] PAIRS_GROUP = { "quotes" };'
	]);
});
