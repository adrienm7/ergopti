// tools/test/test-keyboard-sighting.cjs

/**
 * ==============================================================================
 * TEST MODULE: Keyboard Sighting
 * DESCRIPTION:
 * Holds the judgement of the rendered keyboard check
 * (lib/keyboard-sighting.cjs) to boxes written here, without a browser: a
 * hand-drawn keyboard is seen by its letters or by its key names, and what only
 * resembles one is not. The browser check
 * (browser/keyboards-use-keyviz.playwright.cjs) proves the reading of real
 * pages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { keyNames, pageScript, strangers } = require('./lib/keyboard-sighting.cjs');

const KEY = 40;
const GAP = 4;
const NAMES = keyNames();

/** Boxes of rows of legends; '' is a blank key. */
function boxesOf(rows, { step = KEY + GAP, left = 0, top = 0 } = {}) {
	return rows.flatMap((row, y) =>
		[...row].map((legend, x) => ({
			where: `key ${x},${y}`,
			left: left + x * step,
			right: left + x * step + KEY,
			top: top + y * (KEY + GAP),
			bottom: top + y * (KEY + GAP) + KEY,
			legends: legend === '' ? [] : [legend]
		}))
	);
}
const seen = (boxes, canvases = []) => strangers({ boxes, canvases }, NAMES);

const AZERTY = ['azertyuiop', 'qsdfghjklm', 'wxcvbn,;:!'];
const blank = (count) => Array(count).fill('');
const LAYER = [
	['Échap', ...blank(9), 'Ret. arrière'],
	['Tab', ...blank(9), 'Entrée'],
	['Maj', ...blank(9), 'Ctrl']
];

// Seen: letters, staggered rows, one hand, two boards, key names alone.
assert.equal(seen(boxesOf(AZERTY)).length, 1, 'a board of letters');
assert.equal(
	seen(AZERTY.flatMap((row, y) => boxesOf([row], { left: y * 12, top: y * (KEY + GAP) }))).length,
	1,
	'staggered rows are one board'
);
assert.equal(seen(boxesOf(['qwert', 'asdfg', 'zxcvb'])).length, 1, 'one hand');
assert.equal(
	seen([...boxesOf(AZERTY), ...boxesOf(AZERTY, { top: 1000 })]).length,
	2,
	'two boards are two problems'
);
assert.equal(seen(boxesOf(LAYER)).length, 1, 'key names with blank keys, as a layer shows');
assert.equal(
	seen(boxesOf([...AZERTY.map((row) => ['Tab', ...row]), ['Ctrl', 'Alt', 'Maj', 'Échap']])).length,
	1,
	'letters and key names are one keyboard, not two'
);

// Not seen: what only resembles a keyboard.
assert.deepEqual(seen(boxesOf(['abcdefghi', 'jklmnopqr', 'stuvwxyz'])), [], 'an alphabet');
// The editor's « layout as a table », a row per key and a column per layer,
// beside a table of scores whose « i » buttons reach the same rows: read so in
// CI, it held the release back (2026-12-23).
assert.deepEqual(
	seen(boxesOf([...'aeisrêxàjvkdutc'].map((letter) => `${letter.repeat(3)}ii`))),
	[],
	'a table of what each key types'
);
assert.deepEqual(seen(boxesOf(['azertyuiop'])), [], 'a single row');
assert.deepEqual(seen(boxesOf(AZERTY, { step: 3 * KEY })), [], 'letters far apart');
assert.deepEqual(seen(boxesOf(['789', '456', '123'])), [], 'a numeric keypad');
assert.deepEqual(
	seen(boxesOf([['Échap', 'Tab', 'Maj', 'Ctrl', 'Alt', 'Entrée']])),
	[],
	'a few key names in a row'
);

// A canvas counts by its name's first word.
const canvas = (name) => seen([], [{ where: 'canvas', name }]).length;
assert.equal(canvas('Clavier AZERTY'), 1);
assert.equal(canvas('Keyboard of the layout'), 1);
assert.equal(canvas('Première frappe au clavier, par jour'), 0, 'a chart about typing');

// The names come from the catalogue, and the page script carries every function it calls.
assert.equal(NAMES.get('maj'), 'shift');
assert.equal(NAMES.get('shift'), 'shift');
assert.doesNotThrow(() => new Function(`return ${pageScript()}`), 'the page script parses');

console.log('[OK] keyboard sighting: hand-drawn keyboards are seen, look-alikes are left alone.');
