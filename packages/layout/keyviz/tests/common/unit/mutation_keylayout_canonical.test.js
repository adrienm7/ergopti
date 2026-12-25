// packages/layout/keyviz/tests/common/unit/mutation_keylayout_canonical.test.js

/**
 * The canonical reader against the rules the format and the shared contract
 * state: which XML spellings read as the same tag, what a comment hides, what a
 * stray element is worth, which of two repeated declarations wins, and the
 * exact refusal (code and detail) of each file the reader must not accept.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readKeylayout } from '../../../src/common/index.js';
import {
	LAYOUTS,
	MODIFIERS,
	KEYS,
	file,
	withKeys,
	firstKeys,
	decoded,
	modifierOf,
	refuses
} from './mutation_keylayout_canonical_helpers.js';

// =================================
// ======= 1/ The whole form =======
// =================================

test('a minimal file gives exactly the documented fields', () => {
	assert.deepEqual(readKeylayout(file()), {
		schema: 1,
		name: 'K',
		map_set: 's',
		default_index: 0,
		selects: [{ index: 0, modifiers: [{ required: [], optional: [] }] }],
		key_map_sets: [{ id: 's', key_maps: [{ index: 0, keys: [{ code: 0, output: 'a' }] }] }],
		actions: [],
		terminators: []
	});
});

test('a keyboard without a name, or no keyboard element, has an empty name', () => {
	assert.equal(readKeylayout(file().replace(' name="K"', '')).name, '');
	assert.equal(readKeylayout(LAYOUTS + MODIFIERS + KEYS).name, '');
});

test('only a text can be read', () => {
	refuses(undefined, 'keylayout_text');
	refuses(42, 'keylayout_text');
});

// ===================================
// ======= 2/ Text of the file =======
// ===================================

test('numeric references decode over the whole Unicode range', () => {
	assert.equal(decoded('&#x41;'), 'A');
	assert.equal(decoded('&#x20aC;'), '€');
	assert.equal(decoded('&#8364;'), '€');
	assert.equal(decoded('&#9;'), '\t');
	assert.equal(decoded('&#x1F600;'), '\u{1F600}');
	assert.equal(decoded('&#x10FFFF;'), '\u{10FFFF}');
	assert.equal(decoded('&#xD7FF;&#xE000;'), '\uD7FF\uE000', 'the neighbours of the surrogates');
});

test('the five XML entities decode, any other name stays as written', () => {
	assert.equal(decoded('&lt;&gt;&amp;&quot;&apos;'), '<>&"\'');
	assert.equal(decoded('&eacute;'), '&eacute;');
	assert.equal(decoded('&toString;'), '&toString;', 'an inherited property is no entity');
	assert.equal(decoded('&amp;lt;'), '&lt;', 'a decoded text is not decoded again');
	assert.equal(decoded('&'), '&');
});

test('a reference to no Unicode scalar is refused', () => {
	for (const reference of ['&#x110000;', '&#1114112;', '&#xD800;', '&#xDFFF;', '&#57343;'])
		refuses(withKeys(`<key code="0" output="${reference}"/>`), 'keylayout_entity', reference);
});

test('a comment hides its elements, and only them', () => {
	const key = (code) => `<key code="${code}" output="x"/>`;
	const codes = (elements) => firstKeys(withKeys(elements)).map((entry) => entry.code);
	assert.deepEqual(
		codes(`${key(1)}<!--${key(2)}-->${key(3)}<!-- ${key(4)} -->${key(5)}`),
		[1, 3, 5]
	);
	assert.deepEqual(codes(`<!-->${key(2)}-->${key(3)}`), [3], '"<!-->" opens a comment only');
	assert.deepEqual(codes(`<key <!-- why -->code="6" output="x"/>`), [6], 'inside a tag too');
	assert.deepEqual(codes(`${key(1)}<!-- ${key(2)}`), [1, 2], 'an unterminated comment stays text');
});

// ==============================
// ======= 3/ Tag reading =======
// ==============================

test('every XML spelling of a tag reads the same', () => {
	const expected = [{ code: 7, output: 'x' }];
	for (const spelling of [
		'<key code="7" output="x"/>',
		"<key code='7' output='x'/>",
		'<key  code  =  "7"\n\t\toutput="x"  />',
		'<key code="7" output="x"></key>',
		'<key code="7" output="x"  ></key  >',
		'<key code=" 7 " output="x"/>',
		'<key code="  7  " output="x"/>',
		'<key code="07" output="x"/>',
		'<key code="7" output="x" xml:lang="fr" _a="1" a-b.c_2="1"/>'
	])
		assert.deepEqual(firstKeys(withKeys(spelling)), expected, spelling);
});

test('a value holds the other quote, angle brackets and slashes', () => {
	assert.equal(firstKeys(withKeys(`<key code="0" output="'"/>`))[0].output, "'");
	assert.equal(firstKeys(withKeys(`<key code="0" output='"'/>`))[0].output, '"');
	assert.equal(firstKeys(withKeys('<key code="0" output="/>"/>'))[0].output, '/>');
	assert.deepEqual(firstKeys(withKeys('<key code="0" output="<"/><key code="1" output=">"/>')), [
		{ code: 0, output: '<' },
		{ code: 1, output: '>' }
	]);
});

test('text and elements the reader does not walk are skipped', () => {
	const key = '<key code="1" output="x"/>';
	for (const noise of [
		'a < b ',
		'<',
		'<>',
		'<?xml version="1.1"?>',
		'<!DOCTYPE keyboard SYSTEM "x">',
		'<unknown a=1>',
		'<unknown a=1',
		'<keys a=1>',
		'<key2 code="9" output="y"/>',
		'<unknown code="9" output="y"/>',
		'<key-x a="1">',
		'<1key a=1>',
		'</ key a=1>'
	])
		assert.deepEqual(firstKeys(withKeys(noise + key)), [{ code: 1, output: 'x' }], noise);
});

test('a malformed tag of any walked element is refused', () => {
	for (const name of [
		'keyboard',
		'layouts',
		'layout',
		'modifierMap',
		'keyMapSelect',
		'modifier',
		'keyMapSet',
		'keyMap',
		'key',
		'actions',
		'action',
		'when',
		'terminators'
	])
		for (const tag of [`<${name} a=1>`, `</${name} a=1>`, `<${name}/ >`])
			refuses(file({ extra: tag }), 'keylayout_malformed_tag', 'line 1');
});

test('each way a tag can be malformed is refused as such', () => {
	for (const tag of [
		'<key code>',
		'<key code="1"output="x"/>',
		'<key code="1" "x"/>',
		'<key code=x>',
		'<key code="1" output="x"/ ',
		'<key code="1',
		// The missing quote is the fault, not the reference the open value holds.
		'<key code="&#xD800; '
	])
		refuses(LAYOUTS + MODIFIERS + KEYS + tag, 'keylayout_malformed_tag', 'line 1');
});

test('the refusal names the line of the malformed tag itself', () => {
	refuses(`${LAYOUTS}\n${MODIFIERS}\n${KEYS}\n<key a=1>\n\n`, 'keylayout_malformed_tag', 'line 4');
	refuses(`<unknown\n<key a=1>`, 'keylayout_malformed_tag', 'line 2');
});

// ============================
// ======= 4/ Modifiers =======
// ============================

test('every modifier token folds onto the modifier it names', () => {
	const folds = {
		shift: ['shift', 'rightShift', 'anyShift'],
		option: ['option', 'rightOption', 'anyOption'],
		control: ['control', 'rightControl', 'anyControl'],
		command: ['command'],
		caps: ['caps']
	};
	for (const [modifier, tokens] of Object.entries(folds))
		for (const token of tokens) {
			assert.deepEqual(modifierOf(token), { required: [modifier], optional: [] }, token);
			assert.deepEqual(modifierOf(`${token}?`), { required: [], optional: [modifier] }, token);
		}
});

test('tokens are deduplicated and sorted, and a required one is not optional too', () => {
	assert.deepEqual(modifierOf('  shift \n command  anyOption rightShift '), {
		required: ['command', 'option', 'shift'],
		optional: []
	});
	assert.deepEqual(modifierOf('shift? rightShift? caps? command? option caps'), {
		required: ['caps', 'option'],
		optional: ['command', 'shift']
	});
});

test('a modifier without keys asks for nothing', () => {
	const modifiers =
		'<modifierMap id="m"><keyMapSelect mapIndex="0"><modifier/></keyMapSelect></modifierMap>';
	assert.deepEqual(readKeylayout(file({ modifiers })).selects[0].modifiers, [
		{ required: [], optional: [] }
	]);
});

test('an unknown modifier token is refused and named', () => {
	for (const token of ['hyper', 'Shift', 'hyper?', 'toString', 'shift??'])
		assert.throws(
			() => modifierOf(`shift ${token}`),
			(error) => error.message === `keylayout_modifier_token: ${token}`,
			token
		);
});

// =================================
// ======= 5/ Stray elements =======
// =================================

test('a selection counts only inside its open modifierMap', () => {
	const stray = '<keyMapSelect mapIndex="9"><modifier keys="shift"/></keyMapSelect>';
	const own = '<keyMapSelect mapIndex="1"><modifier keys="caps"/></keyMapSelect>';
	const expected = [{ index: 1, modifiers: [{ required: ['caps'], optional: [] }] }];
	const selects = (modifiers) => readKeylayout(file({ modifiers })).selects;
	assert.deepEqual(selects(`${stray}<modifierMap id="m">${own}</modifierMap>${stray}`), expected);
	assert.deepEqual(selects(`<modifierMap id="m"/>${stray}`), []);
});

test('a modifier counts only inside its open keyMapSelect', () => {
	const stray = '<modifier keys="shift"/>';
	const select = '<keyMapSelect mapIndex="1"><modifier keys="caps"/></keyMapSelect>';
	const modifiers = `<modifierMap id="m">${stray}${select}${stray}<keyMapSelect mapIndex="2"/>${stray}</modifierMap>`;
	assert.deepEqual(readKeylayout(file({ modifiers })).selects, [
		{ index: 1, modifiers: [{ required: ['caps'], optional: [] }] },
		{ index: 2, modifiers: [] }
	]);
});

test('a keyMap counts only inside its open keyMapSet, a key inside both', () => {
	const strayKey = '<key code="9" output="x"/>';
	const strayMap = `<keyMap index="9">${strayKey}</keyMap>`;
	const own = '<keyMap index="0"><key code="1" output="a"/></keyMap>';
	const maps = (keys) => readKeylayout(file({ keys })).key_map_sets;
	const expected = [{ id: 's', key_maps: [{ index: 0, keys: [{ code: 1, output: 'a' }] }] }];
	assert.deepEqual(
		maps(`${strayMap}<keyMapSet id="s">${strayKey}${own}${strayKey}</keyMapSet>${strayMap}`),
		expected
	);
	assert.deepEqual(maps(`<keyMapSet id="s"/>${strayMap}`), [{ id: 's', key_maps: [] }]);
	assert.deepEqual(maps(`<keyMapSet id="s"><keyMap index="0"/>${strayKey}</keyMapSet>`), [
		{ id: 's', key_maps: [{ index: 0, keys: [] }] }
	]);
	assert.deepEqual(
		maps(`<keyMapSet id="s">${own.replace('</keyMap>', '')}</keyMapSet>${strayKey}`),
		expected,
		'the end of the set ends a keyMap left open'
	);
});

test('a when counts only inside an open action or terminators', () => {
	const stray = '<when state="stray" output="x"/>';
	const extra = [
		stray,
		`<actions>${stray}<action id="a"><when state="none" output="a"/></action>${stray}`,
		`<action id="b"/>${stray}</actions>`,
		`<terminators/>${stray}`,
		`<terminators><when state="t" output="^"/></terminators>${stray}`
	].join('');
	const canonical = readKeylayout(file({ extra }));
	assert.deepEqual(canonical.actions, [
		{ id: 'a', whens: [{ state: 'none', output: 'a' }] },
		{ id: 'b', whens: [] }
	]);
	assert.deepEqual(canonical.terminators, [{ state: 't', output: '^' }]);
});

test('an empty element written as a pair of tags closes itself only', () => {
	const pairs = [
		'<action id="a"><when state="none" output="a"></when><when state="t" output="b"></when></action>',
		'<terminators><when state="t" output="^"></when><when state="u" output="~"></when></terminators>'
	].join('');
	const canonical = readKeylayout(file({ extra: pairs }));
	assert.deepEqual(canonical.actions, [
		{
			id: 'a',
			whens: [
				{ state: 'none', output: 'a' },
				{ state: 't', output: 'b' }
			]
		}
	]);
	assert.deepEqual(canonical.terminators, [
		{ state: 't', output: '^' },
		{ state: 'u', output: '~' }
	]);
});

// ========================================
// ======= 6/ Repeated declarations =======
// ========================================

test('the first key of a code wins, even across the parts of a repeated keyMap', () => {
	const keys = [
		'<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/><key code="0" output="b"/></keyMap>',
		'<keyMap index="1"/></keyMapSet>',
		'<keyMapSet id="s"><keyMap index="0"><key code="0" action="c"/><key code="1" output="d"/></keyMap></keyMapSet>'
	].join('');
	assert.deepEqual(readKeylayout(file({ keys })).key_map_sets, [
		{
			id: 's',
			key_maps: [
				{
					index: 0,
					keys: [
						{ code: 0, output: 'a' },
						{ code: 1, output: 'd' }
					]
				},
				{ index: 1, keys: [] }
			]
		}
	]);
});

test('a key is its output, else its action, else nothing at all', () => {
	const elements = [
		'<key code="1" output="x" action="a"/>',
		'<key code="2" action="a"/>',
		'<key code="3" output=""/>',
		'<key code="4"/><key code="4" output="late"/>',
		'<key code="5"/>'
	].join('');
	assert.deepEqual(firstKeys(withKeys(elements)), [
		{ code: 1, output: 'x' },
		{ code: 2, action: 'a' },
		{ code: 3, output: '' },
		{ code: 4, output: 'late' }
	]);
});

test('a base names its set or stays in its own, and a repeated one replaces it', () => {
	const maps = [
		'<keyMap index="0"/>',
		'<keyMap index="1" baseIndex="0"/>',
		'<keyMap index="2" baseMapSet="other" baseIndex="3"/>',
		'<keyMap index="2" baseMapSet="last" baseIndex="4"/>',
		'<keyMap index="1"/>'
	].join('');
	const set = readKeylayout(file({ keys: `<keyMapSet id="s">${maps}</keyMapSet>` }))
		.key_map_sets[0];
	assert.deepEqual(set.key_maps, [
		{ index: 0, keys: [] },
		{ index: 1, base: { set: 's', index: 0 }, keys: [] },
		{ index: 2, base: { set: 'last', index: 4 }, keys: [] }
	]);
});

test('the first action of an id, when of a state and terminator win', () => {
	const extra = [
		'<action id="a"><when state="none" output="1"/><when state="none" output="2"/></action>',
		'<action id="a"><when state="none" output="3"/><when state="late" output="4"/></action>',
		'<terminators><when state="t" output="5"/><when state="t" output="6"/><when output="7"/><when state="u"/></terminators>'
	].join('');
	const canonical = readKeylayout(file({ extra }));
	assert.deepEqual(canonical.actions, [{ id: 'a', whens: [{ state: 'none', output: '1' }] }]);
	assert.deepEqual(canonical.terminators, [
		{ state: 't', output: '5' },
		{ state: 'u', output: '' }
	]);
});

test('a when keeps only what it states; without a state it is the neutral one', () => {
	const extra =
		'<action id="a"><when output="x"/><when state="s" output="" next="t"/><when state="u"/><when state="v" output="y" next="w"/></action>';
	assert.deepEqual(readKeylayout(file({ extra })).actions[0].whens, [
		{ state: 'none', output: 'x' },
		{ state: 's', next: 't' },
		{ state: 'u' },
		{ state: 'v', output: 'y', next: 'w' }
	]);
});

test('the default layout is the one that covers keyboard type 0', () => {
	const layouts =
		'<layout first="18" mapSet="other" modifiers="other"/><layout first="0" mapSet="s" modifiers="m"/><layout first="0" mapSet="late" modifiers="late"/>';
	const other =
		'<modifierMap id="other" defaultIndex="5"/><modifierMap id="late" defaultIndex="6"/>';
	const canonical = readKeylayout(
		file({ layouts, extra: `${other}<keyMapSet id="other"/><keyMapSet id="late"/>` })
	);
	assert.equal(canonical.map_set, 's');
	assert.equal(canonical.default_index, 0);
});

test('the default index is the one the modifierMap states, 0 when it states none', () => {
	const index = (attribute) =>
		readKeylayout(file({ modifiers: `<modifierMap id="m"${attribute}/>` })).default_index;
	assert.equal(index(' defaultIndex="12"'), 12);
	assert.equal(index(''), 0);
});

// ===========================
// ======= 7/ Refusals =======
// ===========================

test('a missing identifier is refused, an empty one is not', () => {
	refuses(file({ extra: '<modifierMap/>' }), 'keylayout_modifier_map_id');
	refuses(file({ extra: '<keyMapSet/>' }), 'keylayout_key_map_set_id');
	refuses(file({ extra: '<action/>' }), 'keylayout_action_id');
	const empty = (text) =>
		text.replace(/ (?:id|mapSet|modifiers)="[sm]"/g, (all) => all.replace(/"[sm]"/, '""'));
	assert.equal(readKeylayout(empty(file())).map_set, '');
});

test('each index must be a plain non-negative integer', () => {
	const cases = [
		[
			(value) => file({ extra: `<modifierMap id="x" defaultIndex${value}/>` }),
			'keylayout_default_index'
		],
		[
			(value) =>
				file({ extra: `<modifierMap id="x"><keyMapSelect mapIndex${value}/></modifierMap>` }),
			'keylayout_map_index'
		],
		[
			(value) => file({ extra: `<keyMapSet id="x"><keyMap index${value}/></keyMapSet>` }),
			'keylayout_key_map_index'
		],
		[
			(value) =>
				file({ extra: `<keyMapSet id="x"><keyMap index="0" baseIndex${value}/></keyMapSet>` }),
			'keylayout_base_index'
		],
		[(value) => withKeys(`<key code${value} output="x"/>`), 'keylayout_key_code']
	];
	for (const [build, code] of cases)
		for (const value of ['-1', '1.5', '1x', 'x1', '', '0x10'])
			refuses(build(`="${value}"`), code, value);
	refuses(
		file({ extra: '<modifierMap id="x"><keyMapSelect/></modifierMap>' }),
		'keylayout_map_index'
	);
	refuses(withKeys('<key output="x"/>'), 'keylayout_key_code');
});
