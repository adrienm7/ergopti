// tools/test/test-editor-mutation-editormodel-references.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Reference Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the references to an id, the modifiers, the dead keys and the magic tables.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: {tools.test}/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	IO,
	M,
	letter,
	layer,
	source,
	layerless,
	edit,
	refused,
	magicTable
} = require('./lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model reference tests');

// =============================
// =============================
// ======= 1/ References =======
// =============================
// =============================

test('the places naming an id are found for its own kind only', () => {
	// One id in every namespace: a reference of another kind must not be counted.
	const doc = source({
		modifiers: [{ id: 'x', mode: 'held', keys: ['KeyN'] }],
		dead_keys: [
			{ id: 'x', terminator: '', rules: [{ input: 'a', next: 'x' }] },
			{
				id: 'y',
				terminator: '',
				rules: [
					{ input: 'a', text: 'b' },
					{ input: 'b', next: 'x' }
				]
			},
			{ id: 'z', terminator: '', rules: [{ input: 'a', next: 'y' }] }
		],
		magic: [{ id: 'x', fallback: '', rules: [] }],
		layers: [
			layer('base', [], {
				KeyA: { dead_key: 'x' },
				KeyB: { magic: 'x' },
				KeyC: { key: 'KeyD', modifiers: ['shift', 'x'] },
				KeyD: { text: 'x' },
				KeyE: { dead_key: 'y' }
			}),
			layer('x', ['x'], {}, { ansi_keys: { KeyF: { magic: 'x' } } }),
			{
				...layer('opt', ['shift'], {}, { platform_keys: { linux: { KeyG: { dead_key: 'x' } } } }),
				optional: ['x']
			}
		],
		keys: {
			KeyH: { caps_lock: 'separate', caps_layer: 'x', caps_shift_layer: 'base' },
			KeyI: { caps_lock: 'separate', caps_layer: 'base', caps_shift_layer: 'x' },
			KeyJ: { name: 'x' }
		},
		tap_holds: [
			{ key: 'Space', tap: letter(' '), hold_layer: 'x', threshold_ms: 1 },
			{ key: 'Enter', tap: { magic: 'x' }, hold_layer: 'base', threshold_ms: 1 },
			{ key: 'Tab', tap: letter('\t'), hold_modifier: 'x', threshold_ms: 1 }
		],
		shortcuts: [
			{ key: 'KeyA', modifiers: ['x'], send_key: 'KeyB', send_modifiers: [] },
			{ key: 'KeyA', modifiers: [], send_key: 'KeyB', send_modifiers: ['x'] },
			{ key: 'KeyA', modifiers: ['alt'], send_key: 'KeyB', send_modifiers: ['alt'] }
		]
	});
	assert.deepEqual(IO.check(doc), { ok: true });
	assert.deepEqual(M.references(doc, 'layer', 'x'), ['keys.KeyH', 'keys.KeyI', 'tap_holds[0]']);
	assert.deepEqual(M.references(doc, 'modifier', 'x'), [
		'layers.base.KeyC',
		'layers[1]',
		'layers[2]',
		'tap_holds[2]',
		'shortcuts[0]',
		'shortcuts[1]'
	]);
	assert.deepEqual(M.references(doc, 'dead_key', 'x'), [
		'layers.base.KeyA',
		'layers.opt.KeyG',
		'dead_keys[1]'
	]);
	assert.deepEqual(M.references(doc, 'magic', 'x'), [
		'layers.base.KeyB',
		'layers.x.KeyF',
		'tap_holds[1]'
	]);
	for (const kind of ['layer', 'modifier', 'dead_key', 'magic'])
		assert.deepEqual(M.references(doc, kind, 'unused'), []);
});

test('an empty or unfinished document refers to nothing', () => {
	for (const kind of ['layer', 'modifier', 'dead_key', 'magic'])
		for (const id of ['x', undefined]) assert.deepEqual(M.references(layerless(), kind, id), []);
	assert.deepEqual(M.references(source({ tap_holds: [{ key: 'Space' }] }), 'magic', 'x'), []);
});

// ==========================================
// ==========================================
// ======= 2/ Modifiers and dead keys =======
// ==========================================
// ==========================================

test('a modifier is added, replaced and removed', () => {
	const nav = { id: 'nav', mode: 'held', keys: ['KeyN'] };
	const roya = { id: 'roya', mode: 'locked', keys: ['KeyR', 'KeyS'] };
	const one = edit('setModifier', source(), 'nav', 'held', ['KeyN']);
	assert.deepEqual(one, source({ modifiers: [nav] }));
	const two = edit('setModifier', one, 'roya', 'locked', ['KeyR', 'KeyS']);
	assert.deepEqual(two, source({ modifiers: [nav, roya] }));
	assert.deepEqual(
		edit('setModifier', two, 'nav', 'locked', ['KeyM']),
		source({ modifiers: [roya, { id: 'nav', mode: 'locked', keys: ['KeyM'] }] })
	);
	assert.deepEqual(edit('removeModifier', two, 'roya'), one);
	assert.deepEqual(edit('removeModifier', one, 'nav'), source());
	assert.deepEqual(edit('removeModifier', source(), 'nav'), source(), 'nothing to remove');
	const used = edit('addLayer', two, 'nav_layer', ['nav'], []);
	refused(() => M.removeModifier(used, 'nav'), 'modifier_in_use', 'layers[1]');
});

test('a dead key is added, renamed and removed, its rules kept', () => {
	const one = edit('setDeadKey', source(), 'circ', 'Circumflex', '^');
	const circ = { id: 'circ', terminator: '^', rules: [], name: 'Circumflex' };
	assert.deepEqual(one, source({ dead_keys: [circ] }));
	const two = edit('setDeadKey', one, 'grave', '', '`');
	const grave = { id: 'grave', terminator: '`', rules: [] };
	assert.deepEqual(two, source({ dead_keys: [circ, grave] }));
	const ruled = edit('setDeadRule', two, 'circ', 'a', letter('â'));
	const rules = [{ input: 'a', text: 'â' }];
	assert.deepEqual(
		edit('setDeadKey', ruled, 'circ', 'Hat', 'ˆ'),
		source({ dead_keys: [{ id: 'circ', terminator: 'ˆ', rules, name: 'Hat' }, grave] })
	);
	assert.deepEqual(
		edit('setDeadKey', ruled, 'circ', '', '^'),
		source({ dead_keys: [{ id: 'circ', terminator: '^', rules }, grave] }),
		'an empty name removes it'
	);
	assert.deepEqual(edit('removeDeadKey', two, 'grave'), one);
	assert.deepEqual(edit('removeDeadKey', one, 'circ'), source());
	const typed = edit('setMapping', one, 'base', 'KeyD', { dead_key: 'circ' }, null);
	refused(() => M.removeDeadKey(typed, 'circ'), 'dead_key_in_use', 'layers.base.KeyD');
});

test('one composition of a dead key is set, replaced and removed', () => {
	const dead = (id, rules) => ({ id, terminator: '', rules });
	const doc = source({ dead_keys: [dead('grave', []), dead('circ', [{ input: 'a', text: 'â' }])] });
	const circ = (rules) => source({ dead_keys: [dead('grave', []), dead('circ', rules)] });
	const both = edit('setDeadRule', doc, 'circ', 'e', { text: 'x', next: 'grave' });
	assert.deepEqual(
		both,
		circ([
			{ input: 'a', text: 'â' },
			{ input: 'e', text: 'x', next: 'grave' }
		])
	);
	assert.deepEqual(
		edit('setDeadRule', doc, 'circ', 'a', letter('ã')),
		circ([{ input: 'a', text: 'ã' }])
	);
	assert.deepEqual(edit('setDeadRule', both, 'circ', 'e', null), doc);
	refused(() => M.setDeadRule(doc, 'none', 'a', null), 'dead_key_unknown', 'dead_keys.none');
	refused(
		() => M.setDeadRule(source(), undefined, 'a', null),
		'dead_key_unknown',
		'dead_keys.undefined'
	);
});

// ========================
// ========================
// ======= 3/ Magic =======
// ========================
// ========================

test('a magic table is added, filled and removed on its own', () => {
	const one = edit('addMagicTable', source(), 'star');
	assert.deepEqual(one, source({ magic: [magicTable('star')] }));
	const two = edit('addMagicTable', one, 'moon');
	assert.deepEqual(two, source({ magic: [magicTable('star'), magicTable('moon')] }));
	for (const id of ['star', 'moon'])
		refused(() => M.addMagicTable(two, id), 'magic_exists', `magic.${id}`);
	refused(() => M.addMagicTable(source(), undefined), 'source_invalid', 'magic[0].id');
	assert.deepEqual(edit('removeMagicTable', two, 'moon'), one);
	assert.deepEqual(edit('removeMagicTable', one, 'star'), source());
	refused(() => M.removeMagicTable(one, 'moon'), 'magic_unknown', 'magic.moon');
	const typed = edit('setMapping', one, 'base', 'KeyM', { magic: 'star' }, null);
	refused(() => M.removeMagicTable(typed, 'star'), 'magic_in_use', 'layers.base.KeyM');
});

test('the rules and the fallback of one magic table change', () => {
	const doc = source({ magic: [magicTable('moon'), magicTable('star')] });
	const star = (rules, fallback) =>
		source({ magic: [magicTable('moon'), magicTable('star', rules, fallback)] });
	const a = { after: 'a', types: 'u' };
	const b = { after: 'b', types: 'l' };
	const one = edit('setMagicRule', doc, 'star', 'a', 'u');
	assert.deepEqual(one, star([a]));
	const two = edit('setMagicRule', one, 'star', 'b', 'l');
	assert.deepEqual(two, star([a, b]));
	assert.deepEqual(
		edit('setMagicRule', two, 'star', 'a', 'i'),
		star([b, { after: 'a', types: 'i' }])
	);
	assert.deepEqual(edit('setMagicRule', two, 'star', 'b', null), one);
	assert.deepEqual(
		edit('setMagicRules', one, 'star', [{ ...b, note: 'an importer may add its own fields' }]),
		star([b])
	);
	assert.deepEqual(edit('setMagicFallback', one, 'star', '★'), star([a], '★'));
	refused(() => M.setMagicRule(doc, 'none', 'a', 'b'), 'magic_unknown', 'magic.none');
	refused(() => M.setMagicRules(source(), undefined, []), 'magic_unknown', 'magic.undefined');
	refused(() => M.setMagicFallback(doc, 'none', ''), 'magic_unknown', 'magic.none');
});

test('a key naming a missing magic table creates it empty, wherever the key is', () => {
	const star = { magic: 'star' };
	const kept = magicTable('kept', [{ after: 'a', types: 'b' }], 'c');
	const doc = source({ magic: [kept] });
	const first = edit('setMapping', doc, 'base', 'KeyM', star, null);
	assert.deepEqual(first.magic, [kept, magicTable('star')]);
	assert.deepEqual(edit('setMapping', first, 'base', 'KeyN', star, null).magic, first.magic);
	assert.deepEqual(edit('setMapping', source(), 'base', 'KeyM', star, 'linux').magic, [
		magicTable('star')
	]);
	assert.deepEqual(
		edit('setMapping', first, 'base', 'KeyM', null, null).magic,
		first.magic,
		'it outlives its key'
	);
	const held = { key: 'Space', tap: star, hold_modifier: 'shift', threshold_ms: 200 };
	assert.deepEqual(edit('setTapHold', source(), held).magic, [magicTable('star')]);
	// A table named on the ANSI keys only is created by the next edit of any key.
	const ansi = source({ layers: [layer('base', [], {}, { ansi_keys: { KeyM: star } })] });
	assert.deepEqual(edit('setMapping', ansi, 'base', 'KeyA', letter('a'), null).magic, [
		magicTable('star')
	]);
});

test('a document broken elsewhere is refused by the format, not by a crash', () => {
	const broken = source({ layers: [layer('base', [], { KeyA: null })] });
	refused(
		() => M.setMapping(broken, 'base', 'KeyB', letter('b'), null),
		'source_invalid',
		'layers[0].keys.KeyA'
	);
	const held = { key: 'Space', tap: letter(' '), hold_modifier: 'shift', threshold_ms: 200 };
	refused(() => M.setTapHold(layerless(), held), 'source_base_layer', 'layers.base');
});

run();
