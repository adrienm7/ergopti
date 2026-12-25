// tools/test/analyzer-formats/layout_formats.source.test.cjs

/**
 * ==============================================================================
 * MODULE: Ergopti Source Writing and Reading Behaviour
 * DESCRIPTION:
 * A layout's level names and what four levels cannot carry, the source
 * document toSource writes and the levels of its own a source holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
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

// ===============================
// ======= 1/ Level words ========
// ===============================

function levels() {
	same(F.levelLabels({ rows: {} }), ['', 'Shift', 'AltGr', 'Shift+AltGr']);
	same(F.levelLabels(neo(NEO_LEVELS, {})), [
		'',
		'Shift',
		'Mod3',
		'Shift+Mod3',
		'Mod4',
		'Mod3+Mod4'
	]);

	const losses = (layout, written) => {
		const out = [];
		F.levelLosses(layout, out, written);
		return out;
	};
	const lost = (what, detail) => ({ what, detail });
	same(losses({ rows: { KeyA: ['a', 'A', 'b', 'c'] } }), [], 'no level of its own, no loss');
	const full = neo(NEO_LEVELS, {
		KeyA: row('a', 'A', 'x', null, 'y', null),
		KeyB: row('b', 'B', null, 'z', null, 'w')
	});
	same(losses(full), [
		lost('level_as_altgr', 'Mod3'),
		lost('level_as_altgr', 'Shift+Mod3'),
		lost('layer', 'Mod4'),
		lost('layer', 'Mod3+Mod4')
	]);
	// Levels that type nothing are not named.
	same(losses(neo(NEO_LEVELS, { KeyA: row('a', 'A') })), []);
	same(losses(full, 6), [lost('level_as_altgr', 'Mod3'), lost('level_as_altgr', 'Shift+Mod3')]);
	same(losses(full, 3), [
		lost('level_as_altgr', 'Mod3'),
		lost('layer', 'Shift+Mod3'),
		lost('layer', 'Mod4'),
		lost('layer', 'Mod3+Mod4')
	]);
	// A third level that holds AltGr itself is where the format puts it.
	const altgr = [
		NEO_LEVELS[0],
		NEO_LEVELS[1],
		{ id: 'a', hold: ['altgr'] },
		{ id: 'sa', shift: true, hold: ['altgr'] },
		NEO_LEVELS[4]
	];
	same(losses(neo(altgr, { KeyA: ['a', 'A', 'x', 'y', 'z'] })), [lost('layer', 'Mod4')]);
	const none = [NEO_LEVELS[0], NEO_LEVELS[1], { id: 'n' }, { id: 'm', shift: true }];
	same(losses(neo(none, { KeyA: ['a', 'A', 'x', 'y'] })), []);
	const mixed = [
		NEO_LEVELS[0],
		NEO_LEVELS[1],
		{ id: 'am', hold: ['altgr', 'mod3'] },
		{ id: 'sam', shift: true, hold: ['altgr', 'mod3'] }
	];
	same(losses(neo(mixed, { KeyA: ['a', 'A', 'x', null] })), [lost('level_as_altgr', 'AltGr+Mod3')]);
}

// ==================================
// ======= 2/ Source writing ========
// ==================================

function writing() {
	const layout = {
		id: 'My Layout',
		name: 'Mine',
		rows: {
			KeyA: ['a', 'A', { dead: 'Acute' }, null],
			KeyB: [null, { dead: '1dk' }, null, { dead: 'x' }],
			KeyC: [null, null, null, { dead: 'X' }],
			KeyD: [null, null, null, { dead: 'x!' }],
			KeyE: [null, null, null, null]
		},
		dead: {
			Acute: {
				' ': '´',
				a: 'á',
				'dead:Acute': '¨',
				'dead:1dk': { dead: 'circ' },
				b: { dead: 'x' }
			},
			'1dk': { ' ': { dead: 'Acute' }, c: 'ç' }
		},
		command: { KeyA: 'q' }
	};
	const doc = F.toSource(layout);
	assert.equal(doc.modifiers, undefined);
	same(
		[doc.format, doc.version, doc.layout, doc.physical],
		['ergopti-layout', 1, { id: 'my_layout', name: 'Mine' }, { base: 'iso' }]
	);
	same(doc.layers, [
		{ id: 'base', required: [], optional: [], keys: { KeyA: { text: 'a' } } },
		{
			id: 'shift',
			required: ['shift'],
			optional: [],
			keys: { KeyA: { text: 'A' }, KeyB: { dead_key: 'dead_1dk' } }
		},
		{ id: 'altgr', required: ['alt_right'], optional: [], keys: { KeyA: { dead_key: 'acute' } } },
		{
			id: 'shift_altgr',
			required: ['alt_right', 'shift'],
			optional: [],
			keys: {
				KeyB: { dead_key: 'x' },
				KeyC: { dead_key: 'x_2' },
				KeyD: { dead_key: 'x_3' }
			}
		},
		{ id: 'command', required: ['meta'], optional: [], keys: { KeyA: { text: 'q' } } }
	]);
	same(doc.dead_keys, [
		{
			id: 'acute',
			terminator: '´',
			rules: [
				{ input: 'a', text: 'á' },
				{ input_dead_key: 'acute', text: '¨' },
				{ input_dead_key: 'dead_1dk', next: 'circ' },
				{ input: 'b', next: 'x' }
			]
		},
		{ id: 'dead_1dk', terminator: '', rules: [{ input: 'c', text: 'ç' }] },
		{ id: 'x', terminator: '', rules: [] },
		{ id: 'x_2', terminator: '', rules: [] },
		{ id: 'x_3', terminator: '', rules: [] },
		{ id: 'circ', terminator: '', rules: [] }
	]);
}

function writingEmptyAndOwn() {
	// Empty layers go, the base stays; no command layer without shortcuts.
	const empty = F.toSource({ id: '9', rows: {}, dead: {}, command: {} });
	same(empty.layout, { id: 'layout_9', name: '9' });
	same(empty.layers, [{ id: 'base', required: [], optional: [], keys: {} }]);
	same(empty.dead_keys, []);

	// Levels of its own: every layer stays, each modifier on every key holding it.
	const own = F.toSource(neo(NEO_LEVELS, { KeyA: row('a') }));
	same(own.modifiers, [
		{ id: 'mod3', mode: 'held', keys: ['CapsLock', 'Backslash'] },
		{ id: 'mod4', mode: 'held', keys: ['IntlBackslash', 'AltRight'] },
		{ id: 'altgr', mode: 'held', keys: ['AltRight'] }
	]);
	same(
		own.layers.map((layer) => [layer.id, layer.required, Object.keys(layer.keys)]),
		[
			['base', [], ['KeyA']],
			['shift', ['shift'], []],
			['mod3', ['mod3'], []],
			['shift_mod3', ['mod3', 'shift'], []],
			['mod4', ['mod4'], []],
			['mod3_mod4', ['mod3', 'mod4'], []]
		]
	);
}

// =====================================
// ======= 3/ Levels of a source =======
// =====================================

function holdSets() {
	const doc = (layers, modifiers = [held('mod3'), held('mod4')]) => ({ modifiers, layers });
	assert.equal(F.sourceHoldSets({ layers: [] }), null);
	assert.equal(F.sourceHoldSets(doc([layer('m', ['mod3'], A)], [])), null);
	assert.equal(
		F.sourceHoldSets(doc([layer('m', ['mod3'], A)], [{ id: 'mod3', mode: 'toggle' }])),
		null
	);
	assert.equal(F.sourceHoldSets({ modifiers: [held('mod3')] }), null);
	// Right Alt alone is not a level of its own.
	assert.equal(F.sourceHoldSets(doc([layer('r', ['alt_right'], A)])), null);
	// Neither is a modifier layer that types nothing.
	assert.equal(
		F.sourceHoldSets(
			doc([
				layer('m', ['mod3'], { KeyA: { action: 'undo' } }),
				layer('n', ['mod3'], {}),
				{ id: 'o', required: ['mod3'], optional: [] }
			])
		),
		null
	);

	const found = F.sourceHoldSets(
		doc([
			layer('base', [], A),
			layer('opt', ['mod3'], A, { optional: ['shift'] }),
			layer('alt', ['mod3'], A, { alternatives: [{ required: [], optional: [] }] }),
			layer('unknown', ['mod9'], A),
			layer('unknown2', ['mod3', 'mod9'], A),
			layer('shift', ['shift'], A),
			layer('altgr', ['alt'], A),
			layer('dead', ['shift', 'mod4'], { KeyA: { action: 'x' }, KeyB: { dead_key: 'd' } }),
			layer('text', ['alt_right', 'mod3'], { KeyA: { action: 'x' }, KeyB: { text: 't' } }),
			layer('first', ['mod3'], A),
			layer('second', ['mod3'], A),
			layer('both', ['mod4', 'mod3'], A, { alternatives: [] }),
			layer('both2', ['mod3', 'mod4'], A)
		])
	);
	same(found.sets, [['altgr'], ['mod4'], ['altgr', 'mod3'], ['mod3'], ['mod3', 'mod4']]);
	same(
		Array.from(found.layers, ([shape, l]) => [shape, l.id]),
		[
			['0|', 'base'],
			['1|', 'shift'],
			['0|altgr', 'altgr'],
			['1|mod4', 'dead'],
			['0|altgr+mod3', 'text'],
			['0|mod3', 'first'],
			['0|mod3+mod4', 'both']
		]
	);
}

function multiModifierSets() {
	const doc = (layers) => ({ modifiers: [held('mod3'), held('mod4')], layers });
	// One modifier of the layout's own among others makes a level of its own.
	const alone = F.sourceHoldSets(doc([layer('am', ['alt_right', 'mod3'], A)]));
	same(alone.sets, [['altgr', 'mod3']]);
	// A set reached with and without Shift is listed once.
	const twice = F.sourceHoldSets(
		doc([layer('a', ['mod3', 'mod4'], A), layer('b', ['shift', 'mod4', 'mod3'], A)])
	);
	same(twice.sets, [['mod3', 'mod4']]);
}

module.exports = async () => {
	levels();
	writing();
	writingEmptyAndOwn();
	holdSets();
	multiModifierSets();
};
