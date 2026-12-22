// tools/test/test-layout-analysis-properties.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Metric Properties Gate
 * DESCRIPTION:
 * Metamorphic and reference checks of the layout analysis engine's metric
 * definitions ({docs}/design/layout-analysis.md), from the layout research of
 * {analyzer}/docs/research/metrics.md. The hand-computed vectors of
 * test-layout-analysis-engine.cjs pin each definition on a toy text; these
 * checks pin how the definitions behave on whole texts, where a wrong
 * classification of one key pair hides in a plausible percentage.
 *
 * WHAT IS CHECKED:
 * 1. Mirror: a 30-key layout and its left-right mirror measure the same on
 *    the ortholinear board (every metric but the left-hand shortcut share,
 *    which is meant to be asymmetric), with the hands' shares swapped; on
 *    the staggered ISO board only the geometric metrics (distance and
 *    sfb_distance) may differ, because the row stagger is not symmetric.
 * 2. Finger classes: the same-finger, roll, alternation and redirect metrics
 *    depend only on which finger types each key, so swapping the top and
 *    bottom rows of every column leaves them unchanged.
 * 3. Reversal: a text read backwards keeps every bigram and trigram metric,
 *    with inward and outward rolls swapped; same-hand runs (read from the
 *    tables as a second-order chain) may move, within RUN_REVERSAL_RELATIVE.
 * 4. Partitions: SFB + repeat + hand change + inward + outward rolls cover
 *    every key bigram exactly once, and the six trigram classes every key
 *    trigram.
 * 5. Oracle: SFB, repeat, hand change and alternation equal a plain
 *    re-implementation of the Keyboard Layouts Doc definitions (one finger
 *    per column, the 30-key block) on the same text, to floating point;
 *    the alternation keeps the trigrams whose two ends share a finger.
 * 6. Published values: on the Ergo-L analyser's own en+fr tables, our SFB
 *    and same-key repeat for QWERTY stay within the documented gap of the
 *    values that analyser publishes (its denominator counts the windows of
 *    characters a layout cannot type; ours does not).
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const vm = require('vm');
const { shared } = require('../lib/paths.cjs');

const DATA_PATH = shared('ui', 'layout_analysis', '_generated', 'analysis_data.js');
const ENGINE_PATH = shared('ui', 'layout_analysis', 'analysis_engine.js');
const LEGEND_PATH = shared('ui', '_generated', 'key_legend.js');
const ANALYSERS_DIR = shared('tests', 'corpus', 'layout_analysis', 'analysers');
const ALICE_PATH = `${ANALYSERS_DIR}/kla_alice_ch1.txt`;
const ERGOL_TABLES_PATH = `${ANALYSERS_DIR}/ergol_corpus_en_fr.json`;

// Two summation orders of the same counts agree to this relative gap.
const FLOAT_TOLERANCE = 1e-9;
// hand_run reads a run's length as a chain from the bigram and trigram tables,
// which is not symmetric in time; measured 0.9 % on Alice (2026-12-21), the
// bound is twice that.
const RUN_REVERSAL_RELATIVE = 0.02;
// The Ergo-L analyser's published QWERTY values on its en+fr tables
// ({ergoptia.shared}/tests/corpus/layout_analysis/analyser_vectors.json,
// read from its own layout-analyzer.js output) and the largest gap our own
// definitions may show there, in points. Measured 2026-12-21: SFB 0.142,
// repeat 0.122; the bound is the measured gap plus the 4-decimal print of the
// tool, doubled. A larger gap means a definition moved.
const ERGOL_QWERTY = { sfb: 6.1664, repeat: 2.5538 };
const ERGOL_MAX_GAP = { sfb: 0.3, repeat: 0.25 };
// Floors: a short or empty text must not read as a pass.
const MIN_ALICE_CHARS = 5000;

const BLOCK = [
	['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP'],
	['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG', 'KeyH', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'],
	['KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB', 'KeyN', 'KeyM', 'Comma', 'Period', 'Slash']
];
// The standard column fingering of the 30-key block (left pinky to right pinky).
const COLUMN_FINGER = ['lp', 'lr', 'lm', 'li', 'li', 'ri', 'ri', 'rm', 'rr', 'rp'];
const QWERTY_LETTERS = 'qwertyuiopasdfghjkl;zxcvbnm,./';
const COLEMAK_DH_LETTERS = 'qwfpbjluy;arstgmneiozxcdvkh,./';

// Metrics that read only which finger types each key (not its row or column).
const FINGER_CLASS_METRICS = [
	'sfb',
	'repeat',
	'sfs',
	'hand_change',
	'roll_in',
	'roll_out',
	'roll3_in',
	'roll3_out',
	'alternation',
	'redirect',
	'redirect_bad',
	'hand_imbalance',
	'finger_imbalance',
	'pinky_load'
];
// Swapped by reading the text backwards.
const REVERSED_PAIRS = [
	['roll_in', 'roll_out'],
	['roll3_in', 'roll3_out']
];
// Meant to differ between a layout and its mirror.
const MIRROR_ASYMMETRIC = new Set(['shortcut_left']);
// Differ on a staggered board, whose geometry is not left-right symmetric.
const STAGGER_GEOMETRIC = new Set(['distance', 'sfb_distance']);

const errors = [];
const check = (condition, message) => {
	if (!condition) errors.push(message);
};
const near = (a, b) => Math.abs(a - b) <= FLOAT_TOLERANCE * Math.max(1, Math.abs(b));

const sandbox = {};
vm.createContext(sandbox);
for (const file of [LEGEND_PATH, DATA_PATH, ENGINE_PATH])
	vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
const E = vm.runInContext('LAYOUT_ANALYSIS', sandbox);

/**
 * A 30-key layout: the given letters on the block, row by row, and the space.
 * @param {string} id - Layout id.
 * @param {string} letters - 30 characters, top row first, left to right.
 * @returns {object} A checked layout.
 */
function blockLayout(id, letters) {
	const chars = Array.from(letters);
	if (chars.length !== 30) throw new Error(`${id}: ${chars.length} characters, expected 30`);
	const rows = { Space: [' ', ' ', null, null] };
	BLOCK.flat().forEach((code, i) => {
		const c = chars[i];
		const upper = c.toUpperCase();
		rows[code] = [c, upper === c ? null : upper, null, null];
	});
	return E.layoutFromRows({ id, name: id, rows });
}

/** The letters of a block layout, each row read right to left. */
const mirrored = (letters) =>
	[0, 1, 2]
		.map((r) =>
			Array.from(letters)
				.slice(r * 10, r * 10 + 10)
				.reverse()
				.join('')
		)
		.join('');

/** The letters of a block layout with its top and bottom rows swapped. */
const rowsSwapped = (letters) =>
	letters.slice(20, 30) + letters.slice(10, 20) + letters.slice(0, 10);

/** The metric ids whose values differ between two results. */
function differing(a, b) {
	return Object.keys(a.metrics).filter((id) => !near(a.metrics[id], b.metrics[id]));
}

// The texts: Alice's first chapter lower-cased to the block's characters, so
// every layout below types all of it (no unsupported share to dilute).
const alice = fs
	.readFileSync(ALICE_PATH, 'utf8')
	.toLowerCase()
	.replace(/[^a-z;,./ \n]/g, '');
check(alice.length >= MIN_ALICE_CHARS, `Alice: only ${alice.length} characters`);
const aliceTables = E.ngramsFromText(alice);
const aliceReversed = E.ngramsFromText(Array.from(alice).reverse().join(''));

for (const [name, letters] of [
	['qwerty', QWERTY_LETTERS],
	['colemak_dh', COLEMAK_DH_LETTERS]
]) {
	const layout = blockLayout(name, letters);
	const mirror = blockLayout(`${name}_mirror`, mirrored(letters));

	// ======= 1/ Mirror =======
	for (const keyboard of ['ortho', 'iso']) {
		const a = E.measure(layout, aliceTables, { keyboard });
		const b = E.measure(mirror, aliceTables, { keyboard });
		check(a.coverage.unsupported === 0, `${name}: Alice is not wholly typed`);
		const allowed = (id) =>
			MIRROR_ASYMMETRIC.has(id) || (keyboard !== 'ortho' && STAGGER_GEOMETRIC.has(id));
		for (const id of differing(a, b))
			if (!allowed(id))
				check(false, `mirror ${name} on ${keyboard}: ${id} ${a.metrics[id]} != ${b.metrics[id]}`);
		check(
			near(a.hands.left, b.hands.right) && near(a.hands.right, b.hands.left),
			`mirror ${name} on ${keyboard}: hands ${JSON.stringify(a.hands)} / ${JSON.stringify(b.hands)}`
		);
		check(
			a.metrics.shortcut_left !== b.metrics.shortcut_left,
			`mirror ${name} on ${keyboard}: shortcut_left should move with the hands`
		);
	}

	// ======= 2/ Finger classes =======
	{
		const swapped = blockLayout(`${name}_rows`, rowsSwapped(letters));
		const a = E.measure(layout, aliceTables, { keyboard: 'ortho' });
		const b = E.measure(swapped, aliceTables, { keyboard: 'ortho' });
		for (const id of FINGER_CLASS_METRICS)
			check(
				near(a.metrics[id], b.metrics[id]),
				`rows swapped ${name}: ${id} ${a.metrics[id]} != ${b.metrics[id]}`
			);
		// The rows do matter elsewhere: a check that cannot fail proves nothing.
		check(
			!near(a.metrics.home_row, b.metrics.home_row) ||
				!near(a.metrics.scissors, b.metrics.scissors),
			`rows swapped ${name}: no row-dependent metric moved`
		);
	}

	// ======= 3/ Reversal =======
	{
		const a = E.measure(layout, aliceTables, { keyboard: 'iso' });
		const b = E.measure(layout, aliceReversed, { keyboard: 'iso' });
		const swappedIds = new Set(REVERSED_PAIRS.flat());
		for (const [x, y] of REVERSED_PAIRS)
			check(
				near(a.metrics[x], b.metrics[y]) && near(a.metrics[y], b.metrics[x]),
				`reversal ${name}: ${x}/${y} ${a.metrics[x]}/${a.metrics[y]} vs ${b.metrics[x]}/${b.metrics[y]}`
			);
		check(!near(a.metrics.roll_in, a.metrics.roll_out), `reversal ${name}: rolls equal both ways`);
		for (const id of differing(a, b)) {
			if (swappedIds.has(id)) continue;
			if (id === 'hand_run') {
				const gap = Math.abs(a.metrics.hand_run - b.metrics.hand_run) / a.metrics.hand_run;
				check(gap <= RUN_REVERSAL_RELATIVE, `reversal ${name}: hand_run moved by ${gap}`);
				continue;
			}
			check(false, `reversal ${name}: ${id} ${a.metrics[id]} != ${b.metrics[id]}`);
		}
	}

	// ======= 4/ Partitions =======
	{
		const r = E.measure(layout, aliceTables, { keyboard: 'iso' });
		const m = r.metrics;
		const bigrams = m.sfb + m.repeat + m.hand_change + m.roll_in + m.roll_out;
		check(near(bigrams, 100), `partition ${name}: bigram classes sum to ${bigrams}`);
		const trigrams = Object.values(r.trigramClasses).reduce((s, v) => s + v, 0);
		check(near(trigrams, 100), `partition ${name}: trigram classes sum to ${trigrams}`);
		check(m.redirect_bad <= m.redirect, `partition ${name}: bad redirects exceed redirects`);
	}

	// ======= 5/ Oracle =======
	{
		const fingerOf = new Map();
		const keyOf = new Map();
		Array.from(letters).forEach((c, i) => {
			fingerOf.set(c, COLUMN_FINGER[i % 10]);
			keyOf.set(c, i);
		});
		const count = { sfb: 0, repeat: 0, hand_change: 0, bigrams: 0, alternation: 0, trigrams: 0 };
		// The engine's shares are of the key n-grams without the space; a
		// line break cuts the text.
		for (const line of alice.split('\n')) {
			const chars = Array.from(line);
			for (let i = 0; i + 1 < chars.length; i++) {
				const [a, b] = [chars[i], chars[i + 1]];
				if (a === ' ' || b === ' ') continue;
				count.bigrams++;
				if (a === b) count.repeat++;
				else if (fingerOf.get(a) === fingerOf.get(b)) count.sfb++;
				else if (fingerOf.get(a)[0] !== fingerOf.get(b)[0]) count.hand_change++;
			}
			for (let i = 0; i + 2 < chars.length; i++) {
				const t = chars.slice(i, i + 3);
				if (t.includes(' ')) continue;
				count.trigrams++;
				const [fa, fb, fc] = t.map((c) => fingerOf.get(c));
				// The engine's alternation keeps a trigram whose ends share a
				// finger (cmini splits it off as an SFS alternation).
				if (fa[0] !== fb[0] && fb[0] !== fc[0]) count.alternation++;
			}
		}
		check(count.bigrams > 0 && count.trigrams > 0, `oracle ${name}: nothing counted`);
		const m = E.measure(layout, aliceTables, { keyboard: 'iso' }).metrics;
		for (const id of ['sfb', 'repeat', 'hand_change'])
			check(
				near(m[id], (100 * count[id]) / count.bigrams),
				`oracle ${name}: ${id} ${m[id]} != ${(100 * count[id]) / count.bigrams}`
			);
		check(
			near(m.alternation, (100 * count.alternation) / count.trigrams),
			`oracle ${name}: alternation ${m.alternation} != ${(100 * count.alternation) / count.trigrams}`
		);
		check(keyOf.size === 30, `oracle ${name}: the block holds ${keyOf.size} distinct characters`);
	}
}

// ======= 6/ Published values =======
{
	const corpus = JSON.parse(fs.readFileSync(ERGOL_TABLES_PATH, 'utf8'));
	const tables = { chars: corpus.symbols, bigrams: corpus.digrams, trigrams: corpus.trigrams };
	const qwerty = E.libraryLayouts().find((layout) => layout.id === 'qwerty');
	check(qwerty, 'published: no qwerty in the library');
	if (qwerty) {
		const m = E.measure(qwerty, tables, { keyboard: 'iso' }).metrics;
		for (const [id, published] of Object.entries(ERGOL_QWERTY)) {
			const gap = Math.abs(m[id] - published);
			check(
				gap <= ERGOL_MAX_GAP[id],
				`published: QWERTY ${id} ${m[id]} is ${gap} from Ergo-L's ${published}`
			);
		}
	}
}

if (errors.length) {
	for (const message of errors) console.error(`FAIL ${message}`);
	console.error(`layout analysis properties: ${errors.length} failure(s)`);
	process.exit(1);
}
console.log(
	'layout analysis properties: mirror, finger classes, reversal, partitions, oracle and published values hold'
);
