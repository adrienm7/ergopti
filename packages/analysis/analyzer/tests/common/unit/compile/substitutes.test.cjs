// packages/analysis/analyzer/tests/common/unit/compile/substitutes.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Substitutes And Reach
 * DESCRIPTION:
 * The model's substitutions (a typographic character typed as its plain form)
 * in compileWays(), and the characters a layout still types on a form factor
 * with fewer keys, which the compact_fit metric of analyse() measures.
 *
 * WHAT IS CHECKED:
 * 1. Substitutes: the plain form's cheapest ways joined, marked, never in
 *    place of the layout's own way, not counted among the distinct characters.
 * 2. Reach: compact_fit of a corpus whose character counts are powers of two,
 *    so that the share names the very characters still typed: the cells, the
 *    dead keys, their chains, the levels and the substitutes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, deadChain, layoutOf: input } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: substitutes');
// Three dots, a dash, and a chain: « ─ » is typed as « — », itself as « - ».
const SUBSTITUTIONS = { '…': '...', '—': '-', '─': '—', '½': '1/2' };
// The one form factor of these tests lacks these keys.
const MISSING = ['KeyQ', 'KeyW', 'KeyE'];
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = SUBSTITUTIONS;
		data.model.form_factors = { small: { label: 'small', weight: 1, missing: MISSING } };
	}
});
const ISO = engine.keyboard('iso');
const [A, S, D, F] = ['KeyA', 'KeyS', 'KeyD', 'KeyF'].map((code) => ISO.index.get(code));
const ALTGR = ISO.index.get('AltRight');
// The deepest chain followed when its rules are listed against it.
const DEEPEST_CHAIN = 4;

/**
 * A checked layout of a few keys.
 * @param {object} rows - Code → cells; the missing levels are empty.
 * @param {object} [more] - Other fields (dead, levels, modifiers).
 * @returns {object}
 */
const layoutOf = (rows, { dead: table, ...more } = {}) =>
	engine.layoutFromRows(input(rows, table, more));

const compile = (rows, more) => engine.compileWays(layoutOf(rows, more), ISO, null);

// ==============================
// ======= 1/ Substitutes =======
// ==============================

check('a substitute is the cheapest way of its plain form, marked on a copy', () => {
	const compiled = compile({ KeyA: [null, '-'], KeyS: ['-'] });
	const way = {
		keys: [S],
		layers: [0],
		shift: 0,
		altgr: 0,
		held: [],
		dead: false,
		cost: 1,
		level: 'base'
	};
	assert.deepEqual(compiled.ways.get('—'), [{ ...way, substituted: true }]);
	assert.deepEqual(compiled.best.get('—'), { ...way, substituted: true });
	assert.deepEqual(compiled.ways.get('-')[0], way);
	// A substitute may be the plain form of a later one.
	assert.deepEqual(compiled.ways.get('─'), [{ ...way, substituted: true }]);
	// Only « - » is typed for itself; nothing types the dots or the fraction.
	assert.equal(compiled.distinct, 1);
	assert.deepEqual([...compiled.ways.keys()], ['-', '—', '─']);
});

check('a plain form of several characters is their cheapest ways one after the other', () => {
	const compiled = compile(
		{ KeyA: ['1'], KeyS: [dead('one')], KeyD: [null, null, null, 'n'], KeyF: [null, null, '2'] },
		{ dead: { one: { n: '/' } } }
	);
	assert.deepEqual(compiled.best.get('½'), {
		keys: [A, S, D, F],
		layers: [0, 0, 3, 2],
		shift: 1,
		altgr: 2,
		held: [ALTGR, ALTGR],
		// « / » goes through a dead key.
		dead: true,
		cost: 1 + 3 + 1.5,
		// Where the last character is pressed, which is behind no dead key.
		level: 'altgr',
		state: undefined,
		substituted: true
	});
	assert.equal(compiled.distinct, 4);
});

check('a plain form of direct keys goes through no dead key', () => {
	assert.deepEqual(compile({ KeyA: ['.'] }).best.get('…'), {
		keys: [A, A, A],
		layers: [0, 0, 0],
		shift: 0,
		altgr: 0,
		held: [],
		dead: false,
		cost: 3,
		level: 'base',
		state: undefined,
		substituted: true
	});
});

check('a plain form ending behind a dead key keeps its state', () => {
	const compiled = compile(
		{ KeyA: [dead('one')], KeyS: [null, 'p'], KeyD: ['d'] },
		{ dead: { one: { p: '.' } } }
	);
	const way = compiled.best.get('…');
	assert.deepEqual(way.keys, [A, S, A, S, A, S]);
	assert.deepEqual(way.layers, [0, 1, 0, 1, 0, 1]);
	assert.equal(way.shift, 3);
	assert.equal(way.cost, 7.5);
	assert.equal(way.dead, true);
	assert.equal(way.level, 'one/shift');
	assert.equal(way.state, 'one');
});

check('a layout that types the character keeps its own way, a missing part gives none', () => {
	const compiled = compile({
		KeyA: ['-'],
		KeyS: [null, null, null, '—'],
		KeyD: ['1'],
		KeyF: ['/']
	});
	assert.deepEqual(compiled.ways.get('—'), [
		{
			keys: [S],
			layers: [3],
			shift: 1,
			altgr: 1,
			held: [ALTGR],
			dead: false,
			cost: 2,
			level: 'shift_altgr'
		}
	]);
	// « 2 » is on no key.
	assert.equal(compiled.ways.has('½'), false);
	assert.equal(compiled.distinct, 4);
});

check('substitutions() is a copy of the model', () => {
	const copy = engine.substitutions();
	assert.deepEqual(copy, { '…': '...', '—': '-', '─': '—', '½': '1/2' });
	delete copy['—'];
	assert.equal(engine.substitutions()['—'], '-');
});

// =========================
// ======= 2/ Reach =======
// =========================

/**
 * Which of the given characters a layout still types on the small form
 * factor. The i-th occurs 2^i times, so compact_fit × total reads as a binary
 * number whose bits are the characters kept.
 * @param {object} layout - From layoutOf().
 * @param {string} text - The characters asked about.
 * @returns {string} Those still typed, in the same order.
 */
function kept(layout, text) {
	const asked = Array.from(text);
	const chars = Object.fromEntries(asked.map((char, i) => [char, 2 ** i]));
	const total = 2 ** asked.length - 1;
	const { metrics } = engine.analyse(layout, { chars, bigrams: {}, trigrams: {} }, {});
	const bits = Math.round((metrics.compact_fit * total) / 100);
	return asked.filter((_, i) => Math.floor(bits / 2 ** i) % 2 === 1).join('');
}

check('the characters of the keys the form lacks are lost, unless another key types them', () => {
	const layout = layoutOf({
		KeyQ: ['q', 'Q', null, 'b'],
		KeyA: ['a', 'A', 'æ', 'Æ'],
		KeyS: ['b', null, null, null]
	});
	assert.equal(kept(layout, 'qQbaAæÆz'), 'baAæÆ');
});

check('a composed character needs its dead key and its typed key', () => {
	const layout = layoutOf(
		{
			KeyQ: [dead('lost')],
			KeyW: ['w'],
			KeyA: [dead('one')],
			KeyS: ['s'],
			KeyD: [dead('two')]
		},
		{
			dead: {
				lost: { s: '1' },
				one: { w: '2', s: '3', 'dead:lost': '4', 'dead:two': '5' },
				two: { 'dead:one': dead('three'), s: 'ab' },
				three: { 3: '6', w: '7' },
				unused: { s: '8' }
			}
		}
	);
	// 5: a then d; 6: d, a, then 3 as a then s. The text « ab » types neither
	// character alone.
	assert.equal(kept(layout, '12345678abws'), '356s');
});

check('a text on a key is not a character a rule reads', () => {
	const layout = layoutOf({ KeyA: [dead('one')], KeyS: ['ou'] }, { dead: { one: { ou: 'x' } } });
	assert.equal(compile({ KeyA: [dead('one')], KeyS: ['ou'] }, layout).ways.has('x'), false);
	assert.equal(kept(layout, 'xo'), '');
});

check('a character both on a key and in a rule is typed by either', () => {
	const rows = { KeyQ: ['é'], KeyA: [dead('one')], KeyS: ['e'], KeyD: ['i'] };
	assert.equal(kept(layoutOf(rows, { dead: { one: { e: 'é' } } }), 'éei'), 'éei');
	assert.equal(kept(layoutOf(rows, { dead: { one: { é: 'x' } } }), 'éeix'), 'ei');
});

check('a chain listed against it is followed four links deep, any length along it', () => {
	const chain = (links, reversed) => {
		const { rows, table } = deadChain(links, reversed);
		return layoutOf(rows, { dead: table });
	};
	assert.equal(kept(chain(DEEPEST_CHAIN, true), 'sdx'), 'sdx');
	assert.equal(kept(chain(DEEPEST_CHAIN + 1, true), 'sdx'), 'sd');
	assert.equal(kept(chain(DEEPEST_CHAIN + 1, false), 'sdx'), 'sdx');
});

check('a chain of characters listed against it is followed as one of states is', () => {
	// A then « a » types « b », A then « b » types « c », and so on.
	const chain = (links) => {
		const letters = 'abcdefgh';
		const table = {};
		for (let i = links - 1; i >= 0; i--) table[letters[i]] = letters[i + 1];
		return layoutOf({ KeyA: [dead('next')], KeyS: ['a'] }, { dead: { next: table } });
	};
	assert.equal(kept(chain(DEEPEST_CHAIN), 'abcde'), 'abcde');
	assert.equal(kept(chain(DEEPEST_CHAIN + 1), 'abcdef'), 'abcde');
});

check('the substitutes count when their whole plain form is still typed', () => {
	assert.equal(kept(layoutOf({ KeyA: ['-'], KeyS: ['.'] }), '-.…—─½'), '-.…—─');
	assert.equal(kept(layoutOf({ KeyQ: ['-'], KeyA: ['1'], KeyS: ['/'] }), '-—─1/½'), '1/');
	assert.equal(kept(layoutOf({ KeyD: ['2'], KeyA: ['1'], KeyS: ['/'] }), '1/2½'), '1/2½');
	// The plain form composed by a dead key.
	assert.equal(
		kept(layoutOf({ KeyA: [dead('one')], KeyS: ['s'] }, { dead: { one: { s: '-' } } }), 's-—─'),
		's-—─'
	);
	// The character's own key is lost, its plain form is not.
	assert.equal(kept(layoutOf({ KeyQ: ['—'], KeyA: ['-'] }), '—-'), '—-');
});

check('a level the board has no modifier key for types nothing', () => {
	const altgr = { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] };
	const more = {
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['altgr'] },
			{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
			{ id: 'mod4', hold: ['mod4'] }
		],
		// ISO has no Yen key: no left-hand key reaches the fifth level.
		modifiers: {
			altgr,
			mod4: { label: 'Mod 4', for_left_hand: ['IntlYen'], for_right_hand: ['CapsLock'] }
		},
		dead: { one: { r: 'x' }, two: { r: 'y' } }
	};
	const on5 = (cell) => [null, null, null, null, cell];
	const layout = layoutOf(
		{ KeyA: on5('l'), KeyS: on5(dead('one')), KeyJ: on5('r'), KeyK: on5(dead('two')) },
		more
	);
	assert.equal(kept(layout, 'lrxy'), 'ry');
});

check('a key the board itself lacks types nothing on a form either', () => {
	assert.equal(kept(layoutOf({ IntlYen: ['y'], KeyA: ['a'] }), 'ya'), 'a');
});
