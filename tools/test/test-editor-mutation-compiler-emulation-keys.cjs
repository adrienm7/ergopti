// tools/test/test-editor-mutation-compiler-emulation-keys.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (emulated keys)
 * DESCRIPTION:
 * Compiles small structured sources to the emulation table the drivers perform
 * on top of a .keylayout, and compares shortcuts, tap-holds, remaps, magic and dead keys with tables written by hand
 * from « Emulation of what no .keylayout holds » in layout-source-format.md.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. Whole tables are compared: a field written where the format says a table
 *    without that feature has none is a difference too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { layer, document } = require('./lib/editor-mutation-compiler.cjs');
const { emulate, held, select, base } = require('./lib/editor-mutation-compiler-emulation.cjs');

// ============================
// ======= 1/ Shortcuts =======
// ============================

{
	const chord = (key, modifiers, send_key, send_modifiers) => ({
		key,
		modifiers,
		send_key,
		send_modifiers
	});
	const table = emulate(
		document([base], {
			modifiers: [held('roya', 'KeyR')],
			shortcuts: [
				chord('KeyA', ['control'], 'KeyB', ['meta']),
				chord('KeyB', ['roya'], 'Escape', []),
				chord('CapsLock', [], 'KeyA', []),
				chord('ScrollLock', [], 'KeyA', []),
				chord('KeyC', [], 'ScrollLock', []),
				chord('KeyD', ['shift_left'], 'KeyA', []),
				chord('KeyE', [], 'KeyA', ['control_right'])
			]
		})
	);
	assert.deepEqual(table.shortcuts, [
		chord('KeyA', ['control'], 'KeyB', ['meta']),
		chord('KeyB', ['roya'], 'Escape', [])
	]);
	assert.deepEqual(table.not_emulated, [
		{ path: 'shortcuts[2]', reason: 'modifier_key_not_emulated' },
		{ path: 'shortcuts[3]', reason: 'physical_key_not_emulated' },
		{ path: 'shortcuts[4].send_key', reason: 'physical_key_not_emulated' },
		{ path: 'shortcuts[5]', reason: 'sided_modifier_not_emulated' },
		{ path: 'shortcuts[6]', reason: 'sided_modifier_not_emulated' }
	]);

	// A key's shortcut key: one chord per combination typing no text, sent with its own
	// modifiers; an explicit chord of the same modifiers, in any order, wins.
	const keyed = emulate(
		document([base], {
			shortcuts: [
				chord('KeyX', ['meta', 'control'], 'KeyZ', []),
				chord('KeyY', ['meta'], 'KeyZ', [])
			],
			keys: {
				KeyX: { shortcut_key: 'KeyC' },
				KeyA: { name: 'A' },
				ShiftLeft: { shortcut_key: 'KeyC' },
				KeyB: { shortcut_key: 'ScrollLock' }
			}
		})
	);
	const own = (...modifiers) => chord('KeyX', modifiers, 'KeyC', modifiers);
	assert.deepEqual(keyed.shortcuts, [
		chord('KeyX', ['meta', 'control'], 'KeyZ', []),
		chord('KeyY', ['meta'], 'KeyZ', []),
		own('control'),
		own('shift', 'control'),
		own('meta'),
		own('shift', 'meta'),
		own('shift', 'control', 'meta'),
		own('alt', 'meta'),
		own('shift', 'alt', 'meta')
	]);
	assert.deepEqual(keyed.not_emulated, [
		{ path: 'keys.ShiftLeft.shortcut_key', reason: 'modifier_key_not_emulated' },
		{ path: 'keys.KeyB.shortcut_key', reason: 'physical_key_not_emulated' }
	]);
}

{
	// A custom modifier whose name reads as two built-in ones is another chord.
	const table = emulate(
		document([base], {
			modifiers: [held('controlmeta', 'KeyR')],
			shortcuts: [
				{ key: 'KeyX', modifiers: ['controlmeta'], send_key: 'KeyZ', send_modifiers: [] }
			],
			keys: { KeyX: { shortcut_key: 'KeyC' } }
		})
	);
	assert(
		table.shortcuts.some((entry) => entry.modifiers.join('+') === 'control+meta'),
		'Control+Meta still acts as the named key'
	);
}

{
	// The table is the caller's: changing its lists leaves the source as it was.
	const source = document(
		[
			layer('base', [], { KeyA: { key: 'KeyB', modifiers: ['shift'] } }),
			layer('nav', ['roya'], {}, { optional: ['shift'] })
		],
		{
			modifiers: [held('roya', 'KeyR')],
			shortcuts: [
				{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: ['meta'] }
			]
		}
	);
	const before = structuredClone(source);
	const table = emulate(source);
	const [{ required, optional }] = table.layers[1].selectors;
	for (const list of [
		required,
		optional,
		table.layers[0].keys.KeyA.modifiers,
		table.shortcuts[0].modifiers,
		table.shortcuts[0].send_modifiers
	])
		list.push('alt');
	assert.deepEqual(source, before);
}

// ====================================
// ======= 2/ Tap-holds, remaps =======
// ====================================

{
	const nav = layer('nav', ['roya'], {});
	const hold = (key, tap, target) => ({ key, tap, ...target, threshold_ms: 180 });
	const table = emulate(
		document([base, nav], {
			modifiers: [held('roya', 'KeyR')],
			magic: [{ id: 'star', rules: [] }],
			tap_holds: [
				hold('Tab', { key: 'Escape' }, { hold_layer: 'nav' }),
				hold('Space', { text: ' ' }, { hold_modifier: 'shift' }),
				hold('KeyA', { disabled: true }, { hold_modifier: 'roya' }),
				hold('CapsLock', { text: 'x' }, { hold_layer: 'nav' }),
				hold('KeyB', { action: 'left' }, { hold_layer: 'nav' }),
				hold('KeyC', { repeat: 1 }, { hold_layer: 'nav' }),
				hold('KeyD', { magic: 'star', text: 'x' }, { hold_layer: 'nav' }),
				hold('KeyE', { text: 'x' }, { hold_modifier: 'shift_left' })
			]
		})
	);
	assert.deepEqual(table.tap_holds, [
		hold('Tab', { key: 'Escape', modifiers: [] }, { hold_layer: 'nav' }),
		hold('Space', { text: ' ' }, { hold_modifier: 'shift' }),
		hold('KeyA', { disabled: true }, { hold_modifier: 'roya' })
	]);
	assert.deepEqual(table.not_emulated, [
		{ path: 'tap_holds[3]', reason: 'modifier_key_not_emulated' },
		{ path: 'tap_holds[4].tap', reason: 'action_not_emulated' },
		{ path: 'tap_holds[5].tap', reason: 'context_key_tap_not_emulated' },
		{ path: 'tap_holds[6].tap', reason: 'context_key_tap_not_emulated' },
		{ path: 'tap_holds[7].hold_modifier', reason: 'sided_modifier_not_emulated' }
	]);
	// A table no magic key types carries no magic table.
	assert(!('magic' in table) && !('magic_types_max' in table));
}

{
	const table = emulate(
		document([base], {
			remap: {
				KeyA: 'KeyB',
				Enter: 'Escape',
				Tab: '',
				KeyC: 'Enter',
				Escape: 'ShiftLeft',
				Home: 'ScrollLock',
				Pause: 'KeyA'
			}
		})
	);
	assert.deepEqual(table.remaps, [
		{ key: 'Enter', to: 'Escape' },
		{ key: 'Tab', to: '' },
		{ key: 'KeyC', to: 'Enter' }
	]);
	assert.deepEqual(table.not_emulated, [
		{ path: 'remap.Escape', reason: 'modifier_target_not_emulated' },
		{ path: 'remap.Home', reason: 'physical_key_not_emulated' },
		{ path: 'remap.Pause', reason: 'physical_key_not_emulated' }
	]);
	// Every modifier position is one, Fn included, which no key table names.
	const modifiers = [
		'ShiftLeft',
		'ShiftRight',
		'ControlLeft',
		'ControlRight',
		'AltLeft',
		'AltRight',
		'MetaLeft',
		'MetaRight',
		'CapsLock',
		'Fn'
	];
	const remap = Object.fromEntries(modifiers.map((name) => [name, '']));
	assert.deepEqual(
		emulate(document([base], { remap })).not_emulated,
		modifiers.map((name) => ({ path: `remap.${name}`, reason: 'modifier_key_not_emulated' }))
	);
}

// =============================
// ======= 3/ Magic keys =======
// =============================

{
	const magic = [
		{ id: 'star', rules: [{ after: 'a', types: 'b' }], fallback: '?' },
		{ id: 'unused', rules: [] },
		{ id: 'plain', rules: [] }
	];
	const table = emulate(
		document(
			[
				layer('base', [], { KeyA: { magic: 'star', text: '★' }, KeyB: { magic: 'plain' } }),
				layer('shift', ['shift'], { KeyC: { text: 'C' } })
			],
			{ magic }
		)
	);
	assert.deepEqual(table.layers[0].keys, {
		KeyA: { text: '★', magic: 'star' },
		KeyB: { magic: 'plain' }
	});
	assert.deepEqual(table.magic, {
		star: { rules: [{ after: 'a', types: 'b' }], fallback: '?' },
		plain: { rules: [], fallback: '' }
	});
	assert.equal(table.magic_types_max, 256);
	assert(!('dead_keys' in table));
}

// ============================
// ======= 4/ Dead keys =======
// ============================

{
	const dead_keys = [
		{ id: 'unreached', terminator: '~', rules: [{ input: 'n', text: 'ñ' }] },
		{ id: 'grave', terminator: '`', rules: [{ input: 'a', next: 'circ' }] },
		{
			id: 'circ',
			terminator: '^',
			rules: [
				{ input: 'e', text: 'ê' },
				{ input: 'a', text: 'x', next: 'grave' },
				{ input_dead_key: 'circ', text: '^^' },
				{ input_dead_key: 'unreached', next: 'circ' }
			]
		}
	];
	const keys = {
		KeyA: { text: 'a' },
		KeyB: { text: '★', compose_as: 'j' },
		KeyC: { text: 'e', compose: false },
		KeyD: { dead_key: 'unreached' },
		KeyE: { disabled: true },
		KeyF: { key: 'Escape' },
		KeyG: { repeat: 1, text: '·', compose_as: 'e' },
		ShiftLeft: { text: 'z' },
		ScrollLock: { text: 'z' }
	};
	const nav = layer('nav', ['roya'], {
		KeyA: { text: 'a' },
		KeyB: { text: '★', compose_as: 'j' },
		KeyC: { text: 'e', compose: false },
		KeyO: { dead_key: 'circ' }
	});
	const extra = { modifiers: [held('roya', 'KeyR')], dead_keys };
	const table = emulate(document([layer('base', [], keys), nav], extra));
	// Every dead key the emulated ones lead to, in source order, and no other.
	assert.deepEqual(table.dead_keys, {
		grave: { terminator: '`', inputs: { a: { next: 'circ' } }, dead_inputs: {} },
		circ: {
			terminator: '^',
			inputs: { e: { text: 'ê' }, a: { text: 'x', next: 'grave' } },
			dead_inputs: { circ: { text: '^^' }, unreached: { next: 'circ' } }
		}
	});
	assert.deepEqual(Object.keys(table.dead_keys), ['grave', 'circ']);
	assert.deepEqual(table.layers, [
		{
			id: 'base',
			selectors: [select([])],
			native: true,
			keys: {
				KeyF: { key: 'Escape', modifiers: [] },
				KeyG: { text: '·', repeat: 1, compose: 'e' }
			},
			// What each key of a native layer answers a rule with.
			compose_keys: {
				KeyA: { text: 'a' },
				KeyB: { text: '★', compose: 'j' },
				KeyC: { text: 'e', compose: '' },
				KeyD: { dead_key: 'unreached' },
				KeyG: { text: '·', compose: 'e' }
			}
		},
		{
			id: 'nav',
			selectors: [select(['roya'])],
			native: false,
			keys: {
				KeyA: { text: 'a' },
				KeyB: { text: '★', compose: 'j' },
				KeyC: { text: 'e', compose: '' },
				KeyO: { dead_key: 'circ' }
			}
		}
	]);

	// A tap starts a dead key as a layer does.
	const tapped = emulate(
		document([base], {
			dead_keys: [dead_keys[0]],
			tap_holds: [
				{ key: 'Tab', tap: { dead_key: 'unreached' }, hold_modifier: 'shift', threshold_ms: 1 }
			]
		})
	);
	assert.deepEqual(tapped.dead_keys, {
		unreached: { terminator: '~', inputs: { n: { text: 'ñ' } }, dead_inputs: {} }
	});
	assert.deepEqual(tapped.layers[0].compose_keys, { KeyA: { text: 'a' } });

	// Dead keys only the .keylayout types leave the table as it is without them.
	const native = emulate(document([layer('base', [], keys)], { dead_keys }));
	assert(!('dead_keys' in native) && !('compose_keys' in native.layers[0]));
	assert.deepEqual(native.layers[0].keys.KeyG, { text: '·', repeat: 1 });
}

console.log('layout source compiler emulated keys: ok');
