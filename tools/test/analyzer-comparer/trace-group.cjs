// tools/test/analyzer-comparer/trace-group.cjs

/**
 * ==============================================================================
 * MODULE: Trace Tab on Layouts of Known Keys
 * DESCRIPTION:
 * The Comparer mounted on its trace tab, on layouts written on known keys, so
 * each finger and each event is worked out by hand from the board.
 *
 * FEATURES & RATIONALE:
 * 1. The board is the ABNT one, whose extra key the page's default lacks: a
 *    trace or a word search that forgot the chosen board would lose it.
 * ==============================================================================
 */

'use strict';

const { mount } = require('../lib/comparer-mount.cjs');
require('./state-fast-ids.cjs');

const QWERTY = {
	KeyQ: 'q',
	KeyW: 'w',
	KeyE: 'e',
	KeyR: 'r',
	KeyT: 't',
	KeyY: 'y',
	KeyU: 'u',
	KeyI: 'i',
	KeyO: 'o',
	KeyP: 'p',
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyG: 'g',
	KeyH: 'h',
	KeyJ: 'j',
	KeyK: 'k',
	KeyL: 'l',
	KeyZ: 'z',
	KeyX: 'x',
	KeyC: 'c',
	KeyV: 'v',
	KeyB: 'b',
	KeyN: 'n',
	KeyM: 'm'
};

/** The letters of QWERTY, some moved, each with its capital. */
function rowsOf(moved = {}) {
	const rows = { Space: [' ', ' ', null, null] };
	for (const [code, char] of Object.entries({ ...QWERTY, ...moved }))
		rows[code] = [char, char.toUpperCase(), null, null];
	return rows;
}

const ALPHA = { id: 'alpha', name: 'Alpha', rows: rowsOf(), origin: 'user' };
// A dead acute on the right pinky's home, an extra key and a Shift+AltGr sign.
ALPHA.rows.Quote = [{ dead: 'acute' }, null, null, null];
ALPHA.rows.IntlRo = ['ß', null, null, null];
ALPHA.rows.KeyK = ['k', 'K', null, 'Ω'];
ALPHA.dead = { acute: { e: 'é', ' ': '´' } };
// D and K swapped: « ed » changes hands, « ek » is the same-finger pair.
const BETA = {
	id: 'beta',
	name: 'Beta',
	rows: rowsOf({ KeyD: 'k', KeyK: 'd' }),
	origin: 'user'
};
// AltGr for a left hand's key is a key this board lacks: only a right one takes it.
const GAMMA = {
	id: 'gamma',
	name: 'Gamma',
	rows: { ...rowsOf(), KeyT: ['t', 'T', 'ŧ', null, null] },
	origin: 'user',
	levels: [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'altgr', hold: ['altgr'] },
		{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
		{ id: 'mod3', hold: ['mod3'] }
	],
	modifiers: {
		altgr: { label: 'AltGr', for_left_hand: ['KanaMode'], for_right_hand: ['AltRight'] },
		mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] }
	}
};
for (const code of Object.keys(GAMMA.rows))
	GAMMA.rows[code] = GAMMA.rows[code].concat([null]).slice(0, 5);

// The strings tie a number to its noun by a no-break space: compared as a space.
const plain = (words) => words.replace(/\u00a0/g, ' ');

/** A corpus of a short text with this word table (none when absent). */
function corpusOf(id, words) {
	const chars = Object.fromEntries(Array.from(' abcdefghijklmnopqrstuvwxyz', (c) => [c, 10]));
	const tables = { chars, bigrams: { th: 5, he: 5, ed: 2 }, trigrams: { the: 5 } };
	return { id, title: id, tables: words ? { ...tables, words } : tables };
}

// Fourteen words with « ed », more than a list shows, and one with the extra key.
const ED_WORDS = 'bed fed led red wed aged iced used shed sled need seed weed edit'.split(' ');
const WORDS = { the: 90, ßk: 4, ŧy: 3 };
ED_WORDS.forEach((word, i) => (WORDS[word] = 40 - i));

// The events in the order of the table: ten on pairs, six on triples.
const EVENTS = [
	'Same finger twice (SFB)',
	'Same key twice',
	'Lateral stretches (LSB)',
	'Full scissors',
	'Half scissors',
	'Pinky–ring pairs',
	'Row jumps',
	'Inward rolls',
	'Outward rolls',
	'Hand changes',
	'Same finger, one key between (SFS)',
	'3-key inward rolls',
	'3-key outward rolls',
	'Alternation',
	'Direction changes',
	'Bad direction changes'
];
const NOTHING = '0 (0.0%)';

/** Every event's row: its cells here, else nothing counted and no difference. */
const counts = (rows) => EVENTS.map((name) => [name, ...(rows[name] || [NOTHING, NOTHING, '0'])]);
/** The page on its trace tab, with what a test reads of a trace. */
async function openTrace() {
	const layouts = [ALPHA, BETA, GAMMA];
	const page = await mount({
		saved: { tab: 'trace', keyboard: 'abnt', selected: layouts.map((layout) => layout.id) },
		host: { layouts, corpora: [corpusOf('words', WORDS), corpusOf('bare')] }
	});
	return Object.assign(page, {
		/** The events table's rows after its head, each as its cells' words. */
		events: () =>
			page
				.$('la-trace-events')
				.querySelectorAll('tr')
				.map((row) => row.children.map((cell) => cell.textContent)),
		/** The groups of a traced layout, in words. */
		groups: (index) =>
			page
				.$(`la-trace-${index}-title`)
				.parentElement.querySelectorAll('.la-trace-groups li')
				.map((item) => item.firstChild.data.trim()),
		/** A traced layout's strip: its characters over [key, finger, penalised] presses. */
		strip: (index) =>
			page
				.$(`la-trace-${index}-title`)
				.parentElement.querySelectorAll('.la-trace-cell')
				.map((cell) =>
					[
						cell.querySelector('.la-trace-char').textContent +
							(cell.classList.contains('la-trace-missing') ? '?' : '')
					].concat(
						cell
							.querySelectorAll('.la-trace-key')
							.map(
								(key) =>
									`${key.children[0].textContent} ${key.children[1].textContent}${key.classList.contains('la-trace-bad') ? '!' : ''}`
							)
					)
				),
		/** The keystroke table of a traced layout, without its head. */
		keystrokes: (index) =>
			page
				.$(`la-trace-${index}-title`)
				.parentElement.querySelectorAll('tbody tr')
				.map((row) => row.children.map((cell) => cell.textContent)),
		/** Types a text alone on the first layout and opens its first group's words. */
		async wordsOf(text) {
			await page.choose('la-trace-text', text);
			await page.press(page.$('la-trace-out').querySelector('button'));
			return plain(page.text('la-trace-0-words-0'));
		}
	});
}

module.exports = { ED_WORDS, WORDS, NOTHING, plain, corpusOf, counts, openTrace };
