// tools/test/test-editor-mutation-sourcemodel-bindings.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests, Shortcuts to Exports
 * DESCRIPTION:
 * Checks how LayoutSource validates the shortcuts, the tap-holds, the Windows
 * record and the export metadata of a layout source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { S, changed, accepts, refuses } = require('./lib/editor-mutation-sourcemodel.cjs');

// ====================================
// ======= 1/ Shortcuts ==============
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
// ======= 2/ Tap-holds ==============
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
// ======= 3/ Windows ==============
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
// ======= 4/ Exports ==============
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

console.log('[OK] editor mutation: source model, shortcuts, tap-holds, Windows and exports');
