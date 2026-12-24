// tools/test/lib/editor-mutation-sourcemodel.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Test Fixtures
 * DESCRIPTION:
 * The documents and assertions the test-editor-mutation-sourcemodel-*.cjs files
 * share: FULL uses every record of the layout source format
 * ({layout.format}/schema/layout-source-format.md), MINIMAL only the required
 * ones.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./layout-editor-package.cjs');

loadEditorPackage();
const S = vm.runInThisContext('LayoutSource');
const clone = (value) => JSON.parse(JSON.stringify(value));

// ============================
// ======= 1/ Documents =======
// ============================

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

/** A .keylayout the preservation import takes. */
const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-1" name="Kept" maxout="1">',
	'<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>',
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>',
	'<keyMapSet id="s"><keyMap index="0"><key code="0" output="q"/></keyMap></keyMapSet>',
	'</keyboard>'
].join('\n');

// =============================
// ======= 2/ Assertions =======
// =============================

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

// The smallest document: only the required records and a base layer.
const MINIMAL = {
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'm', name: 'M' },
	physical: { base: 'iso' },
	layers: [{ id: 'base', required: [], optional: [], keys: {} }]
};
const minimal = (change) => {
	const doc = clone(MINIMAL);
	change(doc);
	return doc;
};

module.exports = { S, XML, FULL, MINIMAL, clone, changed, accepts, refuses, minimal };
