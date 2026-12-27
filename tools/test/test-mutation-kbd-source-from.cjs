// tools/test/test-mutation-kbd-source-from.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source -> kbd Model Columns and Keys Behavior Test
 * DESCRIPTION:
 * Pins what kbd-dll/source.cjs fromSource makes of a source's layers and keys:
 * the columns and their refusals, the alternatives and layers Windows cannot
 * hold, the cells, the virtual keys, the shared rows of two physical keys and
 * the shortcut-key exchange.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { C, fromSource, doc, layer, pair, char, units, refused, registry } = H;
const t = H.suite('layout source to kbd columns and keys');

const ALTGR = C.MOD_BITS.ctrl | C.MOD_BITS.alt;
const vksOf = (model) => model.keys.map((key) => key.vk);

t.check('Windows export metadata is required', () => {
	const source = doc(pair());
	delete source.exports.windows;
	refused(() => fromSource(source), 'source_windows_metadata', 'exports.windows');
	delete source.exports;
	refused(() => fromSource(source), 'source_windows_metadata', 'exports.windows');
});

t.check('the model carries the layout identity and optional texts', () => {
	const plain = fromSource(doc(pair()));
	assert.deepEqual(plain.omitted, []);
	assert.deepEqual(plain.model, {
		format: H.Model.FORMAT,
		version: H.Model.VERSION,
		dll_name: 'kbdsmpl',
		layout_text: 'Sample',
		locale_name: 'fr-FR',
		lcid: '040c',
		version_string: '1.0',
		copyright: '',
		company: '',
		flags: [],
		columns: [0, C.MOD_BITS.shift],
		scancodes: [],
		keys: [],
		dead_keys: [],
		key_names: [],
		key_names_ext: [],
		descriptions: [],
		language_names: []
	});
	const source = doc(pair(), { windows: { flags: ['shiftlock'] } });
	Object.assign(source.exports.windows, {
		copyright: 'Someone',
		company: 'Some Company',
		descriptions: { 'fr-fr': 'Disposition', 'en-us': 'Layout' },
		language_names: { fr: 'Français' }
	});
	const rich = fromSource(source).model;
	assert.equal(rich.copyright, 'Someone');
	assert.equal(rich.company, 'Some Company');
	assert.deepEqual(rich.flags, ['shiftlock']);
	assert.deepEqual(rich.descriptions, [
		{ lang: 'fr-fr', text: 'Disposition' },
		{ lang: 'en-us', text: 'Layout' }
	]);
	assert.deepEqual(rich.language_names, [{ lang: 'fr', text: 'Français' }]);
});

t.check('a model the checks refuse is not returned', () => {
	const source = doc(pair());
	source.exports.windows.dll_name = 'Not A Name';
	assert.throws(() => fromSource(source), /^ModelError: kbd_dll_name: dll_name$/);
});

t.check('modifiers give the column bits, AltGr flagged once', () => {
	const layers = [
		layer('base', []),
		layer('shift', ['shift']),
		layer('control', ['control']),
		layer('altgr', ['alt_right']),
		layer('option', ['alt', 'shift']),
		layer('kana', ['kana'], {}, { optional: ['shift'] })
	];
	const { model, omitted } = fromSource(doc(layers));
	assert.deepEqual(model.columns, [0, 1, C.MOD_BITS.ctrl, ALTGR, ALTGR | 1, C.MOD_BITS.kana]);
	assert.deepEqual(model.flags, ['altgr']);
	assert.deepEqual(omitted, []);
	const stated = fromSource(doc(layers, { windows: { flags: ['altgr', 'shiftlock'] } }));
	assert.deepEqual(stated.model.flags, ['altgr', 'shiftlock']);
});

t.check('either Alt alone sets the AltGr flag', () => {
	for (const id of ['alt', 'alt_right']) {
		const { model } = fromSource(doc([...pair(), layer('third', [id])]));
		assert.deepEqual([model.flags, model.columns], [['altgr'], [0, 1, ALTGR]], id);
	}
});

t.check('with AltGr, a modifier Windows has not is still no column', () => {
	const layers = [...pair(), layer('altgr', ['alt_right']), layer('command', ['meta'])];
	const { model, omitted } = fromSource(doc(layers));
	assert.deepEqual(model.columns, [0, 1, ALTGR]);
	assert.deepEqual(omitted, [{ path: 'layers.command', reason: 'no_windows_column' }]);
});

t.check('layers Windows has no column for are listed, their alternatives only if it has', () => {
	const layers = [
		...pair(),
		layer(
			'command',
			['meta'],
			{},
			{
				alternatives: [{ required: ['meta', 'shift'] }, { required: ['control'] }]
			}
		),
		layer(
			'control',
			['control'],
			{},
			{
				alternatives: [
					{ required: ['control'] },
					{ required: ['meta'] },
					{ required: ['alt'] },
					{ required: ['shift'] }
				]
			}
		)
	];
	const { model, omitted } = fromSource(doc(layers));
	assert.deepEqual(model.columns, [0, 1, C.MOD_BITS.ctrl]);
	const alternative = (path) => ({ path, reason: 'alternative_selector_not_on_windows' });
	assert.deepEqual(omitted, [
		alternative('layers.command.alternatives[1]'),
		{ path: 'layers.command', reason: 'no_windows_column' },
		alternative('layers.control.alternatives[1]'),
		alternative('layers.control.alternatives[2]'),
		alternative('layers.control.alternatives[3]')
	]);
});

t.check('two layers of one column, or no base column first, are refused', () => {
	const twice = [...pair(), layer('again', ['shift'])];
	refused(() => fromSource(doc(twice)), 'source_column_duplicate', 'layers.again');
	refused(() => fromSource(doc(pair().reverse())), 'source_base_column', 'layers');
});

t.check('cells hold a character, a ligature or nothing', () => {
	const layers = pair(
		{
			KeyQ: 'q',
			KeyW: { text: 'ab' },
			KeyE: { disabled: true, text: 'e' },
			KeyR: { output: 'other' }
		},
		{ KeyQ: 'Q' }
	);
	const { model, omitted } = fromSource(doc(layers));
	assert.deepEqual(
		model.keys.map((key) => [key.vk, key.attributes, key.cells]),
		[
			[C.VK.Q, 0, [char('q'), char('Q')]],
			[C.VK.W, 0, [{ ligature: [units('a'), units('b')] }, null]],
			[C.VK.E, 0, [null, null]],
			[C.VK.R, 0, [null, null]]
		]
	);
	assert.deepEqual(omitted, [{ path: 'layers.base.keys.KeyR', reason: 'not_a_character' }]);
});

t.check("Windows' own mappings replace the common ones key by key", () => {
	const base = layer('base', [], { KeyQ: 'q', KeyW: 'w' });
	base.platform_keys = { windows: { KeyW: { text: 'z' } }, macos: { KeyQ: { text: 'x' } } };
	const { model } = fromSource(doc([base]));
	assert.deepEqual(
		model.keys.map((key) => key.cells),
		[[char('q')], [char('z')]]
	);
});

t.check('a key Windows has no scan code for is said and left out', () => {
	const { model, omitted } = fromSource(doc(pair({ NumpadEqual: '=', KeyQ: 'q' })));
	assert.deepEqual(vksOf(model), [C.VK.Q]);
	assert.deepEqual(omitted, [{ path: 'keys.NumpadEqual', reason: 'no_windows_scan_code' }]);
});

t.check('keys follow the registry order with standard and keypad virtual keys', () => {
	const digits = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => `Numpad${n}`);
	const mapped = Object.fromEntries([...digits, 'NumpadDecimal'].map((code) => [code, '1']));
	const { model } = fromSource(doc(pair(mapped)));
	const expected = [7, 8, 9, 4, 5, 6, 1, 2, 3, 0].map((n) => C.VK[`NUMPAD${n}`]);
	assert.deepEqual(vksOf(model), [...expected, C.VK.DECIMAL]);
	assert.deepEqual(model.scancodes, []);
});

t.check('a named virtual key moves the scan code, a standard one does not', () => {
	const moved = doc(pair({ KeyQ: 'a', KeyW: 'w' }), {
		keys: { KeyQ: { virtual_key: C.VK.A }, KeyW: { virtual_key: C.VK.W } }
	});
	const { model } = fromSource(moved);
	assert.deepEqual(vksOf(model), [C.VK.A, C.VK.W]);
	assert.deepEqual(model.scancodes, [{ sc: 0x10, vk: C.VK.A }]);
});

t.check('a keypad key cannot take another virtual key', () => {
	const source = doc(pair({ Numpad1: '1' }), { keys: { Numpad1: { virtual_key: C.VK.A } } });
	refused(() => fromSource(source), 'source_keypad_virtual_key', 'keys.Numpad1');
});

t.check('an E0 key keeps its standard virtual key and shares its twin row', () => {
	const layers = pair({ Enter: '\r', NumpadEnter: '\r', NumpadDivide: '/' });
	const same = fromSource(doc(layers));
	assert.deepEqual(vksOf(same.model), [C.VK.RETURN, C.VK.DIVIDE]);
	assert.deepEqual(same.model.scancodes, []);
	assert.deepEqual(same.omitted, []);
	const other = fromSource(doc(pair({ Enter: '\r', NumpadEnter: '\n' })));
	assert.deepEqual(vksOf(other.model), [C.VK.RETURN]);
	assert.deepEqual(other.model.keys[0].cells, [char('\r'), null]);
	assert.deepEqual(other.omitted, [{ path: 'keys.NumpadEnter', reason: 'shares_a_virtual_key' }]);
});

t.check('an extended scan code takes no other virtual key', () => {
	const named = doc(pair({ NumpadDivide: '/' }), {
		keys: { NumpadDivide: { virtual_key: C.VK.A } }
	});
	refused(() => fromSource(named), 'source_extended_character_key', 'NumpadDivide');
	refused(
		() => fromSource(doc(pair({ NumLock: 'n' }))),
		'source_extended_character_key',
		'NumLock'
	);
	// The first extended scan code is one too.
	refused(
		() => fromSource(doc(pair({ Edge: 'e' })), registry({ Edge: 'SC100' })),
		'source_extended_character_key',
		'Edge'
	);
});

t.check('a scan code with no virtual key is refused unless the source names one', () => {
	const keys = registry({ Odd: 'SC055' });
	refused(() => fromSource(doc(pair({ Odd: 'o' })), keys), 'source_key_without_vk', 'Odd');
	const named = doc(pair({ Odd: 'o' }), { keys: { Odd: { virtual_key: C.VK.OEM_8 } } });
	assert.deepEqual(fromSource(named, keys).model.scancodes, [{ sc: 0x55, vk: C.VK.OEM_8 }]);
});

t.check('shortcut keys exchange virtual keys and say what was refused or moved', () => {
	const source = doc(pair({ KeyQ: 'a', KeyW: 'z', KeyA: 'q', KeyZ: 'w', KeyC: 'c' }), {
		keys: {
			KeyQ: { shortcut_key: 'KeyA' },
			KeyA: { shortcut_key: 'KeyQ' },
			KeyZ: { shortcut_key: 'KeyC' },
			KeyW: { shortcut_key: 'KeyB' }
		}
	});
	const { model, omitted } = fromSource(source);
	// Registry order: KeyQ, KeyW, KeyA, KeyZ, KeyC.
	assert.deepEqual(vksOf(model), [C.VK.A, C.VK.W, C.VK.Q, C.VK.C, C.VK.Z]);
	assert.deepEqual(omitted, [
		{ path: 'keys.KeyW.shortcut_key', reason: 'shortcut_key_not_a_character_key' },
		{ path: 'keys.KeyZ.shortcut_key', reason: 'shortcut_key_displaces_virtual_key' }
	]);
});

t.check('keypad and E0 keys take no part in the exchange', () => {
	const source = doc(pair({ KeyQ: 'q', Numpad1: '1', NumpadDivide: '/' }), {
		keys: {
			KeyQ: { shortcut_key: 'Numpad1' },
			NumpadDivide: { shortcut_key: 'KeyQ' }
		}
	});
	const { model, omitted } = fromSource(source);
	assert.deepEqual(vksOf(model), [C.VK.Q, C.VK.DIVIDE, C.VK.NUMPAD1]);
	assert.deepEqual(omitted, [
		{ path: 'keys.KeyQ.shortcut_key', reason: 'shortcut_key_not_a_character_key' },
		{ path: 'keys.NumpadDivide.shortcut_key', reason: 'shortcut_key_not_a_character_key' }
	]);
});

t.check('two plain keys of one virtual key share one row and one claim', () => {
	const source = doc(pair({ KeyQ: 'q', KeyW: 'q' }), {
		keys: { KeyW: { virtual_key: C.VK.Q } }
	});
	const { model, omitted } = fromSource(source);
	assert.deepEqual(vksOf(model), [C.VK.Q]);
	assert.deepEqual(model.scancodes, [{ sc: 0x11, vk: C.VK.Q }]);
	assert.deepEqual(omitted, []);
});

t.check('the first key of a shared virtual key is the one that claims', () => {
	const source = doc(pair({ KeyQ: 'q', KeyW: 'q', KeyA: 'q' }), {
		keys: { KeyQ: { shortcut_key: 'KeyA' }, KeyW: { virtual_key: C.VK.Q } }
	});
	const { model, omitted } = fromSource(source);
	assert.equal(model.keys[0].vk, C.VK.A);
	assert.deepEqual(omitted, [
		{ path: 'keys.KeyQ.shortcut_key', reason: 'shortcut_key_displaces_virtual_key' }
	]);
});

t.done();
