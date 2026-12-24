// tools/test/test-editor-mutation-editormodel-layers.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Contract and Layer Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * what the format offers and refuses, and the edits of the layers.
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
	refused
} = require('./lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model layer tests');

// ===========================
// ===========================
// ======= 1/ Contract =======
// ===========================
// ===========================

const XML = `<?xml version="1.1" encoding="UTF-8"?>
<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">
<keyboard group="126" id="-1" name="Kept" maxout="1">
<layouts><layout first="0" last="0" modifiers="m" mapSet="k"/></layouts>
<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>
<keyMapSet id="k"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>
</keyboard>`;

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

// =========================
// =========================
// ======= 2/ Layers =======
// =========================
// =========================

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

run();
