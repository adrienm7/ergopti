// packages/analysis/analyzer/tests/common/unit/keyboards/typed_ways.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Levels And Dead Keys Test
 * DESCRIPTION:
 * The levels a page names, the cost of a held modifier, the chains of dead
 * keys followed and the default keyboard (layout-analysis.md, « Levels » and
 * « Ways of typing »).
 *
 * WHAT IS CHECKED:
 * 1. levelsOf: the default levels and a layout's own.
 * 2. A way costs one per key plus half per held modifier.
 * 3. A dead key pressed by another dead key, and chains four deep at most.
 * 4. The default keyboard is ISO.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: typed_ways');
const { engine: E } = loadAnalysis();

/** The cheapest way of each character of rows on the ISO board. */
const best = (rows, dead = {}) =>
	E.compileLayout(E.layoutFromRows({ id: 't', rows, dead }), E.keyboard('iso'));

// ================================
// ======= 1/ Level names =========
// ================================

check('the default four levels, AltGr held on the last two', () => {
	const level = (id, shift, altgr) => ({
		id,
		shift,
		hold: altgr ? ['altgr'] : [],
		labels: altgr ? ['AltGr'] : []
	});
	assert.deepStrictEqual(E.levelsOf({ id: 't', rows: {} }), [
		level('base', false, false),
		level('shift', true, false),
		level('altgr', false, true),
		level('shift_altgr', true, true)
	]);
});

check("a layout's own levels carry their modifiers' labels", () => {
	const key = { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] };
	const levels = E.levelsOf({
		modifiers: { mod3: key },
		levels: [{ id: 'base' }, { id: 'three', shift: true, hold: ['mod3'] }]
	});
	assert.deepStrictEqual(levels, [
		{ id: 'base', shift: false, hold: [], labels: [] },
		{ id: 'three', shift: true, hold: ['mod3'], labels: ['Mod3'] }
	]);
});

// ===============================
// ======= 2/ Way costs ==========
// ===============================

check('a press costs one and each held modifier half of one', () => {
	const ways = best({ KeyF: ['f', 'F', 'g', 'G'] });
	const cost = (char) => ways.get(char).cost;
	assert.deepStrictEqual(['f', 'F', 'g', 'G'].map(cost), [1, 1.5, 1.5, 2]);
	assert.deepStrictEqual(ways.get('f').held, []);
	assert.equal(ways.get('f').altgr, 0);
	assert.equal(ways.get('g').altgr, 1);
	assert.equal(ways.get('g').level, 'altgr');
});

// ==================================
// ======= 3/ Dead key chains =======
// ==================================

check('a dead key pressed by another dead key types its own rule', () => {
	const ways = best(
		{ KeyF: [{ dead: 's' }, null, null, null], KeyJ: ['e', null, null, null] },
		{ s: { 'dead:s': '¨', e: 'ë' } }
	);
	assert.equal(ways.get('¨').keys.length, 2);
	assert.equal(ways.get('ë').keys.length, 2);
	// Not a typed character: « dead:s » is a key, never a text.
	assert.equal(ways.has('dead:s'), false);
});

/**
 * Whether a chain of `length` dead keys types its last output: each state s<i>
 * takes a typed x to the next, the last to z. The states are listed last first,
 * so each pass over the rules advances the chain by one.
 */
const chainTypes = (length) => {
	const dead = {};
	for (let i = length; i >= 1; i--)
		dead[`s${i}`] = { x: i === length ? 'z' : { dead: `s${i + 1}` } };
	return best(
		{ KeyF: [{ dead: 's1' }, null, null, null], KeyJ: ['x', null, null, null] },
		dead
	).has('z');
};

check('dead-key chains are followed four deep, no deeper', () => {
	assert.equal(chainTypes(4), true);
	assert.equal(chainTypes(5), false);
});

// ======================================
// ======= 4/ The default board =========
// ======================================

check('an analysis without a keyboard is on ISO', () => {
	const layout = { id: 't', rows: { KeyF: ['f', null, null, null] } };
	assert.equal(E.measure(layout, E.ngramsFromText('ff')).keyboard, 'iso');
});

// ==================================================
// ======= 5/ One character or several ==============
// ==================================================

check('a cell of two characters is a text, of one code point a character', () => {
	// U+FFFF is the last code point of one UTF-16 unit.
	const cells = ['ab', '\uffffa', '\u{1F600}', '\u{10000}'];
	const layout = E.layoutFromRows({
		id: 't',
		rows: {
			KeyF: [cells[0], cells[1], null, null],
			KeyJ: [cells[2], cells[3], null, null],
			// Three units that start with a supplementary character are a text too.
			KeyK: ['\u{1F600}a', null, null, null]
		}
	});
	const { ways, texts } = E.compileWays(layout, E.keyboard('iso'));
	assert.deepStrictEqual([...texts.keys()].sort(), ['ab', '\u{1F600}a', '\uffffa']);
	assert.deepStrictEqual([...ways.keys()].sort(), ['\u{10000}', '\u{1F600}']);
});
