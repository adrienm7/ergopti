// tools/test/analyzer-formats/layout_formats.read_dof.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading an Oxeylyzer DOF
 * DESCRIPTION:
 * Boards, anchors, layers, word keys and what a DOF cannot carry.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

const dof = (main, extra = {}) => F.fromDof({ board: 'ortho', layers: { main }, ...extra });
const cells = (result, code) => result.layout.rows[code];

// ====================================
// ======= 1/ Keys ====================
// ====================================

/** The kinds of key and the made Shift layer. */
function keyKinds() {
	// The kinds of key, on the ortho board anchored at its top left.
	const kinds = dof([
		'a ~ * \\~ \\* #th \\#x \\@y \\&z a#b',
		'8 1 [ word @ & # x\\#y SPC Tab',
		'@nav &mg SPACE'
	]);
	const base = (code) => cells(kinds, code)?.[0];
	assert.deepStrictEqual(
		['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP'].map(base),
		['a', undefined, undefined, '~', '*', 'th', '#x', '@y', '&z', 'a#b']
	);
	assert.deepStrictEqual(
		['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG', 'KeyH', 'KeyJ', 'KeyK', 'KeyL'].map(base),
		['8', '1', '[', 'word', '@', '&', '#', 'x\\#y', ' ']
	);
	// The Shift layer libdof makes: shifted symbols, else upper case (8 stays 8).
	assert.deepStrictEqual(
		['KeyQ', 'KeyA', 'KeyS', 'KeyD', 'KeyF'].map((code) => cells(kinds, code)[1]),
		['A', '8', '!', '{', 'WORD']
	);
	assert.equal(cells(kinds, 'KeyL')[1], null);
	assert.equal(cells(kinds, 'Semicolon'), undefined);
	assert.equal(cells(kinds, 'KeyZ'), undefined);
	assert.equal(cells(kinds, 'KeyC')[0], ' ');
	assert.deepStrictEqual(kinds.unmapped, [
		{ what: 'special', detail: 'Semicolon: Tab' },
		{ what: 'special', detail: 'KeyZ: @nav' },
		{ what: 'rule', detail: '&mg' }
	]);
	assert.equal(kinds.layout.name, 'DOF layout');
	assert.equal(kinds.layout.id, 'dof_layout');
	assert.equal(kinds.layout.fingering, 'standard');
	assert.deepStrictEqual(cells(kinds, 'Space'), [' ', null, null, null]);
	for (const name of ['', 4])
		assert.equal(dof(['a'], { name }).layout.name, 'DOF layout', String(name));
	assert.equal(dof(['a'], { name: 'N', fingering: 'angle' }).layout.name, 'N');
	assert.equal(dof(['a'], { fingering: 'angle' }).layout.fingering, 'angle');
}

// ====================================
// ======= 2/ Placement ===============
// ====================================

/** Anchors, layers and what falls off the board. */
function placement() {
	// Off the board: characters are reported, keys that type nothing are not.
	const off = dof(['a b c d e f g h i j m', '', '&r &r', 'tab @x space', 'q', 'z']);
	assert.deepStrictEqual(off.unmapped, [
		{ what: 'key', detail: '0:10 (m)' },
		{ what: 'rule', detail: '&r' },
		{ what: 'key', detail: '4:0 (q)' },
		{ what: 'key', detail: '5:0 (z)' }
	]);
	// A blank row places nothing.
	assert.equal(cells(off, 'KeyA'), undefined);

	// The anchor moves the block; a layer goes to its level.
	const layered = dof(['a'], {
		anchor: [1, 1],
		layers: {
			main: ['a ~'],
			shift: ['b ~'],
			altgr: ['c d'],
			shift_altgr: ['e'],
			nav: ['x']
		}
	});
	assert.deepStrictEqual(cells(layered, 'KeyS'), ['a', 'b', 'c', 'e']);
	assert.deepStrictEqual(cells(layered, 'KeyD'), [null, null, 'd', null]);
	assert.deepStrictEqual(layered.unmapped, [{ what: 'layer', detail: 'nav' }]);
	// The made Shift layer follows the anchor too.
	assert.deepStrictEqual(cells(dof(['a'], { anchor: [1, 1] }), 'KeyS'), ['a', 'A', null, null]);

	// The ANSI board's own anchor, and its space bar.
	const ansi = F.fromDof({ board: 'ANSI', layers: { main: ['q', '', '', '~ ~ x'] } });
	assert.equal(cells(ansi, 'KeyQ')[0], 'q');
	assert.deepStrictEqual(cells(ansi, 'Space'), ['x', 'X', null, null]);
	const spaceAltgr = F.fromDof({
		board: 'ansi',
		layers: { main: ['q'], altgr: ['', '', '', '~ ~ y'] }
	});
	assert.deepStrictEqual(cells(spaceAltgr, 'Space'), [' ', null, 'y', null]);
}

// ====================================
// ======= 3/ Boards ==================
// ====================================

/** Rules, relative boards and unsupported boards. */
function rulesAndBoards() {
	// Combos and magic rules are named once each; what holds no rules is passed over.
	const rules = dof(['a'], {
		combos: { one: { 'a b': 'c' }, two: null, three: 'no' },
		magic: { mg: { a: 'b', c: 'd' } }
	});
	assert.deepStrictEqual(rules.unmapped, [
		{ what: 'rule', detail: 'a b' },
		{ what: 'rule', detail: '&mg' }
	]);
	assert.deepStrictEqual(dof(['a'], { combos: null, magic: 'x' }).unmapped, []);

	// A relative board of a preset's shape is that preset, anchored at its top left.
	const row = (count) => `0.5 ${'1.5k '.repeat(count - 1)}k 2`;
	const relative = F.fromDof({
		board: [14, 14, 13, 12, 8].map(row),
		layers: { main: ['a', 'b c'] }
	});
	assert.equal(cells(relative, 'Backquote')[0], 'a');
	assert.equal(cells(relative, 'KeyQ')[0], 'c');
	for (const board of [[row(3)], [14, 14, 13, 12].map(row), [5]])
		assert.throws(() => F.fromDof({ board, layers: { main: ['a'] } }), {
			code: 'format_unsupported_board',
			detail: 'custom'
		});
	assert.throws(() => F.fromDof({ board: 'moon', layers: { main: [] } }), {
		code: 'format_unsupported_board',
		detail: 'moon'
	});
	assert.throws(() => F.fromDof({ board: 3, layers: { main: [] } }), {
		code: 'format_invalid',
		detail: 'board'
	});
}

// ====================================
// ======= 4/ Refusals ================
// ====================================

/** Damaged documents and blank rows. */
function damaged() {
	// Damaged documents say where.
	const refused = [
		[null, 'layers'],
		[{}, 'layers'],
		[{ layers: 'x' }, 'layers'],
		[{ layers: null }, 'layers'],
		[{ layers: {} }, 'layers.main'],
		[{ layers: { main: 'a' } }, 'layers.main'],
		[{ board: 'ortho', layers: { main: ['a', 3] } }, 'layers.main[1]'],
		[{ board: 'ortho', layers: { main: ['a'], shift: 'A' } }, 'layers.shift'],
		[{ board: 'ortho', layers: { main: ['a'], altgr: [null] } }, 'layers.altgr[0]']
	];
	for (const anchor of ['00', [0], [0, 0, 0], [0.5, 0], [0, -1], { length: 2 }, null])
		refused.push([{ board: 'ortho', anchor, layers: { main: ['a'] } }, 'anchor']);
	for (const [json, detail] of refused)
		assert.throws(() => F.fromDof(json), { code: 'format_invalid', detail }, JSON.stringify(json));

	// A row of blanks places nothing, and a row off the board gets no made Shift.
	const blank = dof(['   ', '', '', '', 'q']);
	assert.deepStrictEqual(Object.keys(blank.layout.rows), ['Space']);
	// Only a word ending in « k » is a key of a relative board.
	const noted = F.fromDof({
		board: [14, 14, 13, 12, 8].map((count) => `${'k '.repeat(count)}k2`),
		layers: { main: ['a'] }
	});
	assert.equal(cells(noted, 'Backquote')[0], 'a');
}

module.exports = async () => {
	keyKinds();
	placement();
	rulesAndBoards();
	damaged();
};
