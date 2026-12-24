// tools/test/test-editor-mutation-sourcemodel-mappings.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests, Layers and Mappings
 * DESCRIPTION:
 * Checks how LayoutSource validates the layers, the mappings, the key records
 * and the remap of a layout source, each refusal with its code and path.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { S, clone, minimal, accepts, refuses } = require('./lib/editor-mutation-sourcemodel.cjs');

// ================================
// ======= 1/ Layers ==============
// ================================

refuses((d) => (d.layers = {}), 'layers');
refuses((d) => (d.layers[0].x = 1), 'layers[0].x', 'source_unknown_field');
for (const field of ['required', 'optional', 'keys'])
	refuses((d) => {
		d.layers[0].id = 'X';
		delete d.layers[0][field];
	}, `layers[0].${field}`);
refuses((d) => delete d.layers[0].id, 'layers[0].id');
refuses((d) => (d.layers[0].id = 'Base'), 'layers[0].id');
refuses((d) => d.layers.push(clone(d.layers[0])), 'layers[1]', 'source_duplicate');
refuses((d) => (d.layers[0].required = 'shift'), 'layers[0].required');
refuses((d) => (d.layers[0].required = ['hyper']), 'layers[0].required[0]', 'source_reference');
refuses((d) => (d.layers[0].required = ['Shift']), 'layers[0].required[0]');
refuses((d) => (d.layers[0].optional = ['hyper']), 'layers[0].optional[0]', 'source_reference');
refuses(
	(d) => (d.layers[0].required = ['caps_lock']),
	'layers[0].optional[0]',
	'source_modifier_overlap'
);
accepts((d) => (d.layers[0].required = ['nav', 'sym']), 'declared modifiers');
accepts((d) => delete d.layers[0].alternatives);
refuses((d) => (d.layers[0].alternatives = 1), 'layers[0].alternatives');
const alternative = (value) => (d) => (d.layers[0].alternatives = [value]);
refuses(
	alternative({ required: [], optional: [], x: 1 }),
	'layers[0].alternatives[0].x',
	'source_unknown_field'
);
refuses(alternative({ optional: ['hyper'] }), 'layers[0].alternatives[0].required');
refuses(alternative({ required: ['hyper'] }), 'layers[0].alternatives[0].optional');
refuses(
	alternative({ required: ['alt'], optional: ['alt'] }),
	'layers[0].alternatives[0].optional[0]',
	'source_modifier_overlap'
);
refuses((d) => (d.layers[0].keys = []), 'layers[0].keys');
refuses((d) => (d.layers[0].keys.a = { text: 'a' }), 'layers[0].keys.a');
refuses((d) => (d.layers[0].keys.KeyA = 'a'), 'layers[0].keys.KeyA');
refuses((d) => (d.layers[0].ansi_keys = []), 'layers[0].ansi_keys');
refuses((d) => (d.layers[0].ansi_keys.a = { text: 'a' }), 'layers[0].ansi_keys.a');
refuses((d) => (d.layers[0].ansi_keys.KeyA = {}), 'layers[0].ansi_keys.KeyA');
refuses((d) => (d.layers[0].platform_keys = []), 'layers[0].platform_keys');
refuses(
	(d) => (d.layers[0].platform_keys.web = {}),
	'layers[0].platform_keys.web',
	'source_unknown_field'
);
refuses((d) => (d.layers[0].platform_keys.macos = []), 'layers[0].platform_keys.macos');
refuses(
	(d) => (d.layers[0].platform_keys.macos = { a: { text: 'a' } }),
	'layers[0].platform_keys.macos.a'
);
refuses(
	(d) => (d.layers[0].platform_keys.macos = { KeyA: {} }),
	'layers[0].platform_keys.macos.KeyA'
);
refuses((d) => (d.layers[0].id = 'other'), 'layers.base', 'source_base_layer');
assert.throws(
	() => S.validate(minimal((d) => (d.layers[0].id = 'other'))),
	(e) => e.code === 'source_base_layer' && e.path === 'layers.base'
);
assert.throws(
	() => S.validate(minimal((d) => delete d.layers)),
	(e) => e.code === 'source_base_layer'
);

accepts(
	(d) => d.layers.push({ id: 'shift', required: ['shift'], optional: [], keys: {} }),
	'two layers'
);

// ===============================
// ======= 2/ Mappings ===========
// ===============================

const K = 'layers[0].keys.KeyA';
const mapped = (value) => (d) => (d.layers[0].keys.KeyA = value);
refuses(mapped({ text: 'a', colour: 1 }), `${K}.colour`, 'source_unknown_field');
refuses(mapped({}), K);
refuses(mapped({ compose: true }), K);
refuses(mapped({ text: 'a', disabled: true }), K);
refuses(mapped({ text: 'a', dead_key: 'circ' }), K);
refuses(mapped({ disabled: true, magic: 'star' }), K);
refuses(mapped({ magic: 'star', repeat: 1 }), K);
refuses(mapped({ text: 'a', magic: 'star', repeat: 1 }), K);
refuses(mapped({ text: '', magic: 'star' }), `${K}.text`);
refuses(mapped({ text: '', repeat: 1 }), `${K}.text`);
refuses(mapped({ text: 1 }), `${K}.text`);
for (const repeat of [0, 3, '1']) refuses(mapped({ repeat }), `${K}.repeat`);
refuses(mapped({ magic: 'gone' }), `${K}.magic`, 'source_reference');
refuses(mapped({ dead_key: 'gone' }), `${K}.dead_key`, 'source_reference');
refuses(mapped({ action: 'Run' }), `${K}.action`);
refuses(mapped({ key: 'escape' }), `${K}.key`);
refuses(mapped({ disabled: false }), `${K}.disabled`);
refuses(mapped({ disabled: 1 }), `${K}.disabled`);
refuses(mapped({ disabled: true, compose: true }), `${K}.compose`);
refuses(mapped({ text: 'a', compose: 1 }), `${K}.compose`);
refuses(mapped({ disabled: true, compose_as: 'x' }), `${K}.compose_as`);
refuses(mapped({ text: 'a', compose: false, compose_as: 'x' }), `${K}.compose_as`);
refuses(mapped({ text: 'a', compose_as: '' }), `${K}.compose_as`);
accepts(mapped({ text: 'a', compose: true, compose_as: 'x' }));
refuses(mapped({ text: 'a', modifiers: [] }), `${K}.modifiers`);
refuses(mapped({ key: 'KeyB', modifiers: 'shift' }), `${K}.modifiers`);
refuses(mapped({ key: 'KeyB', modifiers: ['hyper'] }), `${K}.modifiers[0]`, 'source_reference');
refuses(
	mapped({ key: 'KeyB', modifiers: ['shift', 'shift'] }),
	`${K}.modifiers[1]`,
	'source_duplicate'
);

// =================================
// ======= 3/ Keys and remap =======
// =================================

accepts((d) => delete d.keys);
refuses((d) => (d.keys = []), 'keys');
refuses((d) => (d.keys.a = {}), 'keys.a');
refuses((d) => (d.keys.KeyA = 1), 'keys.KeyA');
refuses((d) => (d.keys.KeyB.x = 1), 'keys.KeyB.x', 'source_unknown_field');
refuses((d) => (d.keys.KeyB.name = ''), 'keys.KeyB.name');
refuses((d) => (d.keys.KeyB.caps_lock = 'on'), 'keys.KeyB.caps_lock');
for (const field of ['caps_layer', 'caps_shift_layer']) {
	refuses((d) => delete d.keys.KeyA[field], `keys.KeyA.${field}`);
	refuses((d) => (d.keys.KeyB[field] = 'base'), `keys.KeyB.${field}`);
	refuses((d) => (d.keys.KeyA[field] = 'gone'), `keys.KeyA.${field}`, 'source_reference');
}
refuses((d) => (d.keys.KeyB.caps_altgr = 1), 'keys.KeyB.caps_altgr');
refuses((d) => (d.keys.KeyB.shortcut_key = 'q'), 'keys.KeyB.shortcut_key');
refuses(
	(d) => (d.keys.KeyB.shortcut_key = 'KeyB'),
	'keys.KeyB.shortcut_key',
	'source_shortcut_key_self'
);
for (const value of [-1, 256, 1.5, '3'])
	refuses((d) => (d.keys.KeyB.virtual_key = value), 'keys.KeyB.virtual_key');
accepts((d) => delete d.remap);
refuses((d) => (d.remap = []), 'remap');
refuses((d) => (d.remap = { a: 'KeyA' }), 'remap.a');
refuses((d) => (d.remap = { KeyA: 'b' }), 'remap.KeyA');

console.log('[OK] editor mutation: source model, layers, mappings and keys');
