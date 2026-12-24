// tools/test/test-editor-mutation-editormodel.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Behaviour Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the whole resulting document, the refusal of each edit with its code and
 * path, the layer the held modifiers reach, the simulated typing, the preview
 * typist and the differences between two versions.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: tools/test/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

const { IO, M } = loadEditorPackage();

let checks = 0;

/** Runs one named case; a failure stops the script with its name. */
function test(name, run) {
	try {
		run();
	} catch (error) {
		error.message = `${name}: ${error.message}`;
		throw error;
	}
	checks++;
}

// ============================
// ======= 1/ Helpers =========
// ============================

const clone = (value) => JSON.parse(JSON.stringify(value));
const letter = (value) => ({ text: value });

const layer = (id, required, keys = {}, more = {}) => ({
	id,
	required,
	optional: [],
	keys,
	...more
});

/** A source document with these records; its layers are the base one unless given. */
const source = (records = {}) => ({
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'mine', name: 'Mine' },
	physical: { base: 'iso' },
	layers: [layer('base', [])],
	...records
});

/** A document no layer was declared in yet. */
function layerless() {
	const doc = source();
	delete doc.layers;
	return doc;
}

/** Performs one edit and proves that neither the document nor an argument moved. */
function edit(name, doc, ...given) {
	const args = structuredClone(given);
	const before = structuredClone([doc, args]);
	const next = M[name](doc, ...args);
	assert.deepEqual([doc, args], before, `${name} changed what it was given`);
	assert.notEqual(next, doc, `${name} returns a new document`);
	const result = clone(next);
	// The caller changing its own arrays later must not reach into the document.
	for (const arg of args) scribble(arg);
	assert.deepEqual(next, result, `${name} kept a reference to what it was given`);
	return next;
}

/** Changes every array and object inside a value. */
function scribble(value) {
	if (value === null || typeof value !== 'object') return;
	for (const inner of Object.values(value)) scribble(inner);
	if (Array.isArray(value)) value.push('scribbled');
	else value.scribbled = true;
}

/** The edit is refused with this stable code and path. */
function refused(run, code, path) {
	assert.throws(run, (error) => {
		assert.ok(error instanceof M.EditError, `${error.name}: ${error.message}`);
		assert.deepEqual(
			{ name: error.name, code: error.code, path: error.path, message: error.message },
			{ name: 'EditError', code, path, message: `${code}: ${path}` }
		);
		return true;
	});
}

const XML = `<?xml version="1.1" encoding="UTF-8"?>
<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">
<keyboard group="126" id="-1" name="Kept" maxout="1">
<layouts><layout first="0" last="0" modifiers="m" mapSet="k"/></layouts>
<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>
<keyMapSet id="k"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>
</keyboard>`;

// ============================
// ======= 2/ Contract ========
// ============================

test('the editor offers the operating systems, mapping kinds and Caps Lock modes of the format', () => {
	assert.deepEqual(M.PLATFORMS, ['windows', 'macos', 'linux']);
	assert.deepEqual(M.CAPS_MODES, ['unaffected', 'shift', 'separate']);
	assert.deepEqual([...M.MAPPING_KINDS].sort(), [
		'action',
		'dead_key',
		'disabled',
		'key',
		'magic',
		'repeat',
		'text'
	]);
});

test('a mapping has the kind of its record, a context key before its own text', () => {
	for (const [mapping, kind] of [
		[{ text: 'a' }, 'text'],
		[{ text: '' }, 'text'],
		[{ dead_key: 'circ' }, 'dead_key'],
		[{ action: 'copy' }, 'action'],
		[{ key: 'KeyA', modifiers: ['shift'] }, 'key'],
		[{ disabled: true }, 'disabled'],
		[{ repeat: 1 }, 'repeat'],
		[{ text: 'r', repeat: 2 }, 'repeat'],
		[{ magic: 'star' }, 'magic'],
		[{ text: '★', magic: 'star' }, 'magic']
	])
		assert.equal(M.kindOf(mapping), kind, JSON.stringify(mapping));
	assert.equal(M.kindOf({}), undefined);
});

test('an edit the format refuses throws its code and path', () => {
	refused(
		() => M.setMapping(source(), 'base', 'bad key', letter('a'), null),
		'source_invalid',
		'layers[0].keys.bad key'
	);
	refused(
		() => M.setMapping(source(), 'base', 'KeyA', { dead_key: 'none' }, null),
		'source_reference',
		'layers[0].keys.KeyA.dead_key'
	);
});

test('a preserved import refuses edits of its keys but takes a name, a keyboard and exports', () => {
	const doc = IO.importKeylayout(XML, 'kept', 'iso');
	for (const run of [
		() => M.setMapping(doc, 'base', 'KeyA', letter('b'), null),
		() => M.addLayer(doc, 'shift', ['shift'], []),
		() => M.setDeadKey(doc, 'circ', '', '^'),
		() => M.setRemap(doc, 'Home', 'End')
	])
		refused(run, 'source_preserved', 'imported_keylayout');
	assert.equal(edit('setLayout', doc, { name: 'Renamed' }).layout.name, 'Renamed');
	assert.equal(edit('setKeyboard', doc, 'jis').physical.keyboard, 'jis');
	assert.deepEqual(edit('setExport', doc, 'linux', { name: 'x' }).exports, {
		linux: { name: 'x' }
	});
});

// ============================
// ======= 3/ Layers ==========
// ============================

test('the layers are listed in order, apart from the document', () => {
	const doc = source({
		layers: [layer('base', []), { ...layer('up', ['shift']), optional: ['caps_lock'] }]
	});
	const listed = M.layers(doc);
	assert.deepEqual(listed, [
		{ id: 'base', required: [], optional: [] },
		{ id: 'up', required: ['shift'], optional: ['caps_lock'] }
	]);
	listed[1].required.push('alt');
	listed[1].optional.push('alt');
	assert.deepEqual(M.layers(doc)[1], { id: 'up', required: ['shift'], optional: ['caps_lock'] });
	assert.deepEqual(M.layers(layerless()), []);
});

test('a key does what the override of the OS says, else the shared mapping', () => {
	const doc = source({
		layers: [
			layer(
				'base',
				[],
				{ KeyA: letter('a'), KeyB: letter('b') },
				{
					platform_keys: { linux: { KeyA: letter('l'), KeyC: letter('c') } }
				}
			),
			layer('up', ['shift'], { KeyA: letter('A') })
		]
	});
	const at = (code, platform, id = 'base') => M.mappingAt(doc, id, code, platform);
	assert.deepEqual(at('KeyA', null), { mapping: letter('a'), scope: 'all' });
	assert.deepEqual(at('KeyA', 'linux'), { mapping: letter('l'), scope: 'linux' });
	assert.deepEqual(at('KeyA', 'macos'), { mapping: letter('a'), scope: 'all' });
	assert.deepEqual(at('KeyB', 'linux'), { mapping: letter('b'), scope: 'all' });
	assert.equal(at('KeyC', null), null);
	assert.equal(at('KeyZ', 'linux'), null);
	assert.deepEqual(at('KeyA', 'linux', 'up'), { mapping: letter('A'), scope: 'all' });
	refused(() => at('KeyA', null, 'nowhere'), 'layer_unknown', 'layers.nowhere');
	refused(
		() => M.mappingAt(layerless(), undefined, 'KeyA', null),
		'layer_unknown',
		'layers.undefined'
	);
});

test('a shared mapping is set and cleared, leaving no empty override table', () => {
	const doc = edit(
		'setMapping',
		source(),
		'base',
		'KeyA',
		{ key: 'KeyB', modifiers: ['shift'] },
		null
	);
	assert.deepEqual(
		doc,
		source({ layers: [layer('base', [], { KeyA: { key: 'KeyB', modifiers: ['shift'] } })] })
	);
	assert.deepEqual(edit('setMapping', doc, 'base', 'KeyA', null, null), source());
	const two = edit('setMapping', doc, 'base', 'KeyC', letter('c'), null);
	assert.deepEqual(edit('setMapping', two, 'base', 'KeyC', null, null), doc);
});

test('an override is set and cleared for one OS alone', () => {
	const keys = { KeyA: letter('a') };
	const doc = source({ layers: [layer('base', [], keys)] });
	const withOverrides = (platform_keys) =>
		source({ layers: [layer('base', [], keys, { platform_keys })] });
	const linux = edit('setMapping', doc, 'base', 'KeyA', letter('l'), 'linux');
	assert.deepEqual(linux, withOverrides({ linux: { KeyA: letter('l') } }));
	const more = edit('setMapping', linux, 'base', 'KeyB', letter('m'), 'linux');
	assert.deepEqual(more, withOverrides({ linux: { KeyA: letter('l'), KeyB: letter('m') } }));
	const both = edit('setMapping', more, 'base', 'KeyA', letter('w'), 'windows');
	assert.deepEqual(
		both,
		withOverrides({
			linux: { KeyA: letter('l'), KeyB: letter('m') },
			windows: { KeyA: letter('w') }
		})
	);
	assert.deepEqual(edit('setMapping', both, 'base', 'KeyA', null, 'windows'), more);
	assert.deepEqual(edit('setMapping', more, 'base', 'KeyB', null, 'linux'), linux);
	assert.deepEqual(edit('setMapping', linux, 'base', 'KeyA', null, 'linux'), doc);
	const shared = edit('setMapping', linux, 'base', 'KeyA', null, null);
	assert.deepEqual(
		shared,
		source({ layers: [layer('base', [], {}, { platform_keys: { linux: { KeyA: letter('l') } } })] })
	);
	refused(() => M.setMapping(doc, 'base', 'KeyA', null, 'beos'), 'platform_unknown', 'beos');
	refused(
		() => M.setMapping(doc, 'nowhere', 'KeyA', null, null),
		'layer_unknown',
		'layers.nowhere'
	);
});

test('a layer is added with its modifiers, even as the first of a document', () => {
	const doc = edit('addLayer', source(), 'up', ['shift'], ['caps_lock']);
	assert.deepEqual(
		doc,
		source({ layers: [layer('base', []), { ...layer('up', ['shift']), optional: ['caps_lock'] }] })
	);
	assert.deepEqual(edit('addLayer', layerless(), 'base', [], []), source());
	refused(() => M.addLayer(source(), 'base', [], []), 'source_duplicate', 'layers[1]');
});

test('a layer nothing holds is removed; the base and a used layer stay', () => {
	const up = layer('up', ['shift']);
	const doc = source({ layers: [layer('base', []), up, layer('alt', ['alt'])] });
	assert.deepEqual(
		edit('removeLayer', doc, 'up'),
		source({ layers: [layer('base', []), layer('alt', ['alt'])] })
	);
	refused(() => M.removeLayer(doc, 'base'), 'layer_base_required', 'layers.base');
	refused(() => M.removeLayer(doc, 'nowhere'), 'layer_unknown', 'layers.nowhere');
	const held = edit('setTapHold', doc, {
		key: 'Space',
		tap: letter(' '),
		hold_layer: 'up',
		threshold_ms: 200
	});
	refused(() => M.removeLayer(held, 'up'), 'layer_in_use', 'tap_holds[0]');
});

// =============================
// ======= 4/ References =======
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
// ======= 5/ Modifiers and dead keys =======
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

// ============================
// ======= 6/ Magic ===========
// ============================

const magicTable = (id, rules = [], fallback = '') => ({ id, fallback, rules });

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

// ===============================================
// ======= 7/ Keys, remap, shortcuts, holds ======
// ===============================================

test('the properties of a key are set and cleared', () => {
	const one = edit('setKeyProperties', source(), 'KeyA', { name: 'First', caps_lock: 'shift' });
	assert.deepEqual(one, source({ keys: { KeyA: { name: 'First', caps_lock: 'shift' } } }));
	const two = edit('setKeyProperties', one, 'KeyB', { name: 'Second' });
	assert.deepEqual(two.keys, { ...one.keys, KeyB: { name: 'Second' } });
	assert.deepEqual(edit('setKeyProperties', two, 'KeyB', null), one);
	assert.deepEqual(edit('setKeyProperties', two, 'KeyB', {}), one);
	assert.deepEqual(edit('setKeyProperties', one, 'KeyA', null), source());
	assert.deepEqual(edit('setKeyProperties', source(), 'KeyA', null), source());
});

test('a shortcut key joins the other properties of its key and leaves alone', () => {
	const named = source({ keys: { KeyA: { name: 'First' } } });
	const both = edit('setShortcutKey', named, 'KeyA', 'KeyC');
	assert.deepEqual(both, source({ keys: { KeyA: { name: 'First', shortcut_key: 'KeyC' } } }));
	assert.deepEqual(edit('setShortcutKey', both, 'KeyA', null), named);
	const alone = edit('setShortcutKey', source(), 'KeyA', 'KeyC');
	assert.deepEqual(alone, source({ keys: { KeyA: { shortcut_key: 'KeyC' } } }));
	assert.deepEqual(edit('setShortcutKey', alone, 'KeyA', null), source());
});

test('a remap is set, disabled and cleared', () => {
	const one = edit('setRemap', source(), 'Home', 'End');
	assert.deepEqual(one, source({ remap: { Home: 'End' } }));
	const two = edit('setRemap', one, 'Insert', '');
	assert.deepEqual(two, source({ remap: { Home: 'End', Insert: '' } }));
	assert.deepEqual(edit('setRemap', two, 'Insert', null), one);
	assert.deepEqual(edit('setRemap', one, 'Home', null), source());
	assert.deepEqual(edit('setRemap', source(), 'Home', null), source());
});

test('a shortcut is one chord whatever the order of its modifiers', () => {
	const send = (key, modifiers, send_key) => ({
		key,
		modifiers,
		send_key,
		send_modifiers: ['shift', 'alt']
	});
	const first = send('KeyA', ['shift', 'control'], 'KeyB');
	const other = send('KeyC', ['shift', 'control'], 'KeyB');
	const third = send('KeyA', ['shift'], 'KeyB');
	const one = edit('setShortcut', source(), first);
	assert.deepEqual(one, source({ shortcuts: [first] }), 'the order given is kept');
	const all = edit('setShortcut', edit('setShortcut', one, other), third);
	assert.deepEqual(all, source({ shortcuts: [first, other, third] }));
	const replaced = send('KeyA', ['control', 'shift'], 'KeyZ');
	assert.deepEqual(
		edit('setShortcut', all, replaced),
		source({ shortcuts: [other, third, replaced] })
	);
	assert.deepEqual(
		edit('removeShortcut', all, 'KeyA', ['control', 'shift']),
		source({ shortcuts: [other, third] })
	);
	assert.deepEqual(edit('removeShortcut', one, 'KeyA', ['shift', 'control']), source());
	assert.deepEqual(edit('removeShortcut', source(), 'KeyA', []), source());
});

// Modifiers whose names, run together, read the same: « a » + « bc » and « ab » + « c ».
const ALIKE = ['a', 'ab', 'bc', 'c'].map((id, index) => ({
	id,
	mode: 'held',
	keys: [`F${index + 1}`]
}));

test('two chords of other modifiers stay two shortcuts and two NLS functions', () => {
	let doc = source({ modifiers: ALIKE });
	for (const modifiers of [
		['a', 'bc'],
		['ab', 'c']
	]) {
		doc = edit('setShortcut', doc, {
			key: 'KeyA',
			modifiers,
			send_key: 'KeyB',
			send_modifiers: []
		});
		doc = edit('setNls', doc, { key: 'KeyA', modifiers, function: 'kana_lock' });
	}
	assert.equal(doc.shortcuts.length, 2);
	assert.equal(doc.windows.nls.length, 2);
});

test('a tap-hold is one per key', () => {
	const entry = (key, more) => ({
		key,
		tap: letter(' '),
		hold_modifier: 'shift',
		threshold_ms: 200,
		...more
	});
	const one = edit('setTapHold', source(), entry('Space'));
	assert.deepEqual(one, source({ tap_holds: [entry('Space')] }));
	const two = edit('setTapHold', one, entry('Enter'));
	assert.deepEqual(two, source({ tap_holds: [entry('Space'), entry('Enter')] }));
	assert.deepEqual(
		edit('setTapHold', two, entry('Space', { threshold_ms: 90 })),
		source({ tap_holds: [entry('Enter'), entry('Space', { threshold_ms: 90 })] })
	);
	assert.deepEqual(edit('removeTapHold', two, 'Enter'), one);
	assert.deepEqual(edit('removeTapHold', one, 'Space'), source());
	assert.deepEqual(edit('removeTapHold', source(), 'Space'), source());
});

test('the layout fields are set, an empty one removed, the name never', () => {
	const doc = edit('setLayout', source(), {
		name: 'Other',
		author: 'Someone',
		description: 'Text'
	});
	assert.deepEqual(doc.layout, {
		id: 'mine',
		name: 'Other',
		author: 'Someone',
		description: 'Text'
	});
	assert.deepEqual(edit('setLayout', doc, { author: '' }).layout, {
		id: 'mine',
		name: 'Other',
		description: 'Text'
	});
	refused(() => M.setLayout(doc, { name: '' }), 'source_invalid', 'layout.name');
	// The empty name is refused as a value, after the id before it, not as a missing field.
	const badId = source({ layout: { id: 'Bad Id', name: 'Mine' } });
	refused(() => M.setLayout(badId, { name: '' }), 'source_invalid', 'layout.id');
});

test('the keyboard and the export settings are set and cleared', () => {
	const jis = edit('setKeyboard', source(), 'jis');
	assert.deepEqual(jis, source({ physical: { base: 'iso', keyboard: 'jis' } }));
	assert.deepEqual(edit('setKeyboard', jis, ''), source());
	const one = edit('setExport', source(), 'linux', { name: 'mine' });
	assert.deepEqual(one, source({ exports: { linux: { name: 'mine' } } }));
	const two = edit('setExport', one, 'macos', { format: 'bundle' });
	assert.deepEqual(
		two,
		source({ exports: { linux: { name: 'mine' }, macos: { format: 'bundle' } } })
	);
	assert.deepEqual(edit('setExport', two, 'macos', null), one);
	assert.deepEqual(edit('setExport', one, 'linux', null), source());
	assert.deepEqual(edit('setExport', source(), 'linux', null), source());
});

test('the Windows flags are replaced, the other Windows records kept', () => {
	const flags = edit('setWindowsFlags', source(), ['kllf_altgr', 'kllf_lrm_rlm']);
	assert.deepEqual(flags, source({ windows: { flags: ['kllf_altgr', 'kllf_lrm_rlm'] } }));
	assert.deepEqual(edit('setWindowsFlags', flags, []), source());
	assert.deepEqual(edit('setWindowsFlags', source(), []), source());
	const kana = source({ windows: { kana_key: 'AltRight' } });
	const both = edit('setWindowsFlags', kana, ['kllf_altgr']);
	assert.deepEqual(both.windows, { kana_key: 'AltRight', flags: ['kllf_altgr'] });
	assert.deepEqual(edit('setWindowsFlags', both, []), kana);
});

test('an NLS function is one per chord', () => {
	const nls = (key, modifiers, name = 'kana_lock') => ({ key, modifiers, function: name });
	const first = nls('KeyA', ['shift', 'control']);
	const one = edit('setNls', source(), first);
	assert.deepEqual(one, source({ windows: { nls: [first] } }), 'the order given is kept');
	const two = edit('setNls', one, nls('KeyB', ['shift', 'control']));
	const three = edit('setNls', two, nls('KeyA', ['shift']));
	assert.deepEqual(three.windows.nls, [
		first,
		nls('KeyB', ['shift', 'control']),
		nls('KeyA', ['shift'])
	]);
	assert.deepEqual(edit('setNls', two, nls('KeyA', ['control', 'shift'], 'null')).windows.nls, [
		nls('KeyB', ['shift', 'control']),
		nls('KeyA', ['control', 'shift'], 'null')
	]);
	assert.deepEqual(edit('removeNls', two, 'KeyB', ['shift', 'control']), one);
	assert.deepEqual(edit('removeNls', one, 'KeyA', ['control', 'shift']), source());
	const flagged = edit('setWindowsFlags', one, ['kllf_altgr']);
	const flags = source({ windows: { flags: ['kllf_altgr'] } });
	assert.deepEqual(edit('removeNls', flagged, 'KeyA', ['shift', 'control']), flags);
	assert.deepEqual(edit('removeNls', flags, 'KeyA', []), flags, 'nothing to remove');
	assert.deepEqual(edit('setNls', flags, first).windows, { flags: ['kllf_altgr'], nls: [first] });
});

// ============================
// ======= 8/ Transfers =======
// ============================

test('two keys swap, or the first is copied, within the shared mappings', () => {
	const doc = source({ layers: [layer('base', [], { KeyA: letter('a'), KeyB: letter('b') })] });
	const keys = (value) => source({ layers: [layer('base', [], value)] });
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, false),
		keys({ KeyA: letter('b'), KeyB: letter('a') })
	);
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, true),
		keys({ KeyA: letter('a'), KeyB: letter('a') })
	);
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyC', null, false),
		keys({ KeyB: letter('b'), KeyC: letter('a') }),
		'an empty key takes it'
	);
	assert.equal(M.transferMapping(doc, 'base', 'KeyA', 'KeyA', null, false), doc, 'no edit at all');
});

test('the overrides of one OS swap without touching the shared mappings', () => {
	const shared = { KeyA: letter('a'), KeyB: letter('b') };
	const linux = (value) =>
		source({ layers: [layer('base', [], shared, { platform_keys: { linux: value } })] });
	const doc = linux({ KeyA: letter('1'), KeyB: letter('2') });
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', 'linux', false),
		linux({ KeyA: letter('2'), KeyB: letter('1') })
	);
	// Swapping with a key of no override leaves the shared mapping where it is.
	assert.deepEqual(
		edit('transferMapping', linux({ KeyA: letter('1') }), 'base', 'KeyA', 'KeyB', 'linux', false),
		linux({ KeyB: letter('1') })
	);
});

test('swapping two magic keys keeps both tables', () => {
	const doc = source({
		layers: [layer('base', [], { KeyA: { magic: 'star' }, KeyB: { magic: 'moon' } })],
		magic: [magicTable('star', [{ after: 'a', types: 'b' }]), magicTable('moon', [], 'm')]
	});
	const swapped = edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, false);
	assert.deepEqual(swapped.magic, doc.magic);
	assert.deepEqual(swapped.layers[0].keys, { KeyA: { magic: 'moon' }, KeyB: { magic: 'star' } });
});

test('a whole layer moves or copies over another', () => {
	const doc = source({
		layers: [
			layer('base', [], { KeyA: letter('a'), KeyB: letter('b') }),
			layer('up', ['shift'], { KeyB: letter('B'), KeyC: letter('C') })
		]
	});
	const merged = { KeyA: letter('a'), KeyB: letter('b'), KeyC: letter('C') };
	assert.deepEqual(
		edit('transferLayer', doc, 'base', 'up', false),
		source({ layers: [layer('base', []), layer('up', ['shift'], merged)] })
	);
	assert.deepEqual(
		edit('transferLayer', doc, 'base', 'up', true),
		source({ layers: [doc.layers[0], layer('up', ['shift'], merged)] })
	);
	assert.equal(M.transferLayer(doc, 'up', 'up', false), doc, 'no edit at all');
	refused(() => M.transferLayer(doc, 'nowhere', 'up', false), 'layer_unknown', 'layers.nowhere');
});

// ============================
// ======= 9/ Case ============
// ============================

const CASED = source({
	layers: [
		{ ...layer('base', []), optional: ['shift'] },
		layer('caps_shift', ['shift', 'caps_lock']),
		{ ...layer('shift_locked', ['shift']), optional: ['caps_lock'] },
		layer('up', ['shift']),
		{ ...layer('altgr', ['alt_right', 'control']), optional: ['caps_lock'] },
		{ ...layer('altgr_up', ['control', 'shift', 'alt_right']), optional: ['caps_lock'] },
		layer('meta', ['meta'])
	]
});

test('the case layer has the same modifiers with Shift added or removed', () => {
	assert.deepEqual(M.caseLayer(CASED, 'base'), { id: 'up', upper: true });
	assert.deepEqual(M.caseLayer(CASED, 'up'), { id: 'base', upper: false });
	assert.deepEqual(M.caseLayer(CASED, 'altgr'), { id: 'altgr_up', upper: true });
	assert.deepEqual(M.caseLayer(CASED, 'altgr_up'), { id: 'altgr', upper: false });
	for (const id of ['meta', 'caps_shift', 'shift_locked'])
		assert.equal(M.caseLayer(CASED, id), null, `${id} has no other case`);
	refused(() => M.caseLayer(CASED, 'nowhere'), 'layer_unknown', 'layers.nowhere');
});

test('a layer sharing one modifier only is not the other case', () => {
	const doc = source({
		layers: [
			layer('base', []),
			layer('mix', ['control', 'alt']),
			layer('near', ['shift', 'control', 'meta'])
		]
	});
	assert.equal(M.caseLayer(doc, 'mix'), null);
	assert.equal(M.caseLayer(doc, 'near'), null);
});

test('a letter fills its other case on the case layer', () => {
	const set = (doc, id, text, platform = null, overwrite = false) => {
		const next = edit(
			'setMappingWithCase',
			doc,
			id,
			'KeyA',
			text === null ? null : letter(text),
			platform,
			overwrite
		);
		return ['base', 'up'].map((at) => {
			const found = M.mappingAt(next, at, 'KeyA', platform);
			return found && `${found.scope}:${found.mapping.text}`;
		});
	};
	assert.deepEqual(set(CASED, 'base', 'é'), ['all:é', 'all:É']);
	assert.deepEqual(set(CASED, 'up', 'É'), ['all:é', 'all:É']);
	assert.deepEqual(set(CASED, 'base', '𐐨'), ['all:𐐨', 'all:𐐀'], 'a letter of two code units');
	assert.deepEqual(set(CASED, 'base', 'E'), ['all:E', null], 'a capital has no upper case');
	assert.deepEqual(set(CASED, 'base', '1'), ['all:1', null]);
	assert.deepEqual(set(CASED, 'base', 'ß'), ['all:ß', null], 'its other case is two letters');
	assert.deepEqual(set(CASED, 'base', 'ab'), ['all:ab', null]);
	assert.deepEqual(set(CASED, 'base', ''), ['all:', null]);
	assert.deepEqual(set(CASED, 'base', null), [null, null]);
	const taken = M.setMapping(CASED, 'up', 'KeyA', letter('X'), null);
	assert.deepEqual(set(taken, 'base', 'a'), ['all:a', 'all:X'], 'a filled cell is kept');
	assert.deepEqual(set(taken, 'base', 'a', null, true), ['all:a', 'all:A'], 'unless asked');
	assert.deepEqual(
		set(taken, 'base', 'a', 'linux'),
		['linux:a', 'linux:A'],
		'a shared cell is not an override'
	);
	const own = M.setMapping(taken, 'up', 'KeyA', letter('Y'), 'linux');
	assert.deepEqual(set(own, 'base', 'a', 'linux'), ['linux:a', 'linux:Y']);
	const none = edit('setMappingWithCase', CASED, 'meta', 'KeyA', letter('a'), null, true);
	assert.deepEqual(none, M.setMapping(CASED, 'meta', 'KeyA', letter('a'), null));
	const dead = M.setDeadKey(CASED, 'circ', '', '^');
	assert.deepEqual(
		edit('setMappingWithCase', dead, 'base', 'KeyA', { dead_key: 'circ' }, null, true),
		M.setMapping(dead, 'base', 'KeyA', { dead_key: 'circ' }, null)
	);
});

// ==============================
// ======= 10/ Selection ========
// ==============================

test('the held modifiers reach the most specific layer that allows them', () => {
	const doc = source({
		modifiers: [
			{ id: 'a_b', mode: 'held', keys: ['F1'] },
			{ id: 'a_left_b', mode: 'held', keys: ['F2'] }
		],
		layers: [
			{ ...layer('base', []), optional: ['shift', 'caps_lock', 'control'] },
			{
				...layer('up', ['shift']),
				alternatives: [{ required: ['alt_right', 'meta'], optional: [] }]
			},
			layer('up_again', ['shift']),
			layer('left', ['control_left']),
			layer('both', ['shift', 'control']),
			layer('custom', ['a_b'])
		]
	});
	const at = (...held) => M.layerFor(doc, held);
	assert.equal(at(), 'base');
	assert.equal(at('caps_lock'), 'base');
	assert.equal(at('shift'), 'up', 'the first of two equal ones');
	assert.equal(at('shift_left'), 'up');
	assert.equal(at('shift_right'), 'up');
	assert.equal(at('shift_left', 'shift_right'), 'up');
	assert.equal(at('control_left'), 'left');
	assert.equal(at('control_right'), 'base', 'the other side is only optional');
	assert.equal(at('shift', 'control_left'), 'both');
	assert.equal(at('alt_right', 'meta_left'), 'up', 'by its other combination');
	assert.equal(at('alt_right'), null, 'half of a combination');
	assert.equal(at('meta'), null);
	assert.equal(at('caps_lock', 'meta'), null);
	assert.equal(at('a_b'), 'custom');
	assert.equal(at('a_left_b'), null, 'a side is only at the end of a name');
	assert.equal(M.layerFor(layerless(), []), null);
});

// ==============================
// ======= 11/ Simulation =======
// ==============================

const TYPED = source({
	dead_keys: [
		{
			id: 'circ',
			terminator: '^',
			rules: [
				{ input: 'a', text: 'â' },
				{ input: 't', next: 'tilde' },
				{ input: 'u', text: '1', next: 'tilde' }
			]
		},
		{ id: 'tilde', terminator: '~', rules: [{ input: 'a', text: 'ã' }] }
	],
	layers: [
		layer(
			'base',
			[],
			{
				KeyA: letter('a'),
				KeyT: letter('t'),
				KeyU: letter('u'),
				KeyX: letter('x'),
				KeyD: { dead_key: 'circ' },
				KeyG: { dead_key: 'tilde' },
				KeyZ: { disabled: true }
			},
			{ platform_keys: { linux: { KeyX: letter('ks') } } }
		),
		layer('up', ['shift'], { KeyA: letter('A') })
	]
});

test('the simulation types the keys, their dead keys and chains', () => {
	const typed = (presses, platform = null) =>
		M.simulate(
			TYPED,
			presses.map((press) =>
				typeof press === 'string' ? { code: `Key${press}`, held: [] } : press
			),
			platform
		);
	const is = (presses, text, pending = null, platform = null) =>
		assert.deepEqual(typed(presses, platform), { text, pending }, JSON.stringify(presses));
	const shifted = { code: 'KeyA', held: ['shift_left'] };
	const nowhere = { code: 'KeyA', held: ['meta'] };
	is([], '');
	is(['A', shifted, 'X'], 'aAx');
	is(['A', 'X'], 'aks', null, 'linux');
	is(['D'], '', 'circ');
	is(['D', 'A', 'A'], 'âa');
	is(['D', shifted], '^A');
	is(['D', 'X', 'A'], '^xa');
	is(['D', 'T'], '', 'tilde');
	is(['D', 'T', 'A', 'A'], 'ãa');
	is(['D', 'U'], '1', 'tilde');
	is(['D', 'U', 'X'], '1~x');
	is(['D', 'G'], '^', 'tilde');
	is(['D', 'G', 'A'], '^ã');
	is(['Z', 'A'], 'a');
	is(['D', 'Z', 'A'], '^a', null);
	is(['D', nowhere, 'Q', 'A'], 'â', null);
	is(['A', nowhere], 'a');
});

test('what the emulation typed or sent ends a pending dead key', () => {
	const dead = { code: 'KeyD', held: [] };
	const plain = { code: 'KeyA', held: [] };
	const type = (...presses) => M.simulate(TYPED, presses, null);
	assert.deepEqual(type({ text: 'xy' }, plain), { text: 'xya', pending: null });
	assert.deepEqual(type({ label: 'control+KeyC' }), { text: '⟨control+KeyC⟩', pending: null });
	assert.deepEqual(type(dead, { text: '!' }, plain), { text: '^!a', pending: null });
	assert.deepEqual(type(dead, { label: 'meta+KeyC' }, plain), {
		text: '^⟨meta+KeyC⟩a',
		pending: null
	});
});

test('a layout without dead keys types its texts', () => {
	const doc = source({ layers: [layer('base', [], { KeyA: letter('a') })] });
	assert.deepEqual(M.simulate(doc, [{ code: 'KeyA', held: [] }], null), {
		text: 'a',
		pending: null
	});
});

// ==============================
// ======= 12/ Typist ===========
// ==============================

test('the typist folds the sides of the held modifiers and keeps them on a sent key', () => {
	const typist = M.previewTypist(source({ remap: { Home: 'End' } }), 'linux');
	const home = (...held) => typist.down('Home', held, 0);
	const sent = (...held) => [{ code: 'End', held }];
	const label = (id) => [{ label: `${id}+End` }];
	assert.deepEqual(home(), sent());
	for (const id of ['shift', 'shift_left', 'shift_right'])
		assert.deepEqual(home(id), sent('shift'), id);
	assert.deepEqual(home('alt_right'), sent('alt_right'), 'AltGr types a level, not a chord');
	for (const [family, ids] of [
		['control', ['control', 'control_left', 'control_right']],
		['alt', ['alt', 'alt_left']],
		['meta', ['meta', 'meta_left', 'meta_right']]
	])
		for (const id of ids) assert.deepEqual(home(id), label(family), id);
	assert.deepEqual(home('shift_left', 'control_left'), [{ label: 'shift+control+End' }]);
	assert.deepEqual(home('num_lock', 'shift'), sent('shift'), 'a lock no driver reports');
});

test('the typist gives a native key back with what is held', () => {
	const typist = M.previewTypist(source(), 'macos');
	assert.deepEqual(typist.down('KeyA', ['shift_left', 'caps_lock'], 0), [
		{ code: 'KeyA', held: ['shift_left', 'caps_lock'] }
	]);
	assert.deepEqual(typist.up('KeyA', 1), []);
	assert.equal(typist.pendingThreshold(), null);
});

test('the typist reports Caps Lock to a shortcut that names it', () => {
	const send = (modifiers, send_key) => ({
		key: 'KeyA',
		modifiers,
		send_key,
		send_modifiers: ['meta']
	});
	const typist = M.previewTypist(
		source({ shortcuts: [send(['caps_lock'], 'KeyC'), send(['control'], 'KeyD')] }),
		'linux'
	);
	assert.deepEqual(typist.down('KeyA', ['caps_lock'], 0), [{ label: 'meta+KeyC' }]);
	assert.deepEqual(typist.down('KeyA', ['control_right'], 0), [{ label: 'meta+KeyD' }]);
	assert.deepEqual(typist.down('KeyA', [], 0), [{ code: 'KeyA', held: [] }]);
});

const HELD = source({
	modifiers: [{ id: 'nav', mode: 'held', keys: ['KeyN'] }],
	layers: [
		layer('base', [], { KeyA: letter('a'), KeyB: letter('b'), KeyK: { key: 'KeyB' } }),
		layer('up', ['shift'], { KeyA: letter('A'), KeyB: letter('B'), KeyK: { key: 'KeyB' } }),
		layer('nav', ['nav'], { KeyA: letter('n') })
	],
	tap_holds: [
		{ key: 'Space', tap: letter(' '), hold_modifier: 'shift', threshold_ms: 200 },
		{ key: 'Enter', tap: letter('!'), hold_modifier: 'nav', threshold_ms: 90 }
	]
});

test('the typist owns the keys of the custom modifiers and the tap-holds', () => {
	const typist = M.previewTypist(HELD, 'linux');
	for (const code of ['KeyN', 'Space', 'Enter']) assert.equal(typist.owns(code), true, code);
	assert.equal(typist.owns('KeyA'), false);
});

test('the typist types a tap, and types shifted while a hold holds Shift', () => {
	const typist = M.previewTypist(HELD, 'linux');
	const type = (entries) => M.simulate(HELD, entries, null).text;
	assert.deepEqual(typist.down('Space', [], 1000), []);
	assert.equal(typist.pendingThreshold(), 200);
	assert.deepEqual(typist.tick(1199), []);
	assert.deepEqual(typist.up('Space', 1199), [{ text: ' ' }]);
	assert.equal(typist.pendingThreshold(), null);
	typist.down('Space', [], 2000);
	assert.deepEqual(typist.tick(2200), []);
	assert.equal(typist.pendingThreshold(), null, 'the hold has started');
	assert.deepEqual(typist.down('KeyA', [], 2210), [{ code: 'KeyA', held: ['shift'] }]);
	assert.equal(
		type(typist.down('KeyA', ['caps_lock'], 2220)),
		'',
		'no layer has Shift and Caps Lock'
	);
	assert.equal(type(typist.down('KeyK', [], 2230)), 'B', 'a sent key is shifted too');
	assert.deepEqual(typist.up('Space', 2300), []);
	assert.deepEqual(typist.down('KeyA', [], 2310), [{ code: 'KeyA', held: [] }]);
	assert.equal(type(typist.down('KeyK', [], 2320)), 'b');
});

test('the typist types the emulated layer a custom modifier selects', () => {
	const typist = M.previewTypist(HELD, 'linux');
	assert.deepEqual(typist.down('KeyN', [], 0), []);
	assert.deepEqual(typist.down('KeyA', [], 1), [{ text: 'n' }]);
	assert.deepEqual(typist.up('KeyN', 2), []);
	assert.deepEqual(typist.down('KeyA', [], 3), [{ code: 'KeyA', held: [] }]);
	typist.down('Enter', [], 100);
	assert.equal(typist.pendingThreshold(), 90);
	assert.deepEqual(typist.down('KeyA', [], 190), [{ text: 'n' }]);
});

// ================================
// ======= 13/ Differences ========
// ================================

test('two versions differ by layer, scope and key', () => {
	const before = source({
		layers: [
			layer(
				'base',
				[],
				{ KeyC: letter('c'), KeyB: letter('b'), KeyA: letter('a') },
				{
					platform_keys: { linux: { KeyA: letter('l') }, macos: { KeyA: letter('m') } }
				}
			),
			layer('gone', ['alt'], { KeyG: letter('g') })
		]
	});
	const after = source({
		layers: [
			layer('new', ['shift'], { KeyN: letter('n') }),
			layer(
				'base',
				[],
				{ KeyD: letter('d'), KeyC: letter('C'), KeyB: letter('b') },
				{
					platform_keys: { linux: { KeyA: letter('L') }, windows: { KeyA: letter('w') } }
				}
			)
		]
	});
	const found = M.differences(before, after);
	const row = (id, scope, code, was, is) => ({
		layer: id,
		code,
		scope,
		before: was && letter(was),
		after: is && letter(is)
	});
	const shared = found.filter((entry) => entry.scope === 'all');
	assert.deepEqual(shared, [
		row('base', 'all', 'KeyA', 'a', null),
		row('base', 'all', 'KeyC', 'c', 'C'),
		row('base', 'all', 'KeyD', null, 'd'),
		row('gone', 'all', 'KeyG', 'g', null),
		row('new', 'all', 'KeyN', null, 'n')
	]);
	const overrides = new Map(
		found.filter((entry) => entry.scope !== 'all').map((entry) => [entry.scope, entry])
	);
	assert.deepEqual(
		overrides,
		new Map([
			['linux', row('base', 'linux', 'KeyA', 'l', 'L')],
			['macos', row('base', 'macos', 'KeyA', 'm', null)],
			['windows', row('base', 'windows', 'KeyA', null, 'w')]
		])
	);
	assert.equal(found.length, 8);
});

test('the same version has no difference, and a document without layers none of its own', () => {
	assert.deepEqual(M.differences(TYPED, clone(TYPED)), []);
	assert.deepEqual(M.differences(layerless(), layerless()), []);
	const one = source({ layers: [layer('base', [], { KeyA: letter('a') })] });
	const row = { layer: 'base', code: 'KeyA', scope: 'all' };
	assert.deepEqual(M.differences(layerless(), one), [{ ...row, before: null, after: letter('a') }]);
	assert.deepEqual(M.differences(one, layerless()), [{ ...row, before: letter('a'), after: null }]);
	const keyless = { layers: [{ id: 'base' }] };
	assert.deepEqual(M.differences(keyless, one), [{ ...row, before: null, after: letter('a') }]);
});

test('the history starts on the document and takes a named edit back', () => {
	const doc = source();
	const history = M.createHistory(doc);
	assert.equal(history.current(), doc);
	const next = M.setRemap(doc, 'Home', 'End');
	history.push(next, { key: 'edit_history.remap' });
	assert.equal(history.current(), next);
	assert.equal(history.undo(), doc);
});

console.log(`[OK] layout editor model behaviour: ${checks} checks`);
