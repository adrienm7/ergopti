// tools/test/test-editor-mutation-compiler-shortcuts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (omissions and shortcut levels)
 * DESCRIPTION:
 * Compiles small structured sources and compares what a target leaves out and
 * the shortcut levels it adds.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. One small source per rule: a wrong row, reason or refusal names its rule.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	UNUSED,
	LETTERS,
	X_AS_C,
	base,
	layer,
	document,
	shortcutSource,
	compile,
	rows,
	selectors
} = require('./lib/editor-mutation-compiler.cjs');

// ===========================================
// ======= 1/ What a target leaves out =======
// ===========================================

{
	const source = document(
		[
			layer('base', [], {
				KeyA: { text: 'a' },
				CapsLock: { text: 'z' },
				ScrollLock: { text: 'z' },
				Convert: { text: 'z' },
				MacCode66: { text: '*' },
				KeyB: { disabled: true },
				Enter: { disabled: true },
				KeyC: { action: 'arrow_left' },
				KeyD: { key: 'ArrowLeft', modifiers: ['shift'] },
				KeyE: { repeat: 1 },
				KeyF: { magic: 'star' }
			})
		],
		{
			magic: [{ id: 'star', rules: [] }],
			shortcuts: [{ key: 'KeyA', modifiers: ['meta'], send_key: 'KeyB', send_modifiers: ['meta'] }],
			tap_holds: [{ key: 'Tab', tap: { text: 't' }, hold_modifier: 'shift', threshold_ms: 200 }],
			windows: { flags: ['altgr'] },
			keys: { KeyA: { name: 'A', caps_lock: 'shift', caps_altgr: true, shortcut_key: 'Enter' } }
		}
	);
	const common = [
		{ path: 'shortcuts.KeyA', reason: 'shortcut_output_not_in_keylayout' },
		{ path: 'tap_holds.Tab', reason: 'tap_hold_not_in_keylayout' },
		{ path: 'windows', reason: 'windows_only_flags' },
		{ path: 'keys.KeyA.caps_lock', reason: 'layer_selection_owns_caps_lock' },
		{ path: 'keys.KeyA.caps_altgr', reason: 'layer_selection_owns_caps_lock' }
	];
	const at = (key, reason) => ({ path: `layers.base.keys.${key}`, reason });
	const context = [
		at('KeyC', 'action_not_in_keylayout'),
		at('KeyD', 'key_chord_not_in_keylayout'),
		at('KeyE', 'context_key_not_in_keylayout'),
		at('KeyF', 'context_key_not_in_keylayout')
	];
	const unplaced = [
		at('CapsLock', 'physical_key_not_in_keylayout'),
		at('ScrollLock', 'physical_key_not_in_keylayout'),
		at('Convert', 'physical_key_not_in_keylayout')
	];
	const macos = compile(source);
	assert.deepEqual(macos.omitted, [...common, ...unplaced, ...context]);
	// The disabled Enter types nothing instead of its carriage return.
	assert.deepEqual(rows(macos.text)[0], { 0: 'a', 11: UNUSED, 36: UNUSED, 66: '*' });
	for (const platform of ['linux', 'windows']) {
		const compiled = compile(source, { platform });
		assert.deepEqual(compiled.omitted, [
			...common,
			...unplaced,
			at('MacCode66', `mac_only_key_code_not_in_${platform}`),
			at('KeyB', 'disabled_key_is_empty_cell'),
			...context
		]);
		assert.deepEqual(rows(compiled.text)[0], { 0: 'a', 36: UNUSED });
	}
	// Every modifier position is left to macOS, whatever its code.
	const modifiers = [
		'ShiftLeft',
		'ShiftRight',
		'ControlLeft',
		'ControlRight',
		'AltLeft',
		'AltRight',
		'MetaLeft',
		'MetaRight',
		'CapsLock'
	];
	const keys = Object.fromEntries(modifiers.map((name) => [name, { text: 'z' }]));
	const compiled = compile(document([layer('base', [], keys)]));
	assert.deepEqual(
		compiled.omitted,
		modifiers.map((name) => at(name, 'physical_key_not_in_keylayout'))
	);
	assert.deepEqual(rows(compiled.text), [{}]);
}

// ==================================
// ======= 2/ Shortcut levels =======
// ==================================

// The combinations of Shift, Control, Alt and Meta that type no text, without Control+Alt.
const FREE = [
	'anyControl caps?',
	'anyShift anyControl caps?',
	'command caps?',
	'anyShift command caps?',
	'anyControl command caps?',
	'anyShift anyControl command caps?',
	'anyOption command caps?',
	'anyShift anyOption command caps?'
];

{
	// No layer selects them: one more keyMap, on the default one, with these keys only.
	for (const platform of ['macos', 'linux']) {
		const compiled = compile(shortcutSource([base], X_AS_C), { platform });
		const model = Composer.parseModel(compiled.text);
		assert.deepEqual(selectors(compiled.text), [[''], FREE]);
		assert.deepEqual([...model.bases.get('layout')], [[1, ['layout', 0]]]);
		assert.deepEqual(
			[...model.keyMapSets.get('layout').get(1)],
			[[7, { kind: 'output', value: 'c' }]]
		);
		assert.deepEqual(compiled.omitted, []);
	}
	// The KLC exchanges virtual keys instead: no such level.
	const windows = compile(shortcutSource([base], X_AS_C), { platform: 'windows' });
	assert.deepEqual(selectors(windows.text), [['']]);
	assert.deepEqual(windows.omitted, []);
	// A key with no shortcut_key asks for none, and has nothing to report.
	const named = compile(shortcutSource([base], { KeyX: { name: 'x' } }));
	assert.deepEqual(selectors(named.text), [['']]);
	assert.deepEqual(named.omitted, []);
}

{
	// A layer requiring Command or Control is changed in place, both keys read before
	// either changes, and the combinations left get the added keyMap.
	const command = layer(
		'command',
		['meta'],
		{ KeyX: { text: '1' }, KeyC: { text: '2' } },
		{ optional: ['shift', 'caps_lock'] }
	);
	const exchange = { KeyX: { shortcut_key: 'KeyC' }, KeyC: { shortcut_key: 'KeyX' } };
	const compiled = compile(shortcutSource([base, command], exchange));
	assert.deepEqual(rows(compiled.text), [
		{ 7: 'x', 8: 'c', 9: 'v' },
		{ 7: '2', 8: '1' },
		{ 7: 'c', 8: 'x' }
	]);
	assert.deepEqual(selectors(compiled.text)[2], [
		'anyControl caps?',
		'anyShift anyControl caps?',
		'anyControl command caps?',
		'anyShift anyControl command caps?',
		'anyOption command caps?',
		'anyShift anyOption command caps?'
	]);
	assert.deepEqual(compiled.omitted, []);
	// The named key types nothing on that layer: neither does this one.
	const absent = compile(shortcutSource([base, command], { KeyX: { shortcut_key: 'KeyV' } }));
	assert.deepEqual(rows(absent.text)[1], { 8: '2' });
	assert.deepEqual(rows(absent.text)[2], { 7: 'v' });

	// A layer that answers a combination only on its alternative is found too.
	const alternative = layer(
		'control',
		['control', 'shift'],
		{ KeyC: { text: '3' } },
		{ alternatives: [{ required: ['control'], optional: [] }] }
	);
	const other = compile(shortcutSource([base, alternative], X_AS_C));
	assert.deepEqual(rows(other.text)[1], { 7: '3', 8: '3' });
	assert.deepEqual(selectors(other.text)[2], FREE.slice(2));

	// A sided modifier answers no combination: the layer keeps its keys.
	const sided = layer('sided', ['control_right'], { KeyC: { text: '4' } });
	const right = compile(shortcutSource([base, sided], X_AS_C));
	assert.deepEqual(rows(right.text)[1], { 8: '4' });
	assert.deepEqual(selectors(right.text)[2], FREE);
}

{
	// Every combination answered by a shortcut layer: no keyMap is added, and the named
	// key typing nothing on the base layer matters to none.
	const all = [
		layer('command', ['meta'], { KeyC: { text: '1' } }, { optional: ['shift', 'control', 'alt'] }),
		layer('control', ['control'], { KeyC: { text: '2' } }, { optional: ['shift'] })
	];
	const bare = layer('base', [], { KeyX: { text: 'x' } });
	const compiled = compile(shortcutSource([bare, ...all], X_AS_C));
	assert.deepEqual(rows(compiled.text), [{ 7: 'x' }, { 7: '1', 8: '1' }, { 7: '2', 8: '2' }]);
	assert.deepEqual(compiled.omitted, []);

	// A named key typing nothing by default gives the added keyMap no row: none is added.
	const nothing = compile(shortcutSource([bare], X_AS_C));
	assert.deepEqual(selectors(nothing.text), [['']]);
	assert.deepEqual(nothing.omitted, [
		{ path: 'keys.KeyX.shortcut_key', reason: 'shortcut_key_types_nothing_in_keylayout' }
	]);
}

{
	// A text layer answering a combination keeps its text there, which is reported.
	const text = { KeyC: { text: 'T' } };
	const report = [
		{ path: 'keys.KeyX.shortcut_key', reason: 'shortcut_level_types_text_in_keylayout' }
	];
	const optional = layer('shift', ['shift'], text, { optional: ['meta'] });
	const shadowed = compile(shortcutSource([base, optional], X_AS_C));
	assert.deepEqual(rows(shadowed.text)[1], { 8: 'T' });
	assert.deepEqual(shadowed.omitted, report);
	assert.deepEqual(
		selectors(shadowed.text)[2],
		FREE.filter((keys) => keys !== 'anyShift command caps?')
	);
	// One text selector among a layer's makes it a text layer.
	const mixed = layer('mixed', ['meta'], text, {
		alternatives: [{ required: ['shift'], optional: [] }]
	});
	const kept = compile(shortcutSource([base, mixed], X_AS_C));
	assert.deepEqual(rows(kept.text)[1], { 8: 'T' });
	assert.deepEqual(kept.omitted, report);
}

{
	// A key or a named key the target cannot place is reported, once.
	const keys = {
		CapsLock: { shortcut_key: 'KeyC' },
		KeyX: { shortcut_key: 'ScrollLock' },
		KeyV: { shortcut_key: 'ShiftLeft' },
		MacCode66: { shortcut_key: 'KeyC' },
		KeyC: { shortcut_key: 'MacCode77' }
	};
	const layers = [layer('base', [], { ...LETTERS, MacCode77: { text: '7' } })];
	const reason = (key, text) => ({ path: `keys.${key}.shortcut_key`, reason: text });
	const unplaced = ['CapsLock', 'KeyX', 'KeyV'].map((key) =>
		reason(key, 'physical_key_not_in_keylayout')
	);
	const macos = compile(shortcutSource(layers, keys));
	assert.deepEqual(macos.omitted, unplaced);
	assert.deepEqual(rows(macos.text)[1], { 8: '7', 66: 'c' });
	const linux = compile(shortcutSource(layers, keys), { platform: 'linux' });
	assert.deepEqual(linux.omitted.slice(1), [
		...unplaced,
		reason('MacCode66', 'mac_only_key_code_not_in_linux'),
		reason('KeyC', 'mac_only_key_code_not_in_linux')
	]);
	assert.deepEqual(selectors(linux.text), [['']]);
}

console.log('layout source compiler omissions and shortcut levels: ok');
