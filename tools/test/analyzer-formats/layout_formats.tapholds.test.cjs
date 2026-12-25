// tools/test/analyzer-formats/layout_formats.tapholds.test.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Analysis Behaviour
 * DESCRIPTION:
 * A source's tap-holds as the analysis reads them: a held layer that types is a
 * level held by those keys, a held own modifier takes the key, and each such
 * key types its tap when tapped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { formats, plain } = require('./layout_formats.writers_fixtures.cjs');

const F = formats();
const same = (actual, expected, what) => assert.deepStrictEqual(plain(actual), expected, what);

const FINGERING = { CapsLock: 'lp', Space: 'rt', AltRight: 'rt', AltLeft: 'lt', KeyA: 'lp' };
const four = () => ({
	id: 'f',
	rows: {
		KeyA: ['a', 'A', null, null],
		KeyB: ['b', null, null, null],
		Space: [' ', null, null, null]
	},
	dead: {}
});
const mod = (hold_modifier, key, tap) => ({ key, hold_modifier, ...(tap ? { tap } : {}) });
const held = (hold_layer, key, tap) => ({ key, hold_layer, ...(tap ? { tap } : {}) });

function unchanged() {
	const layout = four();
	const unchangedBy = (doc, what) =>
		assert.equal(F.withTapHolds(layout, doc, FINGERING), layout, what);
	unchangedBy({}, 'no tap-hold');
	unchangedBy({ tap_holds: [] }, 'empty list');
	unchangedBy(
		{ tap_holds: [{ hold_layer: 'nav' }], layers: [{ id: 'nav', keys: { KeyA: { text: '1' } } }] },
		'a tap-hold without a key'
	);
	const leveled = { id: 'l', levels: [{ id: 'base' }], modifiers: {}, rows: {}, dead: {} };
	assert.equal(
		F.withTapHolds(leveled, { tap_holds: [mod('shift', 'CapsLock')] }, FINGERING),
		leveled,
		'Shift on levels of its own'
	);
	unchangedBy({ tap_holds: [mod('shift', 'CapsLock')] }, 'Shift has no level');
	unchangedBy({ tap_holds: [mod('alt_right', 'CapsLock')] }, 'AltGr with no held layer');
	unchangedBy({ tap_holds: [held('nav', 'CapsLock')] }, 'a layer the source lacks');
	unchangedBy(
		{ tap_holds: [held('nav', 'CapsLock')], layers: [{ id: 'nav' }] },
		'a layer without keys'
	);
	unchangedBy(
		{
			tap_holds: [held('nav', 'CapsLock')],
			layers: [
				{ id: 'nav', keys: { KeyA: { action: 'x' }, KeyB: { text: '' }, KeyC: { magic: 'm' } } }
			]
		},
		'a layer that types nothing'
	);
}

/** Tap-holds on layers of every kind of name, typing and not. */
function heldDocument() {
	return {
		tap_holds: [
			held('Nav Layer', 'CapsLock', { key: 'Space' }),
			held('Nav Layer', 'CapsLock', { key: 'Space' }),
			held('Nav Layer', 'AltRight', { text: 'é' }),
			held('nav-layer', 'AltLeft', { text: '', key: 'KeyA' }),
			held('--⇧ Sym!', 'KeyT', { text: 'x', magic: 'm' }),
			held('⇧', 'KeyU'),
			held('empty', 'KeyV'),
			held('nav.layer', 'KeyW', { key: 'Nowhere' }),
			held('nav layer ', 'KeyZ')
		],
		layers: [
			{
				id: 'Nav Layer',
				keys: {
					KeyA: { text: '←' },
					KeyB: { dead_key: 'acute' },
					KeyJ: { text: 'j' },
					KeyK: { magic: 'm', text: 'no' },
					KeyL: { repeat: 1, text: 'no' },
					KeyM: { text: '' },
					KeyO: { action: 'undo' }
				}
			},
			{ id: 'nav-layer', keys: { KeyA: { text: '1' } } },
			{ id: '--⇧ Sym!', keys: { KeyA: { text: '2' } } },
			{ id: '⇧', keys: { KeyA: { text: '3' } } },
			{ id: 'empty', keys: {} },
			{ id: 'nav.layer', keys: { KeyA: { text: '4' } } },
			{ id: 'nav layer ', keys: { KeyA: { text: '5' } } },
			{ id: 'unheld', keys: { KeyA: { text: '6' } } }
		]
	};
}

function layersHeld() {
	const layout = four();
	layout.rows.KeyZ = [];
	layout.rows.KeyC = [null, null, null, null];
	const doc = heldDocument();
	const out = F.withTapHolds(layout, doc, FINGERING);
	assert.notEqual(out, layout);
	same(out.levels.slice(0, 4), [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'altgr', hold: ['altgr'] },
		{ id: 'shift_altgr', shift: true, hold: ['altgr'] }
	]);
	const names = [
		'hold_nav_layer',
		'hold_nav_layer_2',
		'hold_sym',
		'hold_layer',
		'hold_nav_layer_3',
		'hold_nav_layer_4'
	];
	same(
		out.levels.slice(4),
		names.map((name) => ({ id: name, hold: [name] }))
	);
	same(Object.keys(out.modifiers), ['altgr', ...names]);
	same(out.modifiers.altgr, {
		label: 'AltGr',
		for_left_hand: ['AltRight'],
		for_right_hand: ['AltRight']
	});
	same(out.modifiers.hold_nav_layer, {
		label: 'Nav Layer',
		for_left_hand: ['AltRight', 'CapsLock'],
		for_right_hand: ['CapsLock', 'AltRight'],
		tap_keys: ['CapsLock', 'AltRight']
	});
	heldCells(out);
	// The layout read from the source is not changed.
	same(layout.rows.KeyA, ['a', 'A', null, null]);
	assert.equal(layout.levels, undefined);
}

function heldCells(out) {
	const none = (length) => Array(length).fill(null);
	// Base, Shift, AltGr, Shift+AltGr, then one cell per held layer.
	same(out.rows.KeyA, ['a', 'A', null, null, '←', '1', '2', '3', '4', '5']);
	same(out.rows.KeyB, ['b', null, null, null, { dead: 'acute' }, ...none(5)]);
	same(out.rows.KeyJ, [...none(4), 'j', ...none(5)]);
	same(out.rows.Space, [' ', ...none(9)]);
	// Tapped: the tap's text, else the base of the key it taps, else of itself.
	same(out.rows.CapsLock, [' ', ...none(9)]);
	same(out.rows.AltRight, ['é', ...none(9)]);
	// A tap text that types nothing, a key with no base and a tap with none
	// leave no cell, and an empty row is dropped.
	for (const code of ['AltLeft', 'KeyT', 'KeyU', 'KeyW', 'KeyK', 'KeyL', 'KeyM', 'KeyO', 'KeyC'])
		assert.equal(out.rows[code], undefined, code);
	assert.equal(out.rows.KeyZ, undefined, 'a base row holding nothing');
}

function ownModifiers() {
	const source = {
		id: 'n',
		levels: [{ id: 'base' }, { id: 'shift' }, { id: 'm' }, { id: 'sm' }, { id: 'hold_x' }],
		modifiers: {
			mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['Backslash'] },
			altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			hold_nav: {
				label: 'old',
				for_left_hand: ['KeyQ'],
				for_right_hand: ['KeyQ'],
				tap_keys: ['KeyQ']
			}
		},
		rows: { KeyA: ['a', null, null, null, null], Space: [' ', '_', null, null, null] },
		dead: {}
	};
	const before = JSON.stringify(source);
	const out = F.withTapHolds(
		source,
		{
			tap_holds: [
				mod('mod3', 'CapsLock', { text: 'e' }),
				mod('mod3', 'Space'),
				mod('alt', 'AltLeft', { key: 'KeyA' }),
				mod('nothing', 'KeyF'),
				held('x', 'KeyG'),
				held('nav', 'KeyH')
			],
			layers: [
				{ id: 'x', keys: { KeyA: { text: '1' } } },
				{ id: 'nav', keys: { KeyA: { text: '2' } } }
			]
		},
		FINGERING
	);
	assert.equal(JSON.stringify(source), before, 'the source layout is left alone');
	// A name a level or a modifier already has is renumbered.
	same(Object.keys(out.modifiers), ['mod3', 'altgr', 'hold_nav', 'hold_x_2', 'hold_nav_2']);
	same(out.modifiers.mod3, {
		label: 'Mod3',
		for_left_hand: ['CapsLock', 'Space'],
		for_right_hand: ['Backslash', 'CapsLock', 'Space'],
		tap_keys: ['CapsLock', 'Space']
	});
	same(out.modifiers.altgr, {
		label: 'AltGr',
		for_left_hand: ['AltRight', 'AltLeft'],
		for_right_hand: ['AltRight', 'AltLeft'],
		tap_keys: ['AltLeft']
	});
	same(out.modifiers.hold_nav.tap_keys, ['KeyQ']);
	same(out.rows.CapsLock, ['e', null, null, null, null, null, null]);
	// A tapped key keeps what its other levels type.
	same(out.rows.Space, [' ', '_', null, null, null, null, null]);
	same(out.rows.AltLeft, ['a', null, null, null, null, null, null]);
	assert.equal(out.rows.KeyF, undefined);

	// A held modifier alone is enough on a layout with levels of its own.
	const alone = F.withTapHolds(source, { tap_holds: [mod('alt_right', 'AltLeft')] }, FINGERING);
	assert.notEqual(alone, source);
	same(alone.modifiers.altgr.tap_keys, ['AltLeft']);
	same(alone.levels.length, 5);
}

function namesAndHands() {
	// Runs of other characters are one « _ »; the other hand's key comes first.
	const out = F.withTapHolds(
		four(),
		{
			tap_holds: [held('a - b', 'AltRight'), held('a - b', 'CapsLock')],
			layers: [{ id: 'a - b', keys: { KeyA: { text: '1' } } }]
		},
		FINGERING
	);
	same(out.modifiers.hold_a_b.for_right_hand, ['CapsLock', 'AltRight']);
	same(out.modifiers.hold_a_b.for_left_hand, ['AltRight', 'CapsLock']);
}

module.exports = async () => {
	unchanged();
	layersHeld();
	ownModifiers();
	namesAndHands();
};
