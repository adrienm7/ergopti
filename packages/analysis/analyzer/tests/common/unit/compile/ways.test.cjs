// packages/analysis/analyzer/tests/common/unit/compile/ways.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Direct Ways
 * DESCRIPTION:
 * compileWays() on hand-made layouts of a few keys without dead keys: how one
 * key on one level becomes a way of typing, how the ways of a character are
 * ordered and cut, and which keys hold a level's modifiers.
 *
 * WHAT IS CHECKED:
 * 1. Cells: each kind of cell (a character of one or two UTF-16 units, a text,
 *    an empty text, nothing, a dead key) and the way it gives.
 * 2. Order: fewer presses and holds, then fewer AltGr presses, then the lower
 *    key index, whatever order the file lists its keys in; at most four ways.
 * 3. Levels: the modifier key of each hand, the first the board has, on the
 *    default four levels and on a layout's own.
 * 4. levelsOf(): the levels as a page names them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('compile: ways');
// Without substitutes, a compile holds the layout's own characters alone.
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const ISO = engine.keyboard('iso');
const ERGODOX = engine.keyboard('ergodox');

/**
 * A key's index on a board.
 * @param {string} code - KeyboardEvent code.
 * @param {object} [board] - From keyboard(); ISO when absent.
 * @returns {number}
 */
function key(code, board = ISO) {
	assert.ok(board.index.has(code), `${code} is on the board`);
	return board.index.get(code);
}

/**
 * Compiles rows (and levels) on a board.
 * @param {object} rows - Code → cells.
 * @param {object} [more] - Other fields of the layout.
 * @param {object} [board] - From keyboard(); ISO when absent.
 * @param {Set<string>|null} [missing] - Codes absent from the form factor.
 * @returns {object} compileWays()'s result.
 */
function compile(rows, more = {}, board = ISO, missing = null) {
	return engine.compileWays(engine.layoutFromRows({ id: 'test', rows, ...more }), board, missing);
}

/**
 * The keys of each way of a character, in order.
 * @param {object} compiled - From compile().
 * @param {string} char - The character.
 * @returns {number[][]}
 */
const keysOf = (compiled, char) => compiled.ways.get(char).map((way) => way.keys);

// =========================
// ======= 1/ Cells =======
// =========================

check('one key gives one way per level: a press costs 1, each held modifier a half', () => {
	const altgr = key('AltRight');
	const keys = [key('KeyA')];
	const compiled = compile({ KeyA: ['a', 'b', 'c', 'd'] });
	const plain = { keys, dead: false };
	assert.deepEqual(
		compiled.ways,
		new Map([
			['a', [{ ...plain, layers: [0], shift: 0, altgr: 0, held: [], cost: 1, level: 'base' }]],
			['b', [{ ...plain, layers: [1], shift: 1, altgr: 0, held: [], cost: 1.5, level: 'shift' }]],
			[
				'c',
				[{ ...plain, layers: [2], shift: 0, altgr: 1, held: [altgr], cost: 1.5, level: 'altgr' }]
			],
			[
				'd',
				[
					{
						...plain,
						layers: [3],
						shift: 1,
						altgr: 1,
						held: [altgr],
						cost: 2,
						level: 'shift_altgr'
					}
				]
			]
		])
	);
	assert.equal(compiled.distinct, 4);
	assert.equal(compiled.texts.size, 0);
	assert.equal(compiled.context, null);
});

check('AltGr is held on its one key by both hands', () => {
	const compiled = compile({ KeyA: [null, null, 'l', null], KeyJ: [null, null, 'r', null] });
	for (const char of ['l', 'r']) assert.deepEqual(compiled.best.get(char).held, [key('AltRight')]);
});

check('compileLayout() is the first way of each character', () => {
	const layout = engine.layoutFromRows({
		id: 'test',
		rows: { KeyA: ['a', 'x', null, null], KeyS: ['x', 'a', null, null] }
	});
	const best = engine.compileLayout(layout, ISO, null);
	assert.deepEqual([...best.keys()].sort(), ['a', 'x']);
	assert.deepEqual(best.get('a').keys, [key('KeyA')]);
	assert.deepEqual(best.get('x').keys, [key('KeyS')]);
	assert.equal(best.get('x').level, 'base');
	assert.deepEqual(engine.compileWays(layout, ISO, null).best, best);
});

check('a character of two UTF-16 units is one character, two characters are a text', () => {
	const compiled = compile({ KeyA: ['😀', '😀a', 'où', null] });
	assert.deepEqual([...compiled.ways.keys()], ['😀']);
	assert.equal('width' in compiled.ways.get('😀')[0], false);
	assert.deepEqual([...compiled.texts.keys()].sort(), ['où', '😀a'].sort());
	// The width counts characters: 😀 and a are two, not three units.
	assert.deepEqual(compiled.texts.get('😀a'), [
		{
			keys: [key('KeyA')],
			layers: [1],
			shift: 1,
			altgr: 0,
			held: [],
			dead: false,
			cost: 1.5,
			level: 'shift',
			width: 2
		}
	]);
	assert.equal(compiled.texts.get('où')[0].width, 2);
	// 😀, a, o, ù: the characters of a text count among the distinct ones, each once.
	assert.equal(compiled.distinct, 4);
	assert.equal(compiled.best.has('a'), false);
});

check('empty cells, empty texts and lone dead keys type nothing', () => {
	const compiled = compile({
		KeyA: ['', null, { dead: 'acute' }, 'é'],
		KeyS: [null, null, null, null]
	});
	assert.deepEqual([...compiled.ways.keys()], ['é']);
	assert.equal(compiled.texts.size, 0);
	assert.equal(compiled.distinct, 1);
});

check('a key the board lacks, or the form factor, types nothing', () => {
	const rows = {
		KeyA: ['a', null, null, null],
		KeyS: ['a', 's', null, null],
		IntlYen: ['a', 'y', null, null]
	};
	const whole = compile(rows);
	assert.deepEqual([...whole.ways.keys()].sort(), ['a', 's']);
	assert.deepEqual(keysOf(whole, 'a'), [[key('KeyA')], [key('KeyS')]]);
	const cut = compile(rows, {}, ISO, new Set(['KeyS']));
	assert.deepEqual([...cut.ways.keys()], ['a']);
	assert.deepEqual(keysOf(cut, 'a'), [[key('KeyA')]]);
});

// =========================
// ======= 2/ Order =======
// =========================

check('the cheaper way comes first, then the one without AltGr, then the lower key', () => {
	const [a, s, d, f] = ['KeyA', 'KeyS', 'KeyD', 'KeyF'].map((code) => key(code));
	// x: AltGr+a (1.5), Shift+s (1.5, no AltGr), d (1), AltGr+Shift+f (2).
	const rows = [
		['KeyA', [null, null, 'x', null]],
		['KeyS', [null, 'x', null, null]],
		['KeyD', ['x', null, null, null]],
		['KeyF', [null, null, null, 'x']]
	];
	for (const listed of [rows, rows.slice().reverse()])
		assert.deepEqual(keysOf(compile(Object.fromEntries(listed)), 'x'), [[d], [s], [a], [f]]);
});

check('one key typing a character on two levels keeps its cheaper level alone', () => {
	const ways = (row) =>
		compile({ KeyA: row })
			.ways.get('x')
			.map((way) => way.level);
	assert.deepEqual(ways(['x', 'x', null, null]), ['base']);
	assert.deepEqual(ways([null, null, 'x', 'x']), ['altgr']);
	// Shift and AltGr cost the same: the one without AltGr.
	assert.deepEqual(ways([null, 'x', 'x', 'x']), ['shift']);
});

check('of five keys the four lowest are kept, whatever their order in the file', () => {
	const codes = ['KeyQ', 'KeyW', 'KeyA', 'KeyS', 'KeyZ'];
	const lowest = codes.slice(0, 4).map((code) => [key(code)]);
	const listed = [codes, codes.slice().reverse(), ['KeyA', 'KeyZ', 'KeyQ', 'KeyS', 'KeyW']];
	for (const order of listed) {
		const rows = Object.fromEntries(order.map((code) => [code, ['x', null, null, null]]));
		assert.deepEqual(keysOf(compile(rows), 'x'), lowest, order.join(' '));
	}
});

// ==========================
// ======= 3/ Levels =======
// ==========================

// Two more modifiers than AltGr, as Neo's: mod3 has a key per hand, mod4 two
// choices for the left hand of which ISO has the second only.
const MODIFIERS = {
	altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
	mod3: { label: 'Mod 3', for_left_hand: ['Quote'], for_right_hand: ['CapsLock'] },
	mod4: {
		label: 'Mod 4',
		for_left_hand: ['IntlYen', 'Backslash'],
		for_right_hand: ['IntlBackslash']
	}
};
const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'altgr', hold: ['altgr'] },
	{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
	{ id: 'mod4', hold: ['mod4'] },
	{ id: 'both', shift: true, hold: ['mod3', 'mod4'] }
];
/** A row of the six levels above holding one character on one of them. */
const onLevel = (level, char) => LEVELS.map((_, i) => (i === level ? char : null));

check(
	"a level's modifiers are held by the other hand's keys, thumb keys as the right hand's",
	() => {
		const rows = {
			KeyA: onLevel(4, 'l'),
			KeyJ: onLevel(4, 'r'),
			Space: onLevel(4, 't'),
			KeyS: onLevel(5, 'b')
		};
		const compiled = compile(rows, { levels: LEVELS, modifiers: MODIFIERS });
		const held = (char) => compiled.best.get(char).held;
		assert.deepEqual(held('l'), [key('Backslash')]);
		assert.deepEqual(held('r'), [key('IntlBackslash')]);
		assert.deepEqual(held('t'), [key('IntlBackslash')]);
		assert.deepEqual(compiled.ways.get('b'), [
			{
				keys: [key('KeyS')],
				layers: [5],
				shift: 1,
				// Every held modifier but Shift.
				altgr: 2,
				held: [key('Quote'), key('Backslash')],
				dead: false,
				// One press, three modifiers held.
				cost: 2.5,
				level: 'both'
			}
		]);
	}
);

check('a level whose modifier has no key on the board types nothing there', () => {
	const modifiers = {
		...MODIFIERS,
		mod4: { label: 'Mod 4', for_left_hand: ['IntlYen'], for_right_hand: ['IntlBackslash'] }
	};
	// Left-hand keys lack mod4 on ISO, right-hand ones have it; the first of the
	// two modifiers of « both » is there, the second is not.
	const rows = {
		KeyA: onLevel(4, 'l'),
		KeyJ: onLevel(4, 'r'),
		KeyS: onLevel(5, 'b'),
		KeyK: onLevel(5, 'c')
	};
	assert.deepEqual([...compile(rows, { levels: LEVELS, modifiers }).ways.keys()].sort(), [
		'c',
		'r'
	]);
});

check('the levels are read for each board and each set of modifiers', () => {
	const rows = { KeyA: onLevel(4, 'l'), KeyJ: onLevel(4, 'r') };
	const heldOn = (board, modifiers) =>
		['l', 'r'].map((char) =>
			compile(rows, { levels: LEVELS, modifiers }, board)
				.best.get(char)
				.held.map((k) => board.codes[k])
		);
	const swapped = {
		...MODIFIERS,
		mod4: {
			label: 'Mod 4',
			for_left_hand: ['Quote'],
			for_right_hand: ['CapsLock', 'ShiftLeft']
		}
	};
	// The ErgoDox has no Caps Lock and no 102nd key; ISO has both.
	const fourth = {
		...MODIFIERS,
		mod4: {
			label: 'Mod 4',
			for_left_hand: ['Backslash'],
			for_right_hand: ['IntlBackslash', 'LeftOuterHome']
		}
	};
	for (let time = 0; time < 2; time++) {
		assert.deepEqual(heldOn(ISO, MODIFIERS), [['Backslash'], ['IntlBackslash']]);
		assert.deepEqual(heldOn(ISO, swapped), [['Quote'], ['CapsLock']]);
		assert.deepEqual(heldOn(ISO, fourth), [['Backslash'], ['IntlBackslash']]);
		assert.deepEqual(heldOn(ERGODOX, fourth), [['Backslash'], ['LeftOuterHome']]);
	}
});

check("the board's first key may hold a modifier", () => {
	assert.equal(key('Backquote'), 0);
	const modifiers = {
		...MODIFIERS,
		mod4: { label: 'Mod 4', for_left_hand: ['Quote'], for_right_hand: ['Backquote'] }
	};
	const compiled = compile({ KeyJ: onLevel(4, 'r') }, { levels: LEVELS, modifiers });
	assert.deepEqual(compiled.best.get('r').held, [0]);
});

check('a tap-hold key types nothing on the level it holds itself', () => {
	const modifiers = {
		...MODIFIERS,
		mod4: {
			label: 'Mod 4',
			for_left_hand: ['KeyF'],
			for_right_hand: ['KeyF'],
			tap_keys: ['KeyF']
		}
	};
	const row = onLevel(4, 'm');
	row[0] = 'f';
	const compiled = compile({ KeyF: row, KeyD: onLevel(4, 'n') }, { levels: LEVELS, modifiers });
	assert.deepEqual([...compiled.ways.keys()].sort(), ['f', 'n']);
	assert.deepEqual(compiled.best.get('n').held, [key('KeyF')]);
});

// ===============================
// ======= 4/ Named levels =======
// ===============================

check('levelsOf() names the default four levels', () => {
	const layout = engine.layoutFromRows({ id: 'test', rows: {} });
	assert.deepEqual(engine.levelsOf(layout), [
		{ id: 'base', shift: false, hold: [], labels: [] },
		{ id: 'shift', shift: true, hold: [], labels: [] },
		{ id: 'altgr', shift: false, hold: ['altgr'], labels: ['AltGr'] },
		{ id: 'shift_altgr', shift: true, hold: ['altgr'], labels: ['AltGr'] }
	]);
	// A copy: a page may change what it was given.
	engine.levelsOf(layout)[2].hold.push('changed');
	assert.deepEqual(engine.levelsOf(layout)[2].hold, ['altgr']);
});

check("levelsOf() names a layout's own levels with its modifiers' labels", () => {
	const layout = engine.layoutFromRows({
		id: 'test',
		rows: {},
		levels: LEVELS,
		modifiers: { ...MODIFIERS, altgr: { ...MODIFIERS.altgr, label: 'Alt droite' } }
	});
	assert.deepEqual(engine.levelsOf(layout), [
		{ id: 'base', shift: false, hold: [], labels: [] },
		{ id: 'shift', shift: true, hold: [], labels: [] },
		{ id: 'altgr', shift: false, hold: ['altgr'], labels: ['Alt droite'] },
		{ id: 'shift_altgr', shift: true, hold: ['altgr'], labels: ['Alt droite'] },
		{ id: 'mod4', shift: false, hold: ['mod4'], labels: ['Mod 4'] },
		{ id: 'both', shift: true, hold: ['mod3', 'mod4'], labels: ['Mod 3', 'Mod 4'] }
	]);
});
