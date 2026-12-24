// tools/test/test-editor-mutation-sourcemodel-header.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests, Header and Physical
 * DESCRIPTION:
 * Checks LayoutSource against the layout source format: a document using every
 * record is accepted unchanged, and each way of breaking its header, its
 * physical keyboard or its modifiers is refused with its code and path.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { S, MINIMAL, clone, accepts, refuses } = require('./lib/editor-mutation-sourcemodel.cjs');

// ============================
// ======= 1/ Documents =======
// ============================

accepts(() => {});
// The smallest document: only the required records and a base layer.
assert.equal(S.validate(clone(MINIMAL)).layout.id, 'm');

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

console.log('[OK] editor mutation: source model, header, physical and modifiers');
