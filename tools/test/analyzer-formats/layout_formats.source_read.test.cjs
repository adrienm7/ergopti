// tools/test/analyzer-formats/layout_formats.source_read.test.cjs

/**
 * ==============================================================================
 * MODULE: Ergopti Source Reading Behaviour
 * DESCRIPTION:
 * The layout fromSource reads from a source with levels of its own, the one
 * fromTextLevels reads from any source, and the repeat and magic keys
 * contextFromSource reads from any source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	DATA,
	formats,
	plain,
	NEO_LEVELS,
	neo,
	row,
	layer,
	held,
	A
} = require('./layout_formats.writers_fixtures.cjs');

const F = formats();
const same = (actual, expected, what) => assert.deepStrictEqual(plain(actual), expected, what);

// ===================================
// ======= 1/ Source reading =========
// ===================================

const FINGERING = { CapsLock: 'lp', Backslash: 'rp', AltRight: 'rt', KeyK: 'rm', KeyA: 'lp' };
const CODES = ['KeyA', 'KeyB', 'KeyC', 'CapsLock', 'Backslash', 'AltRight', 'KeyE', 'KeyK'];

/** A source with a level of its own, shortcuts and dead keys. */
function sourceDocument() {
	return {
		layout: { id: 'src', name: 'Source' },
		modifiers: [held('mod3', ['CapsLock', 'Backslash'])],
		layers: [
			layer('base', [], {
				KeyA: { text: 'a' },
				KeyB: { dead_key: 'acute' },
				KeyC: { magic: 'm', text: 'no' },
				KeyE: { repeat: 1, text: 'no' },
				KeyK: { action: 'undo' },
				CapsLock: { text: 'ignored' },
				AltRight: { text: 'ignored' }
			}),
			layer('sym', ['mod3'], { KeyA: { text: '' }, KeyB: { text: 'b' } }),
			layer('ctrl', ['meta', 'shift'], { KeyA: { text: 'w' } }),
			layer('shortcuts', ['meta'], {
				KeyA: { text: 'q' },
				KeyB: { text: 'z' },
				KeyK: { text: 'k' },
				KeyC: { dead_key: 'acute' }
			}),
			layer('greek', ['alt_right', 'mod3'], { KeyA: { text: 'g' } })
		],
		dead_keys: [
			{
				id: 'acute',
				terminator: '´',
				rules: [
					{ input: 'a', text: 'á' },
					{ input_dead_key: 'acute', text: '¨' },
					{ input: 'b', next: 'other' }
				]
			},
			{ id: 'other', terminator: '', rules: [] }
		]
	};
}

function reading() {
	const layout = F.fromSource(sourceDocument(), FINGERING, CODES);
	same(Object.keys(layout), ['id', 'name', 'rows', 'dead', 'command', 'levels', 'modifiers']);
	same([layout.id, layout.name], ['src', 'Source']);
	same(layout.levels, [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'sym', hold: ['mod3'] },
		{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
		{ id: 'greek', hold: ['altgr', 'mod3'] }
	]);
	same(layout.modifiers, {
		mod3: {
			label: 'Mod3',
			for_left_hand: ['Backslash', 'CapsLock'],
			for_right_hand: ['CapsLock', 'Backslash']
		},
		altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] }
	});
	same(layout.rows, {
		KeyA: ['a', null, null, null, 'g'],
		KeyB: [{ dead: 'acute' }, null, 'b', null, null]
	});
	same(layout.dead, {
		acute: { a: 'á', 'dead:acute': '¨', b: { dead: 'other' }, ' ': '´' },
		other: {}
	});
	// Only a shortcut of a key that types, differing from its base, is kept.
	same(layout.command, { KeyA: 'q', KeyB: 'z' });
	assert.equal(typeof layout.command.KeyB, 'string');
}

function readingModifiers() {
	// A declared AltGr keeps its own keys and is labelled by its id.
	const declared = F.fromSource(
		{
			layout: { id: 'd' },
			modifiers: [held('altgr', ['KeyK']), held('mod3', ['CapsLock'])],
			layers: [
				layer('base', [], { KeyA: { text: 'a' }, KeyK: { text: 'k' } }),
				layer('m', ['mod3', 'alt_right'], A),
				layer('s', ['meta'], { KeyA: { text: 'a' } })
			]
		},
		FINGERING,
		CODES
	);
	same(declared.modifiers.altgr, {
		label: 'Altgr',
		for_left_hand: ['KeyK'],
		for_right_hand: ['KeyK']
	});
	same(Object.keys(declared.rows), ['KeyA']);
	same([declared.name, declared.dead, declared.command], ['d', {}, {}]);

	// A source without a shortcut layer has no shortcut of its own.
	const bare = F.fromSource(
		{
			layout: { id: 'b' },
			modifiers: [held('mod3', ['CapsLock'])],
			layers: [layer('m', ['mod3'], A)]
		},
		{},
		['KeyA']
	);
	same(bare.levels, [
		{ id: '' },
		{ id: 'shift', shift: true },
		{ id: 'm', hold: ['mod3'] },
		{ id: 'shift_mod3', shift: true, hold: ['mod3'] }
	]);
	same(bare.rows, { KeyA: [null, null, 'a', null] });
	same(bare.command, {});
	same(bare.modifiers.mod3.for_left_hand, ['CapsLock']);

	// An empty level whose made-up name a layer already has is renamed.
	const clash = F.fromSource(
		{
			layout: { id: 'c' },
			modifiers: [held('mod3', ['CapsLock']), held('mod4', ['KeyK'])],
			layers: [
				layer('shift_mod3', [], A),
				layer('level_2', ['shift'], A),
				layer('m3', ['mod3'], A),
				layer('shift_mod3', ['mod4'], A)
			]
		},
		{},
		['KeyA']
	);
	same(
		clash.levels.map((level) => level.id),
		['shift_mod3', 'level_2', 'm3', 'level_3', 'shift_mod3_2']
	);

	assert.throws(
		() => F.fromSource({ layout: { id: 'x' }, layers: [] }, {}, []),
		(error) => error.code === 'format_invalid' && error.detail === 'no level of its own'
	);
}

function readingBack() {
	// The keys of the other hand come first, whatever order the source states;
	// a shortcut that is not a text is none; each level holds its own list.
	const swapped = F.fromSource(
		{
			layout: { id: 's' },
			modifiers: [held('mod3', ['Backslash', 'CapsLock'])],
			layers: [
				layer('base', [], A),
				layer('m', ['mod3'], A),
				layer('s', ['meta'], { KeyA: { dead_key: 'acute' } })
			]
		},
		FINGERING,
		['KeyA']
	);
	same(swapped.modifiers.mod3.for_right_hand, ['CapsLock', 'Backslash']);
	same(swapped.modifiers.mod3.for_left_hand, ['Backslash', 'CapsLock']);
	same(Object.keys(swapped.command), []);
	assert.notStrictEqual(swapped.levels[2].hold, swapped.levels[3].hold);

	// What toSource writes, fromSource reads back.
	const sent = neo(NEO_LEVELS, {
		KeyA: row('a', 'A', 'x', 'X', 'y', 'w'),
		KeyB: row('b', { dead: 'acute' })
	});
	sent.dead = { acute: { b: 'x', ' ': '´' } };
	const back = F.fromSource(F.toSource(sent), FINGERING, ['KeyA', 'KeyB']);
	same(back.rows, sent.rows);
	same(back.dead, sent.dead);
	same(
		back.levels.map((level) => [level.id, level.hold || []]),
		NEO_LEVELS.map((level) => [level.id, level.hold || []])
	);
}

/** The rows and dead keys of a layout, each dead key named by its place in the list. */
function placed({ rows, dead = {} }) {
	const names = Object.keys(dead);
	const place = (cell) =>
		cell !== null && typeof cell === 'object' ? { dead: names.indexOf(cell.dead) } : cell;
	const filled = Object.entries(rows).filter(([, row]) => row.some((cell) => cell !== null));
	return {
		rows: Object.fromEntries(filled.map(([code, row]) => [code, row.map(place)])),
		dead: Object.values(dead).map((rules) =>
			Object.fromEntries(
				Object.entries(rules).map(([typed, made]) => [
					typed.startsWith('dead:') ? `dead:${names.indexOf(typed.slice(5))}` : typed,
					place(made)
				])
			)
		)
	};
}

/** The four text levels: a level left empty stays empty, and a dead key keeps its table. */
function textLevels() {
	const layout = F.fromTextLevels(sourceDocument());
	same(Object.keys(layout), ['id', 'name', 'rows', 'dead', 'command']);
	same([layout.id, layout.name], ['src', 'Source']);
	// The keys that hold a level of the source's own keep what they type alone.
	same(layout.rows, {
		KeyA: ['a', null, null, null],
		KeyB: [{ dead: 'acute' }, null, null, null],
		CapsLock: ['ignored', null, null, null],
		AltRight: ['ignored', null, null, null]
	});
	same(layout.dead, {
		acute: { a: 'á', 'dead:acute': '¨', b: { dead: 'other' }, ' ': '´' },
		other: {}
	});
	same(layout.command, { KeyA: 'q', KeyB: 'z' });

	// AltGr by either name, Caps Lock optional, a second combination, a level that serves two.
	const named = F.fromTextLevels({
		layout: { id: 'n' },
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }, { optional: ['caps_lock'] }),
			layer('s', ['shift'], { KeyA: { text: 'A' } }, { optional: ['caps_lock'] }),
			layer(
				'g',
				['mod3'],
				{ KeyA: { text: 'g' }, KeyB: { text: '' } },
				{ alternatives: [{ required: ['alt_right'], optional: ['shift'] }] }
			)
		]
	});
	same([named.name, named.rows], ['n', { KeyA: ['a', 'A', 'g', 'g'] }]);
	same(F.fromTextLevels({ layout: { id: 'e' } }).rows, {});

	// What toSource writes comes back whole, a key no Mac has included. A source
	// names its dead keys by identifiers, so each is followed by its place.
	for (const sent of DATA.layouts.filter((one) => !one.levels)) {
		const back = F.fromTextLevels(F.toSource(sent));
		same(placed(back), placed(sent), sent.id);
	}
}

// ========================================
// ======= 2/ Repeat and magic keys =======
// ========================================

function context() {
	const four = { rows: {} };
	const doc = {
		layers: [
			layer('base', [], {
				KeyA: { repeat: 1 },
				KeyB: { magic: 'm1', text: 't' },
				KeyC: { text: 'c' },
				KeyD: { repeat: 2, text: 'r' },
				KeyE: { magic: 'm2' }
			}),
			layer('s', ['shift'], { KeyA: { repeat: 3 } }),
			layer('g', ['alt'], { KeyA: { repeat: 4 } }),
			layer('sg', ['shift', 'alt'], { KeyA: { repeat: 5 } }),
			layer('meta', ['meta'], { KeyF: { repeat: 6 } }),
			layer('opt', [], { KeyG: { repeat: 7 } }, { optional: ['caps'] }),
			{ id: 'nokeys', required: [], optional: [] }
		],
		magic: [
			{ id: 'm1', rules: [{ after: 'q', types: 'u', extra: 1 }], fallback: '★' },
			{ id: 'm2', rules: [] },
			{ id: 'unused', rules: [] }
		]
	};
	const found = F.contextFromSource(doc, four);
	same(found.context, {
		KeyA: [{ repeat: 1 }, { repeat: 3 }, { repeat: 4 }, { repeat: 5 }],
		KeyB: [{ magic: 'm1', text: 't' }, null, null, null],
		KeyD: [{ repeat: 2, text: 'r' }, null, null, null],
		KeyE: [{ magic: 'm2' }, null, null, null]
	});
	same(found.magic, {
		m1: { rules: [{ after: 'q', types: 'u' }], fallback: '★' },
		m2: { rules: [], fallback: '' }
	});
	// Reading a source leaves it as it was.
	same(doc.layers[3].required, ['shift', 'alt']);
	assert.equal(F.contextFromSource({}, four), null);
	assert.equal(F.contextFromSource({ layers: [layer('b', [], A)] }, four), null);
	// A repeat key only: no magic table.
	same(F.contextFromSource({ layers: [layer('b', [], { KeyA: { repeat: 1 } })] }, four).magic, {});
	// Levels of its own are found by their layer's id, optional modifiers or not.
	const leveled = F.contextFromSource(
		{
			layers: [
				layer('mod3', ['mod3'], { KeyA: { repeat: 1 } }, { optional: ['caps'] }),
				layer('base', [], { KeyB: { repeat: 2 } }),
				layer('other', [], { KeyC: { repeat: 3 } })
			]
		},
		{ rows: {}, levels: NEO_LEVELS }
	);
	same(leveled.context, {
		KeyA: [null, null, { repeat: 1 }, null, null, null],
		KeyB: [{ repeat: 2 }, null, null, null, null, null]
	});
}

module.exports = async () => {
	reading();
	readingModifiers();
	readingBack();
	textLevels();
	context();
};
