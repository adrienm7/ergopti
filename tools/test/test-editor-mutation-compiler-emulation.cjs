// tools/test/test-editor-mutation-compiler-emulation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (emulation layers)
 * DESCRIPTION:
 * Compiles small structured sources to the emulation table the drivers perform
 * on top of a .keylayout, and compares the table, its modifiers and layers with tables written by hand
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
const {
	Compiler,
	TABLES,
	layer,
	document,
	refuses
} = require('./lib/editor-mutation-compiler.cjs');
const { emulate, held, select, base } = require('./lib/editor-mutation-compiler-emulation.cjs');

// =====================================
// ======= 1/ Table and refusals =======
// =====================================

{
	assert.deepEqual(emulate(document([base])), {
		format: 'ergopti-layout-emulation',
		version: 1,
		layout: 'demo',
		platform: 'macos',
		modifiers: [],
		layers: [{ id: 'base', selectors: [select([])], native: true, keys: {} }],
		shortcuts: [],
		tap_holds: [],
		remaps: [],
		not_emulated: []
	});
	assert.equal(emulate(document([base]), 'linux').platform, 'linux');
	refuses(() => emulate(document([base]), 'bsd'), 'source_platform', 'bsd');
	refuses(() => emulate(document([base]), 'toString'), 'source_platform', 'toString');
	refuses(() => emulate({ ...document([base]), version: 2 }), 'source_version', 'version');
	const preserved = document([base], {
		imported_keylayout: {
			text: Compiler.compileKeylayout(document([base]), TABLES).text,
			convention: 'iso'
		}
	});
	refuses(() => emulate(preserved), 'source_imported_preserved', 'imported_keylayout');
}

// ===================================
// ======= 2/ Custom modifiers =======
// ===================================

{
	const source = document([base], {
		modifiers: [
			held('roya', 'KeyR', 'CapsLock', 'AltRight', 'ScrollLock'),
			{ id: 'loya', mode: 'locked', keys: ['ControlLeft'] }
		]
	});
	const unseen = [
		{ path: 'modifiers.roya.keys[3]', reason: 'physical_key_not_emulated' },
		{ path: 'modifiers.loya.keys[0]', reason: 'modifier_key_not_emulated' }
	];
	const macos = emulate(source, 'macos');
	const modifiers = [
		held('roya', 'KeyR', 'CapsLock', 'AltRight'),
		{ id: 'loya', mode: 'locked', keys: [] }
	];
	assert.deepEqual(macos.modifiers, modifiers);
	assert.deepEqual(macos.not_emulated, unseen);
	// Only macOS needs an integration to see Caps Lock pressed and released.
	assert.deepEqual(macos.requires, [
		{ path: 'modifiers.roya.keys[1]', requirement: 'karabiner_integration' }
	]);
	for (const platform of ['linux', 'windows']) {
		const table = emulate(source, platform);
		assert.deepEqual(table.modifiers, modifiers);
		assert.deepEqual(table.not_emulated, unseen);
		assert(!('requires' in table), platform);
	}
}

// =========================
// ======= 3/ Layers =======
// =========================

{
	const keys = {
		KeyA: { text: 'a' },
		KeyB: { key: 'ArrowLeft', modifiers: ['shift', 'control'] },
		KeyC: { key: 'Escape' },
		KeyD: { disabled: true },
		KeyE: { repeat: 2 },
		KeyF: { repeat: 1, text: '·' },
		KeyG: { action: 'arrow_left' },
		KeyH: { key: 'MouseLeft' },
		KeyI: { key: 'ScrollLock' },
		ScrollLock: { key: 'Escape' },
		ShiftLeft: { key: 'Escape' }
	};
	const performed = {
		KeyB: { key: 'ArrowLeft', modifiers: ['shift', 'control'] },
		KeyC: { key: 'Escape', modifiers: [] },
		KeyE: { repeat: 2 },
		KeyF: { text: '·', repeat: 1 }
	};
	const skipped = (id) => [
		{ path: `layers.${id}.keys.KeyG`, reason: 'action_not_emulated' },
		{ path: `layers.${id}.keys.KeyH`, reason: 'physical_key_not_emulated' },
		{ path: `layers.${id}.keys.KeyI`, reason: 'physical_key_not_emulated' },
		{ path: `layers.${id}.keys.ScrollLock`, reason: 'physical_key_not_emulated' },
		{ path: `layers.${id}.keys.ShiftLeft`, reason: 'modifier_key_not_emulated' }
	];
	const modifiers = [held('roya', 'KeyR')];
	// A native layer holds what the .keylayout leaves out; an emulated one every mapping.
	const table = emulate(
		document(
			[
				layer('base', [], keys),
				layer('nav', ['roya'], keys, {
					optional: ['shift'],
					alternatives: [select(['roya', 'alt_right'], ['caps_lock'])]
				})
			],
			{ modifiers }
		)
	);
	assert.deepEqual(table.layers, [
		{ id: 'base', selectors: [select([])], native: true, keys: performed },
		{
			id: 'nav',
			selectors: [select(['roya'], ['shift']), select(['roya', 'alt_right'], ['caps_lock'])],
			native: false,
			keys: { KeyA: { text: 'a' }, ...performed, KeyD: { disabled: true } }
		}
	]);
	assert.deepEqual(table.not_emulated, [...skipped('base'), ...skipped('nav')]);
	assert(!('magic' in table), 'no key types a magic rule');
}

{
	// One alternative the .keylayout has no token for makes the layer emulated.
	const modifiers = [held('roya', 'KeyR')];
	const mixed = layer(
		'nav',
		['shift'],
		{ KeyA: { text: 'A' } },
		{ alternatives: [select(['roya'])] }
	);
	const { layers } = emulate(document([base, mixed], { modifiers }));
	assert.equal(layers[1].native, false);
	assert.deepEqual(layers[1].keys, { KeyA: { text: 'A' } });

	// The engine selects by what every driver reports: each side but AltGr is unseen.
	const emulatedWith = (id) => {
		const nav = layer('nav', ['roya', id], { KeyA: { text: 'A' } });
		const table = emulate(document([base, nav], { modifiers }));
		return { layer: table.layers[1], skipped: table.not_emulated };
	};
	for (const id of ['shift', 'control', 'alt', 'alt_right', 'meta', 'caps_lock'])
		assert.deepEqual(
			emulatedWith(id),
			{
				layer: {
					id: 'nav',
					selectors: [select(['roya', id])],
					native: false,
					keys: { KeyA: { text: 'A' } }
				},
				skipped: []
			},
			id
		);
	for (const id of ['shift_left', 'control_right', 'alt_left', 'meta_left', 'num_lock'])
		assert.deepEqual(
			emulatedWith(id),
			{
				layer: {
					id: 'nav',
					selectors: [select(['roya', id])],
					native: false,
					keys: {},
					selectable: false
				},
				skipped: [{ path: 'layers.nav', reason: 'sided_modifier_not_emulated' }]
			},
			id
		);
	// An optional side needs reporting too.
	const optional = layer('nav', ['roya'], {}, { optional: ['shift_left'] });
	assert.equal(emulate(document([base, optional], { modifiers })).layers[1].selectable, false);

	// A layer native on macOS and not on Linux: its side is not reported there.
	const right = layer('right', ['shift_right'], { KeyA: { text: 'R' } });
	assert.equal(emulate(document([base, right])).layers[1].native, true);
	assert.deepEqual(emulate(document([base, right]), 'linux').layers[1], {
		id: 'right',
		selectors: [select(['shift_right'])],
		native: false,
		keys: {},
		selectable: false
	});

	// Kana is a native level, unless Alt already selects a layer.
	const kana = layer('kana', ['kana'], { KeyA: { text: 'k' } });
	const alone = emulate(document([base, kana]));
	assert.equal(alone.layers[1].native, true);
	assert.deepEqual(alone.not_emulated, []);
	const taken = emulate(document([base, kana, layer('altgr', ['alt'])]));
	assert.equal(taken.layers[1].selectable, false);
	assert.deepEqual(taken.not_emulated, [
		{ path: 'layers.kana', reason: 'kana_level_taken_by_alt' }
	]);
}

{
	// Each platform emulates its own mappings, and a character remap moves them.
	const nav = layer(
		'nav',
		['roya'],
		{ KeyA: { text: '1' }, KeyB: { text: '2' } },
		{ platform_keys: { windows: { KeyA: { text: 'W' } } }, ansi_keys: { KeyA: { text: 'ansi' } } }
	);
	const source = document([base, nav], {
		modifiers: [held('roya', 'KeyR')],
		remap: { KeyA: 'KeyB' }
	});
	assert.deepEqual(emulate(source).layers[1].keys, { KeyA: { text: '2' }, KeyB: { text: '2' } });
	const plain = { ...source, remap: {} };
	assert.deepEqual(emulate(plain, 'windows').layers[1].keys, {
		KeyA: { text: 'W' },
		KeyB: { text: '2' }
	});
	assert.deepEqual(emulate(source).remaps, [], 'the .keylayout holds this remap');
}

console.log('layout source compiler emulation layers: ok');
