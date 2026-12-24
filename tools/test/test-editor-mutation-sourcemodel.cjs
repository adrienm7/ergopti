// tools/test/test-editor-mutation-sourcemodel.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests
 * DESCRIPTION:
 * Checks LayoutSource against the layout source format
 * (packages/layout/format/schema/layout-source-format.md): a document using
 * every record is accepted unchanged, and each way of breaking one is refused
 * with its code and path. Also covers import, preservation export, the
 * capabilities report and the shortcut_key combinations.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

loadEditorPackage();
const S = vm.runInThisContext('LayoutSource');
const clone = (value) => JSON.parse(JSON.stringify(value));

// ===============================
// ======= 1/ Documents ==========
// ===============================

const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-1" name="Kept" maxout="1">',
	'<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>',
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>',
	'<keyMapSet id="s"><keyMap index="0"><key code="0" output="q"/></keyMap></keyMapSet>',
	'</keyboard>'
].join('\n');

/** A structured document using every record the format has. */
const FULL = {
	format: 'ergopti-layout',
	version: 1,
	layout: {
		id: 'probe_1',
		name: 'Probe',
		description: '',
		author: '',
		languages: ['fr', 'en']
	},
	physical: {
		base: 'iso',
		keyboard: 'jis',
		ansi_extra_key: 'Backslash',
		ansi_swaps: [
			['KeyA', 'KeyB'],
			['KeyC', 'KeyD']
		]
	},
	modifiers: [
		{ id: 'nav', mode: 'held', keys: ['CapsLock', 'Space'] },
		{ id: 'sym', mode: 'locked', keys: ['F12'] }
	],
	dead_keys: [
		{
			id: 'circ',
			name: 'Circumflex',
			state: 'dead 1',
			action_id: '^',
			terminator: '^',
			rules: [
				{ input: 'a', text: 'â' },
				{ input: 'b', text: '' },
				{ input_dead_key: 'trema', next: 'trema' },
				{ input: 'c', text: 'c', next: 'circ' }
			]
		},
		{ id: 'trema', terminator: '', rules: [{ input: 'a', text: 'ä' }] }
	],
	magic: [
		{
			id: 'star',
			rules: [
				{ after: 'qu', types: 'e' },
				{ after: 'a', types: 'b' }
			],
			fallback: 'x'
		},
		{ id: 'other', rules: [] }
	],
	layers: [
		{
			id: 'base',
			required: [],
			optional: ['caps_lock'],
			alternatives: [{ required: ['kana'], optional: [] }],
			keys: {
				KeyA: { text: 'a', compose: true },
				KeyB: { text: 'b', compose_as: 'B' },
				KeyC: { dead_key: 'circ' },
				KeyD: { action: 'launch_thing' },
				KeyE: { key: 'Escape', modifiers: ['control', 'nav'] },
				KeyF: { disabled: true },
				KeyG: { repeat: 1 },
				KeyH: { magic: 'star' },
				KeyI: { magic: 'star', text: '★' },
				KeyJ: { repeat: 2, text: 'r' },
				KeyK: { text: '', compose: false }
			},
			platform_keys: {
				windows: { KeyA: { text: 'w' } },
				macos: {},
				linux: { KeyB: { text: 'l' } }
			},
			ansi_keys: { KeyA: { text: 'n' } }
		}
	],
	keys: {
		KeyA: {
			name: 'a',
			caps_lock: 'separate',
			caps_layer: 'base',
			caps_shift_layer: 'base',
			caps_altgr: false,
			virtual_key: 0,
			shortcut_key: 'KeyQ'
		},
		KeyB: { caps_lock: 'unaffected', virtual_key: 255 },
		KeyC: { caps_lock: 'shift', caps_altgr: true }
	},
	remap: { KeyA: 'KeyB', CapsLock: '' },
	shortcuts: [
		{ key: 'KeyA', modifiers: ['control', 'shift'], send_key: 'KeyB', send_modifiers: ['meta'] },
		{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: [] }
	],
	tap_holds: [
		{ key: 'CapsLock', tap: { key: 'Escape' }, hold_layer: 'base', threshold_ms: 1 },
		{ key: 'Space', tap: { text: ' ' }, hold_modifier: 'nav', threshold_ms: 200 }
	],
	windows: {
		flags: ['altgr', 'shift_lock'],
		kana_key: 'AltRight',
		key_names: { sc_64: 'F13', e0_1c: 'Num Enter' },
		nls: [
			{
				key: 'F13',
				modifiers: ['shift'],
				function: 'kana',
				parameter_key: 'F14',
				keyup_function: 'up',
				keyup_parameter_key: 'F15'
			},
			{ key: 'F13', modifiers: [], function: 'kana' }
		]
	},
	exports: {
		macos: {
			format: 'bundle',
			internal_name: 'Probe layout',
			ansi_internal_name: 'Probe.ansi',
			ansi_display_name: 'Probe ANSI',
			input_source_id: 'com.example.probe',
			version: '1.0',
			keyboard_id: -5,
			ansi_keyboard_id: 7,
			icon: 'icon-1.png',
			ansi_icon: 'A.b_c.png'
		},
		windows: {
			locale: 'fr-FR',
			layout_id: '0000040c',
			dll_name: 'kbdprobe',
			copyright: 'c',
			company: 'co',
			descriptions: { '040c': 'Sonde', '0409': 'Probe' },
			language_names: { '040c': 'Français' }
		},
		linux: { name: 'probe', description: 'Probe' }
	}
};

/** The full document after `change`. */
function changed(change) {
	const doc = clone(FULL);
	change(doc);
	return doc;
}
function accepts(change, label) {
	const doc = changed(change);
	const before = clone(doc);
	assert.equal(S.validate(doc), doc, label);
	assert.deepEqual(doc, before, 'nothing added or dropped');
}
function refuses(change, path, code = 'source_invalid', base = changed) {
	const doc = base(change);
	assert.throws(
		() => S.validate(doc),
		(error) => {
			assert(error instanceof S.SourceError, String(error));
			assert.equal(error.name, 'SourceError');
			assert.deepEqual([error.code, error.path], [code, path]);
			assert.equal(error.message, `${code}: ${path}`);
			return true;
		},
		`${change} must be refused at ${path}`
	);
}

accepts(() => {});
// The smallest document: only the required records and a base layer.
const MINIMAL = {
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'm', name: 'M' },
	physical: { base: 'iso' },
	layers: [{ id: 'base', required: [], optional: [], keys: {} }]
};
assert.equal(S.validate(clone(MINIMAL)).layout.id, 'm');
const minimal = (change) => {
	const doc = clone(MINIMAL);
	change(doc);
	return doc;
};

// =====================================
// ======= 2/ Shape and header =========
// =====================================

for (const value of [null, undefined, 'x', 1, [], true])
	assert.throws(
		() => S.validate(value),
		(error) => error.code === 'source_invalid' && error.path === 'source'
	);
refuses((d) => (d.extra = 1), 'source.extra', 'source_unknown_field');
// A missing record is reported before any value is looked at.
for (const field of ['version', 'layout', 'physical'])
	refuses((d) => {
		d.format = 'other';
		delete d[field];
	}, `source.${field}`);
refuses((d) => delete d.format, 'source.format');
refuses((d) => (d.format = 'keylayout'), 'format', 'source_format');
refuses((d) => (d.version = 2), 'version', 'source_version');
refuses((d) => (d.version = '1'), 'version', 'source_version');

refuses((d) => (d.layout = []), 'layout');
refuses((d) => (d.layout.title = 'x'), 'layout.title', 'source_unknown_field');
refuses((d) => {
	d.layout.id = 'A';
	delete d.layout.name;
}, 'layout.name');
refuses((d) => {
	delete d.layout.id;
	d.layout.languages = 'fr';
}, 'layout.id');
for (const id of ['', 'A', '1a', '_a', 'a-b', 'a b', 'aB', 3])
	refuses((d) => (d.layout.id = id), 'layout.id');
refuses((d) => (d.layout.name = ''), 'layout.name');
refuses((d) => (d.layout.name = 4), 'layout.name');
for (const field of ['description', 'author'])
	refuses((d) => (d.layout[field] = 4), `layout.${field}`);
accepts((d) => (d.layout.name = '😀 𝕏'), 'astral characters are scalar values');
for (const surrogate of ['\ud800', 'a\udfffb', '\udbff'])
	refuses((d) => (d.layout.name = surrogate), 'layout.name', 'source_unicode');
accepts((d) => (d.layout.name = '\ud7ff\ue000'), 'the characters around the surrogates');
refuses((d) => (d.layout.languages = 'fr'), 'layout.languages');
refuses((d) => (d.layout.languages = ['fr', 'fr']), 'layout.languages[1]', 'source_duplicate');
refuses((d) => (d.layout.languages = ['fr', '']), 'layout.languages[1]');
accepts((d) => delete d.layout.languages);
accepts((d) => delete d.layout.description);

// =================================
// ======= 3/ Physical =============
// =================================

refuses((d) => (d.physical = 1), 'physical');
refuses((d) => (d.physical.rows = 4), 'physical.rows', 'source_unknown_field');
refuses((d) => (d.physical = { keyboard: 'jis' }), 'physical.base');
for (const base of ['jis', '', 'ISO']) refuses((d) => (d.physical = { base }), 'physical.base');
refuses((d) => (d.physical = { base: 'ansi' }), 'physical.base', 'source_base_convention');
refuses((d) => (d.physical.keyboard = 'alps'), 'physical.keyboard');
accepts((d) => (d.physical.keyboard = 'abnt'));
refuses((d) => {
	d.physical = { base: 'ansi', keyboard: 'jis' };
}, 'physical.keyboard');
for (const key of ['backslash', '1', 'Key-A', 'A ', ''])
	refuses((d) => (d.physical.ansi_extra_key = key), 'physical.ansi_extra_key');
accepts((d) => (d.physical.ansi_extra_key = 'F'));
accepts((d) => delete d.physical.ansi_swaps);
refuses((d) => (d.physical.ansi_swaps = {}), 'physical.ansi_swaps');
for (const pair of ['KeyA', ['KeyA'], ['KeyA', 'KeyB', 'KeyC']])
	refuses((d) => (d.physical.ansi_swaps = [pair]), 'physical.ansi_swaps[0]');
refuses((d) => (d.physical.ansi_swaps = [['KeyA', 'b']]), 'physical.ansi_swaps[0][1]');
refuses(
	(d) => (d.physical.ansi_swaps = [['KeyA', 'KeyA']]),
	'physical.ansi_swaps[0][1]',
	'source_duplicate'
);
refuses(
	(d) =>
		(d.physical.ansi_swaps = [
			['KeyA', 'KeyB'],
			['KeyB', 'KeyC']
		]),
	'physical.ansi_swaps[1][0]',
	'source_duplicate'
);
// The keys the ISO to ANSI derivation already moves cannot be swapped again.
for (const moved of ['IntlBackslash', 'Backslash'])
	refuses(
		(d) => (d.physical.ansi_swaps = [[moved, 'KeyA']]),
		'physical.ansi_swaps[0][0]',
		'source_duplicate'
	);
accepts((d) => (d.physical.ansi_swaps = [['Backquote', 'KeyA']]), 'the chosen key replaces it');
refuses(
	(d) => {
		delete d.physical.ansi_extra_key;
		d.physical.ansi_swaps = [['Backquote', 'KeyA']];
	},
	'physical.ansi_swaps[0][0]',
	'source_duplicate'
);
accepts((d) => {
	delete d.physical.ansi_extra_key;
	d.physical.ansi_swaps = [['Backslash', 'BracketRight']];
});

// Two different pairs whose names run together to the same text.
accepts((d) => {
	d.physical.ansi_swaps = [
		['A', 'BC'],
		['AB', 'C']
	];
});

// ===================================
// ======= 4/ Modifiers ==============
// ===================================

refuses((d) => (d.modifiers = {}), 'modifiers');
refuses((d) => (d.modifiers = [1]), 'modifiers[0]');
refuses((d) => (d.modifiers[1].x = 1), 'modifiers[1].x', 'source_unknown_field');
for (const field of ['mode', 'keys'])
	refuses((d) => {
		d.modifiers[1].id = 'nav';
		delete d.modifiers[1][field];
	}, `modifiers[1].${field}`);
refuses((d) => delete d.modifiers[1].id, 'modifiers[1].id');
refuses((d) => (d.modifiers[0].id = 'Nav'), 'modifiers[0].id');
refuses((d) => (d.modifiers[1].id = 'nav'), 'modifiers[1].id', 'source_duplicate');
for (const builtin of S.BUILTIN_MODIFIERS)
	refuses((d) => (d.modifiers[1].id = builtin), 'modifiers[1].id', 'source_duplicate');
refuses((d) => (d.modifiers[0].mode = 'toggle'), 'modifiers[0].mode');
refuses((d) => (d.modifiers[0].keys = []), 'modifiers[0].keys');
refuses((d) => (d.modifiers[0].keys = ['caps']), 'modifiers[0].keys[0]');
refuses((d) => (d.modifiers[0].keys = ['A', 'A']), 'modifiers[0].keys[1]', 'source_duplicate');
assert.deepEqual([...S.BUILTIN_MODIFIERS].sort(), [
	'alt',
	'alt_left',
	'alt_right',
	'caps_lock',
	'control',
	'control_left',
	'control_right',
	'kana',
	'meta',
	'meta_left',
	'meta_right',
	'num_lock',
	'scroll_lock',
	'shift',
	'shift_left',
	'shift_right'
]);

// ===================================
// ======= 5/ Dead keys ==============
// ===================================

refuses((d) => (d.dead_keys = 'x'), 'dead_keys');
refuses((d) => (d.dead_keys[0].x = 1), 'dead_keys[0].x', 'source_unknown_field');
for (const field of ['terminator', 'rules'])
	refuses((d) => {
		d.dead_keys[0].id = 'X';
		delete d.dead_keys[0][field];
	}, `dead_keys[0].${field}`);
refuses((d) => delete d.dead_keys[0].id, 'dead_keys[0].id');
refuses((d) => (d.dead_keys[0].id = 'Circ'), 'dead_keys[0].id');
refuses((d) => (d.dead_keys[0].name = ''), 'dead_keys[0].name');
refuses((d) => (d.dead_keys[1].id = 'circ'), 'dead_keys[1]', 'source_duplicate');
for (const field of ['state', 'action_id']) {
	refuses((d) => (d.dead_keys[0][field] = ''), `dead_keys[0].${field}`);
	for (const control of ['a\u0000', '\u001f', '\u007f', '\u009f'])
		refuses((d) => (d.dead_keys[0][field] = control), `dead_keys[0].${field}`);
	accepts((d) => (d.dead_keys[0][field] = ' ~\u00a0'));
}
refuses((d) => (d.dead_keys[0].state = 'none'), 'dead_keys[0].state', 'source_duplicate');
refuses((d) => (d.dead_keys[1].state = 'dead 1'), 'dead_keys[1].state', 'source_duplicate');
// Without a state of its own a dead key's id is its state.
refuses((d) => (d.dead_keys[0].state = 'trema'), 'dead_keys[1].state', 'source_duplicate');
refuses((d) => delete d.dead_keys[0].terminator, 'dead_keys[0].terminator');
refuses((d) => (d.dead_keys[0].terminator = 1), 'dead_keys[0].terminator');
refuses((d) => (d.dead_keys[0].rules = {}), 'dead_keys[0].rules');
refuses((d) => (d.dead_keys[1].rules = [1]), 'dead_keys[1].rules[0]');
const rule = (value) => (d) => (d.dead_keys[1].rules = [value]);
refuses(rule({ input: 'a', text: 'b', x: 1 }), 'dead_keys[1].rules[0].x', 'source_unknown_field');
refuses(rule({ text: 'b' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: 'a', input_dead_key: 'circ', text: 'b' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: '', text: 'b' }), 'dead_keys[1].rules[0].input');
refuses(
	rule({ input_dead_key: 'gone', text: 'b' }),
	'dead_keys[1].rules[0].input_dead_key',
	'source_reference'
);
refuses(rule({ input: 'a' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: 'a', text: 2 }), 'dead_keys[1].rules[0].text');
refuses(rule({ input: 'a', next: 'gone' }), 'dead_keys[1].rules[0].next', 'source_reference');
accepts(rule({ input: 'a', next: 'trema' }));
refuses(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input: 'a', text: 'b' },
			{ input: 'a', text: 'c' }
		]),
	'dead_keys[1].rules[1]',
	'source_duplicate'
);
refuses(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input_dead_key: 'circ', text: 'b' },
			{ input_dead_key: 'circ', text: 'c' }
		]),
	'dead_keys[1].rules[1]',
	'source_duplicate'
);
// The typed text "circ" and the dead key circ are different inputs.
accepts(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input: 'circ', text: 'b' },
			{ input_dead_key: 'circ', text: 'c' }
		])
);
accepts((d) => {
	d.dead_keys[1].rules = [
		{ input: 'a', text: 'b' },
		{ input: 'b', text: 'c' },
		{ input_dead_key: 'circ', text: 'b' },
		{ input_dead_key: 'trema', text: 'c' }
	];
});

// =====================================
// ======= 6/ Magic tables =============
// =====================================

refuses((d) => (d.magic = 'x'), 'magic');
refuses((d) => (d.magic[0].x = 1), 'magic[0].x', 'source_unknown_field');
refuses((d) => delete d.magic[0].id, 'magic[0].id');
refuses((d) => {
	d.magic[0].id = 'X';
	delete d.magic[0].rules;
}, 'magic[0].rules');
refuses((d) => (d.magic[0].id = 'Star'), 'magic[0].id');
refuses((d) => (d.magic[1].id = 'star'), 'magic[1]', 'source_duplicate');
refuses((d) => (d.magic[0].rules = 1), 'magic[0].rules');
const magic = (value) => (d) => (d.magic[0].rules = [value]);
refuses(magic({ after: 'a', types: 'b', x: 1 }), 'magic[0].rules[0].x', 'source_unknown_field');
refuses(magic({ types: 'b' }), 'magic[0].rules[0].after');
refuses(magic({ after: '', types: 1 }), 'magic[0].rules[0].after');
refuses(magic({ after: 1 }), 'magic[0].rules[0].types');
refuses(magic({ after: '', types: 'b' }), 'magic[0].rules[0].after');
refuses(magic({ after: 'abc', types: 'b' }), 'magic[0].rules[0].after', 'source_magic_context');
refuses(magic({ after: 'a\n', types: 'b' }), 'magic[0].rules[0].after', 'source_magic_context');
accepts(magic({ after: '😀😀', types: 'b' }), 'a context counts characters');
refuses(magic({ after: 'a', types: '' }), 'magic[0].rules[0].types');
refuses(magic({ after: 'a', types: 'x\t' }), 'magic[0].rules[0].types', 'source_magic_types');
accepts(magic({ after: 'a', types: '😀'.repeat(256) }), '256 characters');
refuses(
	magic({ after: 'a', types: 'x'.repeat(257) }),
	'magic[0].rules[0].types',
	'source_magic_types'
);
refuses(
	(d) =>
		(d.magic[0].rules = [
			{ after: 'a', types: 'b' },
			{ after: 'a', types: 'c' }
		]),
	'magic[0].rules[1]',
	'source_duplicate'
);
accepts((d) => (d.magic[0].fallback = ''));
accepts((d) => delete d.magic[0].fallback);
refuses((d) => (d.magic[0].fallback = 1), 'magic[0].fallback');
refuses((d) => (d.magic[0].fallback = 'a\r'), 'magic[0].fallback', 'source_magic_types');
refuses((d) => (d.magic[0].fallback = 'x'.repeat(257)), 'magic[0].fallback', 'source_magic_types');
assert.deepEqual(clone(S.CONTEXT_KEYS), { repeat_depths: [1, 2], context_max: 2, types_max: 256 });

// ================================
// ======= 7/ Layers ==============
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
// ======= 8/ Mappings ===========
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
// ======= 9/ Keys and remap =======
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

// ====================================
// ======= 10/ Shortcuts ==============
// ====================================

refuses((d) => (d.shortcuts = {}), 'shortcuts');
refuses((d) => (d.shortcuts[0].x = 1), 'shortcuts[0].x', 'source_unknown_field');
for (const field of ['key', 'send_key', 'send_modifiers'])
	refuses((d) => {
		d.shortcuts[0].modifiers = ['hyper'];
		delete d.shortcuts[0][field];
	}, `shortcuts[0].${field}`);
assert.throws(() => S.validate(changed((d) => delete d.shortcuts[0].modifiers)), {
	code: 'source_invalid',
	path: 'shortcuts[0].modifiers'
});
refuses((d) => (d.shortcuts[0].key = 'a'), 'shortcuts[0].key');
refuses((d) => (d.shortcuts[0].send_key = 'a'), 'shortcuts[0].send_key');
for (const field of ['modifiers', 'send_modifiers'])
	refuses(
		(d) => (d.shortcuts[0][field] = ['hyper']),
		`shortcuts[0].${field}[0]`,
		'source_reference'
	);
// The same key and modifier set is one shortcut, whatever the order of the set.
refuses(
	(d) => (d.shortcuts[1].modifiers = ['shift', 'control']),
	'shortcuts[1]',
	'source_duplicate'
);
accepts((d) => (d.shortcuts[1] = { ...d.shortcuts[0], key: 'KeyC' }));
// "controlshift" is not the pair control + shift.
accepts((d) => {
	d.modifiers.push({ id: 'controlshift', mode: 'held', keys: ['F1'] });
	d.shortcuts[1].modifiers = ['controlshift'];
});

// Validation compares the modifier sets without reordering the document's.
accepts((d) => {
	d.shortcuts[0].modifiers = ['shift', 'control'];
	d.windows.nls[0].modifiers = ['shift', 'control'];
});

// ====================================
// ======= 11/ Tap-holds ==============
// ====================================

refuses((d) => (d.tap_holds = {}), 'tap_holds');
refuses((d) => (d.tap_holds[0].x = 1), 'tap_holds[0].x', 'source_unknown_field');
for (const field of ['tap', 'threshold_ms'])
	refuses((d) => {
		d.tap_holds[0].key = 'a';
		delete d.tap_holds[0][field];
	}, `tap_holds[0].${field}`);
refuses((d) => delete d.tap_holds[0].key, 'tap_holds[0].key');
refuses((d) => (d.tap_holds[0].key = 'a'), 'tap_holds[0].key');
refuses((d) => (d.tap_holds[0].tap = {}), 'tap_holds[0].tap');
refuses((d) => delete d.tap_holds[0].hold_layer, 'tap_holds[0]');
refuses((d) => (d.tap_holds[0].hold_modifier = 'nav'), 'tap_holds[0]');
refuses((d) => (d.tap_holds[0].hold_layer = 'gone'), 'tap_holds[0].hold_layer', 'source_reference');
refuses(
	(d) => (d.tap_holds[1].hold_modifier = 'hyper'),
	'tap_holds[1].hold_modifier',
	'source_reference'
);
for (const value of [0, -1, 1.5, '1', 2 ** 53])
	refuses((d) => (d.tap_holds[0].threshold_ms = value), 'tap_holds[0].threshold_ms');
refuses((d) => (d.tap_holds[1].key = 'CapsLock'), 'tap_holds[1]', 'source_duplicate');

// ==================================
// ======= 12/ Windows ==============
// ==================================

accepts((d) => (d.windows = {}));
refuses((d) => (d.windows = []), 'windows');
refuses((d) => (d.windows.x = 1), 'windows.x', 'source_unknown_field');
refuses((d) => (d.windows.kana_key = 'f'), 'windows.kana_key');
refuses((d) => (d.windows.flags = 'altgr'), 'windows.flags');
refuses((d) => (d.windows.flags = ['A']), 'windows.flags[0]');
refuses((d) => (d.windows.flags = ['a', 'a']), 'windows.flags[1]', 'source_duplicate');
for (const names of [null, [], 'x', 4])
	refuses((d) => (d.windows.key_names = names), 'windows.key_names');
for (const scan of ['sc_6', 'sc_644', 'xsc_64', 'sc_64x', 'sc_6G', 'SC_64', 'e1_1c'])
	refuses((d) => (d.windows.key_names = { [scan]: 'x' }), `windows.key_names.${scan}`);
refuses((d) => (d.windows.key_names = { sc_64: '' }), 'windows.key_names.sc_64');
refuses((d) => (d.windows.nls = {}), 'windows.nls');
refuses((d) => (d.windows.nls[0].x = 1), 'windows.nls[0].x', 'source_unknown_field');
for (const field of ['modifiers', 'function'])
	refuses((d) => {
		d.windows.nls[0].key = 'a';
		delete d.windows.nls[0][field];
	}, `windows.nls[0].${field}`);
refuses((d) => delete d.windows.nls[0].key, 'windows.nls[0].key');
refuses((d) => (d.windows.nls[0].key = 'a'), 'windows.nls[0].key');
refuses(
	(d) => (d.windows.nls[0].modifiers = ['hyper']),
	'windows.nls[0].modifiers[0]',
	'source_reference'
);
for (const field of ['function', 'keyup_function'])
	refuses((d) => (d.windows.nls[0][field] = 'A'), `windows.nls[0].${field}`);
for (const field of ['parameter_key', 'keyup_parameter_key'])
	refuses((d) => (d.windows.nls[0][field] = 'a'), `windows.nls[0].${field}`);
refuses((d) => (d.windows.nls[1] = { ...d.windows.nls[0] }), 'windows.nls[1]', 'source_duplicate');
refuses(
	(d) => {
		d.windows.nls[0].modifiers = ['shift', 'control'];
		d.windows.nls[1].modifiers = ['control', 'shift'];
	},
	'windows.nls[1]',
	'source_duplicate'
);
accepts((d) => {
	d.modifiers.push({ id: 'controlshift', mode: 'held', keys: ['F1'] });
	d.windows.nls[0].modifiers = ['control', 'shift'];
	d.windows.nls[1].modifiers = ['controlshift'];
});

// ==================================
// ======= 13/ Exports ==============
// ==================================

accepts((d) => (d.exports = {}));
refuses((d) => (d.exports = []), 'exports');
refuses((d) => (d.exports.web = {}), 'exports.web', 'source_unknown_field');
refuses((d) => (d.exports.macos = []), 'exports.macos');
refuses((d) => (d.exports.macos.x = 1), 'exports.macos.x', 'source_unknown_field');
refuses((d) => (d.exports.macos = {}), 'exports.macos.format');
refuses((d) => (d.exports.macos.format = 'jis'), 'exports.macos.format');
for (const format of ['bundle', 'iso', 'ansi']) accepts((d) => (d.exports.macos = { format }));
const STRINGS = [
	'internal_name',
	'ansi_internal_name',
	'ansi_display_name',
	'input_source_id',
	'version'
];
for (const field of STRINGS) {
	refuses((d) => (d.exports.macos[field] = ''), `exports.macos.${field}`);
	refuses((d) => (d.exports.macos[field] = 'a\n'), `exports.macos.${field}`);
}
for (const field of ['internal_name', 'ansi_internal_name']) {
	for (const stem of ['.hidden', 'a/b', 'a\\b', 'a"b', '/a', '\\a', '"a'])
		refuses((d) => (d.exports.macos[field] = stem), `exports.macos.${field}`);
	accepts((d) => (d.exports.macos[field] = 'a'), 'one character is a name');
}
for (const field of ['icon', 'ansi_icon']) {
	for (const file of ['icon', '.a.png', 'a/b.png', ' a.png', 'a.png ', 'a.pngx', 4, ['a.png']])
		refuses((d) => (d.exports.macos[field] = file), `exports.macos.${field}`);
	accepts((d) => (d.exports.macos[field] = '1.png'));
}
for (const field of ['keyboard_id', 'ansi_keyboard_id'])
	for (const value of ['1', 1.5])
		refuses((d) => (d.exports.macos[field] = value), `exports.macos.${field}`);
for (const target of ['windows', 'linux']) {
	refuses((d) => (d.exports[target] = []), `exports.${target}`);
	refuses((d) => (d.exports[target].x = 'x'), `exports.${target}.x`, 'source_unknown_field');
	accepts((d) => (d.exports[target] = {}));
}
for (const field of ['locale', 'layout_id', 'dll_name', 'copyright', 'company'])
	refuses((d) => (d.exports.windows[field] = ''), `exports.windows.${field}`);
for (const field of ['name', 'description'])
	refuses((d) => (d.exports.linux[field] = {}), `exports.linux.${field}`);
for (const field of ['descriptions', 'language_names']) {
	for (const value of ['x', null, [], 3])
		refuses((d) => (d.exports.windows[field] = value), `exports.windows.${field}`);
	for (const lang of ['40c', '0040c', '040cx', 'x040c', '040C'])
		refuses(
			(d) => (d.exports.windows[field] = { [lang]: 'x' }),
			`exports.windows.${field}.${lang}`
		);
	refuses((d) => (d.exports.windows[field] = { '040c': '' }), `exports.windows.${field}.040c`);
}

// =====================================
// ======= 14/ Import and export =======
// =====================================

const imported = () => S.importKeylayout(XML, 'kept', 'iso');
assert.deepEqual(imported(), {
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'kept', name: 'Kept' },
	physical: { base: 'iso' },
	imported_keylayout: { text: XML, convention: 'iso' }
});
assert.equal(S.importKeylayout(XML, 'kept', 'ansi').physical.base, 'ansi');
assert.throws(() => S.importKeylayout(XML, 'Kept', 'iso'), { path: 'layout.id' });
assert.throws(() => S.importKeylayout(XML, 'kept', 'jis'), { path: 'physical.base' });
assert.throws(() => S.importKeylayout('', 'kept', 'iso'), { path: 'imported_keylayout.text' });
assert.throws(() => S.importKeylayout(undefined, 'kept', 'iso'), {
	code: 'source_invalid',
	path: 'imported_keylayout.text'
});
for (const entity of ['<!ENTITY x "y">', '<!entity x "y">'])
	assert.throws(() => S.importKeylayout(entity + XML, 'kept', 'iso'), {
		code: 'source_xml_entity',
		path: 'imported_keylayout.text'
	});
// The composer's own refusal code names what is wrong with the file.
assert.throws(
	() => S.importKeylayout('<keyboard/>', 'kept', 'iso'),
	(error) => {
		assert.equal(error.code, 'source_keylayout');
		assert.match(error.path, /^keylayout_[a-z_]+$/);
		return true;
	}
);
{
	const composer = vm.runInThisContext('LayoutComposer');
	const real = composer.parseModel;
	composer.parseModel = () => {
		throw new Error('no code here');
	};
	try {
		assert.throws(() => imported(), { code: 'source_keylayout', path: 'no code here' });
	} finally {
		composer.parseModel = real;
	}
}
const withImport = (change) => {
	const doc = imported();
	change(doc);
	return doc;
};
refuses(
	(d) => (d.imported_keylayout.x = 1),
	'imported_keylayout.x',
	'source_unknown_field',
	withImport
);
refuses(
	(d) => delete d.imported_keylayout.text,
	'imported_keylayout.text',
	'source_invalid',
	withImport
);
refuses(
	(d) => {
		d.imported_keylayout = { text: 4 };
	},
	'imported_keylayout.convention',
	'source_invalid',
	withImport
);
refuses(
	(d) => (d.imported_keylayout.text = ''),
	'imported_keylayout.text',
	'source_invalid',
	withImport
);
refuses(
	(d) => (d.imported_keylayout.convention = 'jis'),
	'imported_keylayout.convention',
	'source_invalid',
	withImport
);
refuses((d) => (d.imported_keylayout = 'x'), 'imported_keylayout', 'source_invalid', withImport);
assert.doesNotThrow(() => S.validate(withImport((d) => (d.physical.base = 'ansi'))));

/** What the preservation export refuses, as its message lists it. */
function blockers(change) {
	try {
		S.exportKeylayout(withImport(change));
	} catch (error) {
		assert.equal(error.code, 'source_export_unavailable');
		return error.path;
	}
	return '';
}
assert.equal(S.exportKeylayout(imported()), XML);
assert.equal(
	blockers((d) => (d.layout.name = 'Other')),
	'layout.name'
);
assert.equal(
	blockers((d) => (d.physical.base = 'ansi')),
	'physical.base'
);
assert.equal(
	blockers((d) => (d.physical.ansi_extra_key = 'KeyA')),
	'physical.ansi_extra_key'
);
const EDITS = {
	modifiers: [{ id: 'nav', mode: 'held', keys: ['F1'] }],
	layers: [{ id: 'base', required: [], optional: [], keys: {} }],
	dead_keys: [{ id: 'd', terminator: '', rules: [] }],
	keys: { KeyA: {} },
	remap: { KeyA: 'KeyB' },
	shortcuts: [{ key: 'KeyA', modifiers: [], send_key: 'KeyB', send_modifiers: [] }],
	tap_holds: [{ key: 'KeyA', tap: { text: 'a' }, hold_modifier: 'shift', threshold_ms: 1 }],
	windows: { kana_key: 'F1' },
	magic: [{ id: 'm', rules: [] }]
};
for (const [field, value] of Object.entries(EDITS)) {
	assert.equal(
		blockers((d) => (d[field] = value)),
		field
	);
	// An empty record edits nothing.
	assert.equal(
		blockers((d) => (d[field] = Array.isArray(value) ? [] : {})),
		''
	);
}
assert.equal(
	blockers((d) => {
		d.layout.name = 'Other';
		d.remap = { KeyA: 'KeyB' };
		d.windows = { kana_key: 'F1' };
	}),
	'layout.name, remap, windows'
);
assert.equal(
	blockers((d) => (d.exports = { macos: { format: 'bundle' } })),
	'exports.macos.format'
);
assert.equal(
	blockers((d) => (d.exports = { macos: { format: 'iso' } })),
	''
);
assert.equal(
	blockers((d) => (d.exports = {})),
	''
);
assert.equal(
	blockers((d) => (d.exports = { linux: {} })),
	''
);
assert.throws(() => S.exportKeylayout(clone(MINIMAL)), {
	code: 'source_export_unavailable',
	path: 'keylayout_generation_not_implemented'
});
assert.throws(() => S.exportKeylayout(withImport((d) => (d.version = 2))), {
	code: 'source_version'
});

// A converter takes the XML under another name or packaging, not an edit.
assert.deepEqual(
	S.conversionSource(
		withImport((d) => {
			d.layout.name = 'Other';
			d.exports = { macos: { format: 'bundle' } };
		})
	),
	{ text: XML, convention: 'iso' }
);
assert.throws(() => S.conversionSource(withImport((d) => (d.remap = { KeyA: 'KeyB' }))), {
	code: 'source_export_unavailable',
	path: 'remap'
});
assert.throws(
	() =>
		S.conversionSource(
			withImport((d) => {
				d.physical.base = 'ansi';
				d.remap = { KeyA: 'KeyB' };
			})
		),
	{ path: 'physical.base, remap' }
);
assert.throws(() => S.conversionSource(withImport((d) => (d.version = 2))), {
	code: 'source_version'
});

// ================================
// ======= 15/ Capabilities =======
// ================================

const UNAVAILABLE = [
	['linux', 'xkb', 'tooling_export_required'],
	['windows', 'klc', 'tooling_export_required'],
	['driver_macos', 'emulation', 'exporter_not_implemented'],
	['driver_linux', 'emulation', 'exporter_not_implemented'],
	['driver_windows', 'emulation', 'exporter_not_implemented'],
	['web', 'emulation', 'exporter_not_implemented']
].map(([target, artifact, reason]) => ({
	target,
	status: 'unavailable',
	artifact,
	reason,
	blockers: [reason]
}));
assert.deepEqual(S.capabilities(imported()), [
	{
		target: 'macos',
		status: 'native',
		artifact: 'keylayout',
		reason: 'original_keylayout_preserved',
		blockers: []
	},
	...UNAVAILABLE
]);
assert.deepEqual(S.capabilities(withImport((d) => (d.layout.name = 'Other')))[0], {
	target: 'macos',
	status: 'unavailable',
	artifact: 'keylayout',
	reason: 'source_edits_not_compiled',
	blockers: ['layout.name']
});
assert.throws(() => S.capabilities({}), { code: 'source_invalid' });

// ================================
// ======= 16/ Codec ==============
// ================================

const codec = { parse: JSON.parse, stringify: JSON.stringify };
assert.deepEqual(S.read(JSON.stringify(MINIMAL), codec), MINIMAL);
assert.throws(() => S.read('{}', codec), { code: 'source_invalid' });
assert.equal(S.write(MINIMAL, codec), JSON.stringify(MINIMAL));
assert.throws(() => S.write({}, codec), { code: 'source_invalid' });

// =====================================
// ======= 17/ Shared constants ========
// =====================================

assert.equal(S.FORMAT, 'ergopti-layout');
assert.equal(S.VERSION, 1);
assert.equal(S.ISO_EXTRA_KEY, 'IntlBackslash');
assert.equal(S.ANSI_EXTRA_KEY, 'Backquote');
assert.deepEqual(S.KEYBOARDS, ['jis', 'abnt']);
assert.deepEqual(clone(S.TEXT_LEVELS), [
	{ id: 'base', required: [] },
	{ id: 'shift', required: ['shift'] },
	{ id: 'altgr', required: ['alt'] },
	{ id: 'shift_altgr', required: ['shift', 'alt'] }
]);
assert(Object.isFrozen(S.TEXT_LEVELS));
for (const level of S.TEXT_LEVELS)
	assert(Object.isFrozen(level) && Object.isFrozen(level.required));
assert.deepEqual(S.SHORTCUT_MODIFIERS, ['shift', 'control', 'alt', 'meta']);
assert(Object.isFrozen(S.SHORTCUT_MODIFIERS));
// Every combination that types no text, AltGr's Control+Alt left out.
assert.deepEqual(S.shortcutKeyCombinations(), [
	['control'],
	['shift', 'control'],
	['meta'],
	['shift', 'meta'],
	['control', 'meta'],
	['shift', 'control', 'meta'],
	['alt', 'meta'],
	['shift', 'alt', 'meta']
]);

console.log('[OK] editor mutation: source model');
