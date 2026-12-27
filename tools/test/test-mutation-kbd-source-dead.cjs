// tools/test/test-mutation-kbd-source-dead.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source -> kbd Model Dead Keys, Names and Modifiers Test
 * DESCRIPTION:
 * Pins what kbd-dll/source.cjs fromSource makes of dead keys (their characters,
 * rules and what Windows cannot hold), of key names, of the Kana key and of a
 * JIS keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { C, fromSource, doc, layer, pair, units, refused, registry } = H;
const t = H.suite('layout source dead keys, names and modifiers');

const dead = (id, terminator, rules, extra = {}) => ({ id, terminator, rules, ...extra });
const built = (deadKeys, keys = { KeyQ: { dead_key: deadKeys[0].id } }) =>
	fromSource(doc(pair(keys), { dead_keys: deadKeys }));
const onA = [{ input: 'a', text: 'b' }];
const PRIVATE = 'dead_key_private_character';
const privateOmission = (id) => ({ path: `dead_keys.${id}.terminator`, reason: PRIVATE });

t.check('a dead key is its terminator, with its name and rules', () => {
	const { model, omitted } = built([
		dead(
			'circumflex',
			'^',
			[
				{ input: 'a', text: 'â' },
				{ input: '¨', next: 'diaeresis' },
				{ input_dead_key: 'diaeresis', text: 'ŵ' }
			],
			{ name: 'CIRCUMFLEX' }
		),
		dead('diaeresis', '"', [{ input: 'e', text: 'ë' }])
	]);
	assert.deepEqual(omitted, []);
	assert.deepEqual(model.dead_keys, [
		{
			dead: units('^'),
			name: 'CIRCUMFLEX',
			rules: [
				{ base: units('a'), result: units('â') },
				{ base: units('¨'), result: units('"'), dead: true },
				{ base: units('"'), result: units('ŵ') }
			]
		},
		{ dead: units('"'), rules: [{ base: units('e'), result: units('ë') }] }
	]);
	assert.deepEqual(model.keys[0].cells, [{ dead: units('^') }, null]);
});

t.check('a terminator taken or longer than one unit gets a private character', () => {
	const { model, omitted } = built([
		dead('first', '^', onA),
		dead('second', '^', onA),
		dead('long', 'ab', onA),
		// A real terminator in the private range is skipped over.
		dead('real', '\ue000', onA),
		dead('empty', '', onA)
	]);
	assert.deepEqual(
		model.dead_keys.map((entry) => entry.dead),
		[units('^'), 0xe001, 0xe002, 0xe000, 0xe003]
	);
	assert.deepEqual(omitted, ['second', 'long', 'empty'].map(privateOmission));
});

/** `count` dead keys that all need a private character. */
const many = (count) => Array.from({ length: count }, (_, i) => dead(`d${i}`, '', onA));
// U+E000 to U+F8FF without the three table marks.
const PRIVATE_COUNT = 0xf8ff - 0xe000 + 1 - 3;

t.check('private characters run to U+F8FF, over the table marks', () => {
	const { model } = built(many(PRIVATE_COUNT));
	const given = model.dead_keys.map((entry) => entry.dead);
	assert.equal(given[0], 0xe000);
	assert.equal(given[0xfff], 0xefff);
	assert.equal(given[0x1000], 0xf003);
	assert.equal(given.at(-1), 0xf8ff);
});

t.check('one dead key more than the private range holds is refused', () => {
	refused(
		() => built(many(PRIVATE_COUNT + 1)),
		'source_dead_private_units',
		`dead_keys.d${PRIVATE_COUNT}`
	);
});

t.check('what a DEADKEY entry cannot hold is said, rule by rule', () => {
	const { model, omitted } = built([
		dead('main', '^', [
			{ input: 'ab', text: 'x' },
			{ input: 'a', text: 'xy' },
			{ input: 'b', text: '' },
			{ input: 'c', text: 'd' },
			{ input: 'c', text: 'd' },
			{ input: 'c', text: 'e' },
			{ input: 'd', next: 'other' },
			{ input: 'd', text: '"' },
			{ input_dead_key: 'other', text: 'zz' }
		]),
		dead('other', '"', onA)
	]);
	assert.deepEqual(model.dead_keys[0].rules, [
		{ base: units('c'), result: units('d') },
		{ base: units('d'), result: units('"'), dead: true }
	]);
	const at = (label, reason) => ({ path: `dead_keys.main.rules[${label}]`, reason });
	assert.deepEqual(omitted, [
		at('ab', 'dead_input_not_one_unit'),
		at('a', 'dead_result_not_one_unit'),
		at('b', 'dead_result_not_one_unit'),
		at('c', 'dead_input_conflict'),
		at('d', 'dead_input_conflict'),
		at('@other', 'dead_result_not_one_unit')
	]);
});

t.check('a dead key with no rule types its terminator on Space', () => {
	const { model, omitted } = built([dead('long', 'ab', []), dead('empty', '', [])]);
	assert.deepEqual(
		model.dead_keys.map((entry) => entry.rules),
		[[{ base: 0x20, result: units('a') }], [{ base: 0x20, result: 0xe001 }]]
	);
	const bare = (id) => ({ path: `dead_keys.${id}`, reason: 'dead_key_without_windows_rule' });
	assert.deepEqual(omitted, [
		privateOmission('long'),
		privateOmission('empty'),
		bare('long'),
		bare('empty')
	]);
});

t.check('key names come from the keys and the Windows section, sorted by scan code', () => {
	const source = doc(pair(), {
		keys: {
			KeyW: { name: 'W' },
			KeyQ: { name: 'Q' },
			KeyE: { virtual_key: C.VK.E },
			NumpadEnter: { name: 'Enter' }
		},
		windows: { key_names: { sc_54: 'Spare', sc_05: 'Five', e0_46: 'Break', e0_1b: 'Low' } }
	});
	const { model } = fromSource(source);
	assert.deepEqual(model.key_names, [
		{ sc: 0x05, name: 'Five' },
		{ sc: 0x10, name: 'Q' },
		{ sc: 0x11, name: 'W' },
		{ sc: 0x54, name: 'Spare' }
	]);
	assert.deepEqual(model.key_names_ext, [
		{ sc: 0x1b, name: 'Low' },
		{ sc: 0x1c, name: 'Enter' },
		{ sc: 0x46, name: 'Break' }
	]);
});

t.check('a name on a key with no scan code is refused', () => {
	const source = doc(pair(), { keys: { NumpadEqual: { name: 'Equal' } } });
	refused(() => fromSource(source), 'source_key_name_unplaced', 'keys.NumpadEqual');
});

t.check('a name on the first extended scan code is an extended name', () => {
	// Scan code 0x100 is E0 with nothing after it, which the model refuses.
	const source = doc(pair(), { keys: { Edge: { name: 'Edge' } } });
	assert.throws(
		() => fromSource(source, registry({ Edge: 'SC100' })),
		/^ModelError: kbd_scancode: key_names_ext\[0\]\.sc$/
	);
});

const kana = [layer('base', []), layer('kana', ['kana'], { KeyQ: 'k' })];
const OEM_8 = C.VK.OEM_8;

t.check('a Kana level puts VK_KANA on Right Alt', () => {
	const { model, omitted } = fromSource(doc(kana));
	assert.deepEqual(model.modifier_vks, { kana: OEM_8 });
	assert.deepEqual(model.scancodes_e0, [{ sc: 0x38, vk: OEM_8 }]);
	assert.deepEqual(model.scancodes, []);
	assert.deepEqual(omitted, []);
});

t.check('the source can put Kana on another key, said when that key types', () => {
	const onCaps = fromSource(doc(kana, { windows: { kana_key: 'CapsLock' } }));
	assert.deepEqual(onCaps.model.scancodes, [{ sc: 0x3a, vk: OEM_8 }]);
	assert.equal(onCaps.model.scancodes_e0, undefined);
	assert.deepEqual(onCaps.omitted, []);
	const typing = fromSource(doc(kana, { windows: { kana_key: 'KeyQ' } }));
	assert.deepEqual(typing.omitted, [{ path: 'keys.KeyQ', reason: 'key_holds_kana' }]);
	assert.deepEqual(typing.model.scancodes, [{ sc: 0x10, vk: OEM_8 }]);
	// A key the layout already moved is moved again, not listed twice.
	const moved = fromSource(
		doc(kana, { windows: { kana_key: 'KeyQ' }, keys: { KeyQ: { virtual_key: C.VK.A } } })
	);
	assert.deepEqual(moved.model.scancodes, [{ sc: 0x10, vk: OEM_8 }]);
});

t.check('a Kana key with no scan code is refused', () => {
	refused(
		() => fromSource(doc(kana, { windows: { kana_key: 'NumpadEqual' } })),
		'source_kana_key_unplaced',
		'windows.kana_key'
	);
});

t.check('a Kana key on the first extended scan code is an E0 move', () => {
	const keys = registry({ KeyQ: 'SC010', Edge: 'SC100' });
	assert.throws(
		() => fromSource(doc(kana, { windows: { kana_key: 'Edge' } }), keys),
		/^ModelError: kbd_scancode: scancodes_e0\[0\]\.sc$/
	);
});

t.check('a layout without Kana declares no modifier key', () => {
	const { model } = fromSource(doc(pair({ KeyQ: 'q' })));
	assert.equal(model.modifier_vks, undefined);
	assert.equal(model.scancodes_e0, undefined);
	assert.equal(model.keyboard_type, undefined);
});

t.check('a JIS keyboard sends its input-method keys, typed or not', () => {
	const jis = { physical: { base: 'iso', keyboard: 'jis' } };
	const bare = fromSource(doc(pair(), jis)).model;
	assert.equal(bare.keyboard_type, 'jis');
	assert.deepEqual(bare.scancodes, [
		{ sc: 0x70, vk: C.VK.OEM_COPY },
		{ sc: 0x79, vk: C.VK.CONVERT },
		{ sc: 0x7b, vk: C.VK.NONCONVERT }
	]);
	const typed = fromSource(doc(pair({ Convert: 'c', IntlYen: '¥' }), jis)).model;
	assert.deepEqual(typed.scancodes, [
		{ sc: 0x7d, vk: C.VK.OEM_AX },
		{ sc: 0x79, vk: C.VK.CONVERT },
		{ sc: 0x70, vk: C.VK.OEM_COPY },
		{ sc: 0x7b, vk: C.VK.NONCONVERT }
	]);
});

t.done();
