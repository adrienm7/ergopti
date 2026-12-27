// tools/test/test-mutation-kbd-source-to.cjs

/**
 * ==============================================================================
 * MODULE: kbd Model -> Layout Source Behavior Test
 * DESCRIPTION:
 * Pins what kbd-dll/source.cjs toSource writes for a Windows layout: every
 * layer and key mapping, Caps Lock attributes, virtual keys, key names, dead
 * keys and their chains, the export metadata, and every refusal. Each model
 * converted here also converts back to itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { C, model, char, units, toSource, fromSource, refused, registry } = H;
const t = H.suite('kbd model to layout source');

const ALTGR = C.MOD_BITS.ctrl | C.MOD_BITS.alt;
const key = (vk, cells, attributes = 0) => ({ vk, attributes, cells });

t.check('the registry is required', () => {
	const message = /^Error: pass the physical-key registry as physicalKeys$/;
	for (const physicalKeys of [undefined, null, {}, { keys: 'KeyA' }])
		assert.throws(() => H.Source.toSource(model(), { id: 'x', physicalKeys }), message);
});

t.check('only keyboard keys with a three-digit scan code are physical keys', () => {
	const keys = {
		keys: {
			Mouse: { kind: 'mouse_button', ahk: 'SC010' },
			NoAhk: { kind: 'key' },
			Long: { kind: 'key', ahk: 'SC0100' },
			Prefixed: { kind: 'key', ahk: 'xSC010' },
			Real: { kind: 'key', ahk: 'SC01E' }
		}
	};
	const built = model({ keys: [key(C.VK.A, [char('a')])] });
	assert.deepEqual(toSource(built, {}, keys).layers[0].keys, { Real: { text: 'a' } });
	refused(
		() => toSource(model({ keys: [key(C.VK.Q, [char('q')])] }), {}, keys),
		'source_key_unplaced',
		'keys[0]'
	);
});

t.check('an invalid model is refused before anything is read', () => {
	assert.throws(() => toSource(model({ format: 'other' })), /^ModelError: kbd_format: format$/);
});

t.check('a model with nothing optional writes a source with nothing optional', () => {
	assert.deepEqual(toSource(model()), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'sample', name: 'Sample' },
		physical: { base: 'iso' },
		layers: [{ id: 'base', required: [], optional: [], keys: {} }],
		exports: {
			windows: { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdsmpl' }
		}
	});
});

t.check('the given name wins over the layout text, and a JIS model says so', () => {
	const written = toSource(model({ keyboard_type: 'jis' }), { name: 'Other' });
	assert.deepEqual(written.layout, { id: 'sample', name: 'Other' });
	assert.deepEqual(written.physical, { base: 'iso', keyboard: 'jis' });
});

t.check('every column becomes a layer named after its modifiers', () => {
	const columns = [
		0,
		C.MOD_BITS.shift,
		C.MOD_BITS.ctrl,
		C.MOD_BITS.ctrl | C.MOD_BITS.shift,
		ALTGR,
		ALTGR | C.MOD_BITS.shift,
		C.MOD_BITS.kana,
		C.MOD_BITS.kana | C.MOD_BITS.shift,
		C.MOD_BITS.ctrl | C.MOD_BITS.kana
	];
	const built = model({ flags: ['altgr'], columns });
	assert.deepEqual(
		toSource(built).layers.map((layer) => [layer.id, layer.required, layer.optional]),
		[
			['base', [], []],
			['shift', ['shift'], []],
			['control', ['control'], []],
			['shift_control', ['control', 'shift'], []],
			['altgr', ['alt_right'], []],
			['shift_altgr', ['alt_right', 'shift'], []],
			['kana', ['kana'], []],
			['shift_kana', ['shift', 'kana'], []],
			['control_kana', ['control', 'kana'], []]
		]
	);
});

t.check('a column Windows types nothing in is refused', () => {
	const unmapped = (columns, flags) =>
		refused(
			() => toSource(model({ columns, flags })),
			'source_column_unmapped',
			`columns[${columns.length - 1}]`
		);
	unmapped([0, ALTGR], []);
	unmapped([0, C.MOD_BITS.alt], ['altgr']);
	unmapped([0, C.MOD_BITS.roya], []);
	unmapped([0, C.MOD_BITS.shift, C.MOD_BITS.loya], []);
});

/** A model using every construct a source can carry. */
function richModel() {
	const spare = null;
	return model({
		flags: ['shiftlock', 'altgr'],
		copyright: 'Someone',
		company: 'Some Company',
		columns: [0, C.MOD_BITS.shift, ALTGR],
		// VK_Q on the A key, VK_A on the Q key, a letter on the Backslash key's neighbor.
		scancodes: [
			{ sc: 0x10, vk: C.VK.A },
			{ sc: 0x1e, vk: C.VK.Q }
		],
		keys: [
			key(C.VK.Q, [char('q'), char('Q'), { dead: units('^') }], C.ATTRIBUTES.caplok),
			key(C.VK.A, [char('a'), { ligature: [0x41, 0x42] }, spare], C.ATTRIBUTES.caplokaltgr),
			key(C.VK.TAB, [char('\t'), spare, spare])
		],
		dead_keys: [
			{
				dead: units('^'),
				name: 'CIRCUMFLEX',
				rules: [
					{ base: units('a'), result: units('â') },
					{ base: units('^'), result: units('¨'), dead: true },
					{ base: units('¨'), result: units('ŵ') }
				]
			},
			{ dead: units('¨'), rules: [{ base: units('e'), result: units('ë') }] }
		],
		key_names: [
			{ sc: 0x01, name: 'Esc' },
			{ sc: 0x10, name: 'First' },
			{ sc: 0x54, name: 'Spare' }
		],
		key_names_ext: [
			{ sc: 0x1c, name: 'Num Enter' },
			{ sc: 0x46, name: 'Break' }
		],
		descriptions: [{ lang: 'FR-FR', text: 'Disposition' }],
		language_names: [{ lang: 'Fr', text: 'Français' }]
	});
}

t.check('a layout is written as its complete source', () => {
	assert.deepEqual(toSource(richModel()), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'sample', name: 'Sample' },
		physical: { base: 'iso' },
		layers: [
			{
				id: 'base',
				required: [],
				optional: [],
				keys: { KeyA: { text: 'q' }, KeyQ: { text: 'a' }, Tab: { text: '\t' } }
			},
			{
				id: 'shift',
				required: ['shift'],
				optional: [],
				keys: { KeyA: { text: 'Q' }, KeyQ: { text: 'AB' } }
			},
			{
				id: 'altgr',
				required: ['alt_right'],
				optional: [],
				keys: { KeyA: { dead_key: 'dead_005e' } }
			}
		],
		keys: {
			KeyA: { caps_lock: 'shift', virtual_key: C.VK.Q },
			KeyQ: { caps_altgr: true, virtual_key: C.VK.A, name: 'First' },
			Escape: { name: 'Esc' },
			NumpadEnter: { name: 'Num Enter' }
		},
		dead_keys: [
			{
				id: 'dead_005e',
				name: 'CIRCUMFLEX',
				terminator: '^',
				rules: [
					{ input: 'a', text: 'â' },
					// A pending dead key pressed again is its own input only.
					{ input: '^', next: 'dead_00a8' },
					{ input: '¨', text: 'ŵ' },
					{ input_dead_key: 'dead_00a8', text: 'ŵ' }
				]
			},
			{ id: 'dead_00a8', terminator: '¨', rules: [{ input: 'e', text: 'ë' }] }
		],
		windows: {
			flags: ['shiftlock', 'altgr'],
			key_names: { sc_54: 'Spare', e0_46: 'Break' }
		},
		exports: {
			windows: {
				locale: 'fr-FR',
				layout_id: '0000040c',
				dll_name: 'kbdsmpl',
				copyright: 'Someone',
				company: 'Some Company',
				descriptions: { 'fr-fr': 'Disposition' },
				language_names: { fr: 'Français' }
			}
		}
	});
});

t.check('a name Windows gives an unknown scan code keeps two hexadecimal digits', () => {
	const built = model({ key_names: [{ sc: 0x05, name: 'Five' }] });
	assert.deepEqual(toSource(built, {}, registry({})).windows, { key_names: { sc_05: 'Five' } });
});

t.check('the source converts back to the same tables', () => {
	const built = richModel();
	// The unplaced names return sorted with the placed ones; lang keys are lowercased.
	const back = fromSource(toSource(built));
	assert.deepEqual(back.omitted, []);
	assert.deepEqual(back.model, {
		...built,
		descriptions: [{ lang: 'fr-fr', text: 'Disposition' }],
		language_names: [{ lang: 'fr', text: 'Français' }],
		keys: [built.keys[2], built.keys[1], built.keys[0]]
	});
});

t.check('a moved key keeps its character on the scan code it moved to', () => {
	const built = model({
		scancodes: [{ sc: 0x1e, vk: C.VK.Q }],
		keys: [key(C.VK.Q, [char('q')])]
	});
	assert.deepEqual(toSource(built).layers[0].keys, { KeyA: { text: 'q' } });
});

t.check('the keypad and JIS keys keep their standard virtual keys', () => {
	const pad = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => `Numpad${n}`);
	const keys = [
		...pad.map((code, n) => key(C.VK[`NUMPAD${n}`], [char(String(n))])),
		key(C.VK.DECIMAL, [char(',')]),
		key(C.VK.OEM_AX, [char('¥')]),
		key(C.VK.NONCONVERT, [char('n')])
	];
	const scancodes = [
		{ sc: 0x7d, vk: C.VK.OEM_AX },
		{ sc: 0x7b, vk: C.VK.NONCONVERT }
	];
	const written = toSource(model({ keys, scancodes }));
	assert.equal(written.keys, undefined);
	assert.deepEqual(Object.keys(written.layers[0].keys), [
		...pad,
		'NumpadDecimal',
		'IntlYen',
		'NonConvert'
	]);
});

t.check('a key no scan code reaches is refused', () => {
	refused(
		() => toSource(model({ keys: [key(C.VK.A, [null]), key(0x07, [null])] })),
		'source_key_unplaced',
		'keys[1]'
	);
});

t.check('two scan codes on one virtual key are refused', () => {
	const scancodes = [
		{ sc: 0x10, vk: C.VK.B },
		{ sc: 0x11, vk: C.VK.B }
	];
	refused(() => toSource(model({ scancodes })), 'source_scancode_shared', 'scancodes[1]');
});

t.check('SGCAPS and KANALOK rows have no source form', () => {
	const sg = { ...key(C.VK.A, [null], C.ATTRIBUTES.sgcaps), caps_cells: [null] };
	refused(() => toSource(model({ keys: [sg] })), 'source_sgcaps_unsupported', 'keys[0]');
	const kana = key(C.VK.A, [null], C.ATTRIBUTES.kanalok);
	refused(() => toSource(model({ keys: [kana] })), 'source_kanalok_unsupported', 'keys[0]');
});

t.done();
