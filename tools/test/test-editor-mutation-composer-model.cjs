// tools/test/test-editor-mutation-composer-model.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Model Reading Tests
 * DESCRIPTION:
 * Holds composer_model.js to the .keylayout format (Apple TN2056): the default
 * layout, the modifier maps and their selection, the keyMaps and their bases,
 * the actions and the terminators.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written layouts, one rule each, so an expected value can be
 *    checked against the format by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	refuses,
	LAYOUT_TAG,
	SHIFT_MAP,
	keylayout,
	keysOf
} = require('./lib/editor-mutation-composer.cjs');

// ---- The default layout, the one that covers keyboard type 0 ----
{
	const model = Composer.parseModel(
		keylayout({
			layouts:
				'<layout first="18" last="20" mapSet="nowhere" modifiers="nowhere"/>' +
				LAYOUT_TAG +
				'<layout first="0" last="0" mapSet="nowhere" modifiers="nowhere"/>'
		})
	);
	assert.equal(model.mapSet, 's');
	assert.equal(model.layoutCount, 3);
	assert.deepEqual(
		model.layouts.map((layout) => layout.mapSet),
		['nowhere', 's', 'nowhere']
	);
}
refuses(
	() => Composer.parseModel(keylayout({ layouts: '<layout first="1" mapSet="s" modifiers="m"/>' })),
	'keylayout_no_layout',
	'keylayout_no_layout',
	'no layout for type 0'
);
refuses(
	() => Composer.parseModel(keylayout({ layouts: '<layout first="0" mapSet="t" modifiers="m"/>' })),
	'keylayout_no_map_set',
	'keylayout_no_map_set: t',
	'unknown map set'
);
refuses(
	() => Composer.parseModel(keylayout({ layouts: '<layout first="0" modifiers="m"/>' })),
	'keylayout_no_map_set',
	'keylayout_no_map_set: ',
	'no map set'
);
refuses(
	() => Composer.parseModel(keylayout({ layouts: '<layout first="0" mapSet="s" modifiers="n"/>' })),
	'keylayout_no_modifier_map',
	'keylayout_no_modifier_map: n',
	'unknown modifier map'
);
refuses(
	() => Composer.parseModel(keylayout({ layouts: '<layout first="0" mapSet="s"/>' })),
	'keylayout_no_modifier_map',
	'keylayout_no_modifier_map',
	'no modifier map'
);
// An absent reference reads as the empty id, as in the Lua and AHK readers.
assert.equal(
	Composer.parseModel(
		keylayout({
			layouts: '<layout first="0" mapSet="s"/>',
			modifiers: '<modifierMap id="" defaultIndex="12"></modifierMap>'
		})
	).defaultIndex,
	12
);

// ---- Modifier maps ----
{
	const model = Composer.parseModel(
		keylayout({
			// A select, or a modifier, outside its parent belongs to no map.
			modifiers:
				'<keyMapSelect mapIndex="8"><modifier keys="command"/></keyMapSelect>' +
				'<modifier keys="command"/>' +
				'<modifierMap id="m"><keyMapSelect mapIndex="10"><modifier keys="caps"/><modifier/></keyMapSelect><modifier keys="command"/></modifierMap>' +
				'<keyMapSelect mapIndex="9"><modifier keys="command"/></keyMapSelect>' +
				'<modifierMap id="z" defaultIndex="4"><keyMapSelect mapIndex="5"><modifier keys="control"/></keyMapSelect></modifierMap>'
		})
	);
	assert.equal(model.defaultIndex, 0, 'defaultIndex defaults to 0');
	assert.deepEqual(model.selects, [
		{
			index: 10,
			modifiers: [
				{ required: new Set(['caps']), optional: new Set() },
				{ required: new Set(), optional: new Set() }
			],
			keys: ['caps', '']
		}
	]);
}

// ---- Key map sets ----
{
	const text = keylayout({
		sets:
			'<keyMap index="0"><key code="9" output="stray"/></keyMap><key code="9" output="stray"/>' +
			'<keyMapSet id="s">' +
			'<key code="9" output="stray"/>' +
			'<keyMap index="0"><key code="0" output="a"/><key code="0" output="late"/>' +
			'<key code="1"/><key code="1" action="act"/><key code="2" output="o" action="act"/></keyMap>' +
			'<key code="9" output="stray"/>' +
			'<keyMap index="11"/><key code="9" output="stray"/>' +
			'<keyMap index="0"><key code="0" output="late"/><key code="12" output="d"/></keyMap>' +
			'</keyMapSet>' +
			'<keyMap index="0"><key code="9" output="stray"/></keyMap>' +
			'<keyMapSet id="s"><keyMap index="1"><key code="3" output="A"/></keyMap></keyMapSet>'
	});
	assert.deepEqual(keysOf(text), [
		[0, 'output', 'a'],
		[1, 'action', 'act'],
		[2, 'output', 'o'],
		[12, 'output', 'd']
	]);
	assert.deepEqual(keysOf(text, 11), []);
	assert.deepEqual(keysOf(text, 1), [[3, 'output', 'A']]);
	assert.deepEqual([...Composer.parseModel(text).keyMapSets.keys()], ['s']);
}
// A keyMap its set closes over ends with the set.
assert.deepEqual(
	keysOf(
		keylayout({
			sets: '<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMapSet><key code="1" output="b"/>'
		})
	),
	[[0, 'output', 'a']]
);

// ---- Actions and terminators ----
{
	const model = Composer.parseModel(
		keylayout({
			actions:
				'<when state="acute" output="stray"/>' +
				'<action id="a"><when output="a"></when><when state="acute" output="á"/><when state="acute" output="late"/><when state="acute2" next="grave"/></action>' +
				'<when state="acute" output="stray"/>' +
				// A repeated action id keeps the first one.
				'<action id="a"><when state="none" output="late"/><when state="acute" output="late"/></action>' +
				'<action id="empty"/><when state="acute" output="stray"/>',
			terminators:
				'<when state="acute" output="´"></when><when state="acute" output="late"/><when output="stateless"/><when state="grave"/>'
		}).replace('</terminators>', '</terminators><when state="late" output="stray"/>')
	);
	assert.deepEqual(
		model.actions,
		new Map([
			[
				'a',
				new Map([
					['none', { output: 'a', next: '' }],
					['acute', { output: 'á', next: '' }],
					['acute2', { output: '', next: 'grave' }]
				])
			],
			['empty', new Map()]
		])
	);
	assert.deepEqual(
		model.terminators,
		new Map([
			['acute', '´'],
			['grave', '']
		])
	);
}
// A stray <when> before any action or terminator list defines nothing.
assert.equal(
	Composer.parseModel(keylayout({ modifiers: '<when state="x" output="y"/>' + SHIFT_MAP }))
		.terminators.size,
	0
);

// ===============================
// ======= 1/ Modifier use =======
// ===============================

/** The keyMap index one selector gives to a set of modifiers; -1 is the default. */
function selected(keys, pressed) {
	const model = Composer.parseModel(
		keylayout({
			modifiers: `<modifierMap id="m" defaultIndex="-1"><keyMapSelect mapIndex="3"><modifier keys="${keys}"/></keyMapSelect></modifierMap>`
		})
	);
	return Composer.keyMapIndex(model, pressed);
}
// Left and right variants fold onto one modifier.
for (const [token, name] of [
	['shift', 'shift'],
	['rightShift', 'shift'],
	['anyShift', 'shift'],
	['option', 'option'],
	['rightOption', 'option'],
	['anyOption', 'option'],
	['control', 'control'],
	['rightControl', 'control'],
	['anyControl', 'control'],
	['command', 'command'],
	['caps', 'caps']
]) {
	assert.equal(selected(token, [name]), 3, token);
	assert.equal(selected(token, []), -1, `${token} is required`);
	assert.equal(selected(`${token}?`, [name]), 3, `${token}?`);
	assert.equal(selected(`${token}?`, []), 3, `${token}? is optional`);
}
assert.equal(selected('', []), 3);
assert.equal(selected('', ['shift']), -1, 'an undeclared modifier must be up');
assert.equal(selected(' anyShift \t anyOption  caps? ', ['shift', 'option']), 3);
assert.equal(selected(' anyShift \t anyOption  caps? ', ['shift', 'option', 'caps']), 3);
assert.equal(selected('anyShift anyOption', ['shift']), -1);
assert.equal(selected('anyShift anyOption', ['option']), -1);
assert.equal(selected('anyShift caps?', ['shift', 'command']), -1);
for (const [keys, token] of [
	['hyper', 'hyper'],
	['anyShift hyper?', 'hyper?'],
	['toString', 'toString'],
	['?', '?']
])
	refuses(
		() => selected(keys, []),
		'keylayout_modifier_token',
		`keylayout_modifier_token: ${token}`,
		keys
	);
// Required on one side and optional on the other is required.
assert.deepEqual(
	Composer.parseModel(
		keylayout({ modifiers: SHIFT_MAP.replace('"anyShift"', '"shift rightShift? caps?"') })
	).selects[0].modifiers,
	[{ required: new Set(['shift']), optional: new Set(['caps']) }]
);
{
	// The first matching selector wins, and any modifier line of it is enough.
	const model = Composer.parseModel(
		keylayout({
			modifiers:
				'<modifierMap id="m" defaultIndex="7">' +
				'<keyMapSelect mapIndex="1"><modifier keys="anyShift"/><modifier keys="caps"/></keyMapSelect>' +
				'<keyMapSelect mapIndex="2"><modifier keys="caps"/><modifier keys="anyOption"/></keyMapSelect>' +
				'</modifierMap>'
		})
	);
	assert.equal(Composer.keyMapIndex(model, ['shift']), 1);
	assert.equal(Composer.keyMapIndex(model, ['caps']), 1);
	assert.equal(Composer.keyMapIndex(model, ['option']), 2);
	assert.equal(Composer.keyMapIndex(model, []), 7);
}

// ============================
// ======= 2/ Base maps =======
// ============================

{
	const model = Composer.parseModel(
		keylayout({
			sets:
				'<keyMapSet id="s">' +
				'<keyMap index="0"><key code="0" output="a"/><key code="1" output="b"/></keyMap>' +
				'<keyMap index="1" baseIndex="0"><key code="0" output="A"/></keyMap>' +
				'<keyMap index="2" baseMapSet="t" baseIndex="10"/>' +
				'<keyMap index="3" baseMapSet="gone" baseIndex="0"/>' +
				'<keyMap index="4" baseIndex="40"/>' +
				'<keyMap index="5" baseMapSet="s"><key code="6" output="f"/></keyMap>' +
				'</keyMapSet>' +
				'<keyMapSet id="t"><keyMap index="10" baseMapSet="s" baseIndex="1"><key code="2" output="t"/></keyMap></keyMapSet>'
		})
	);
	const typed = (index, code) => {
		const entry = Composer.keyEntry(model, index, code);
		return entry && entry.value;
	};
	assert.deepEqual(Composer.keyEntry(model, 0, 0), { kind: 'output', value: 'a' });
	assert.equal(typed(0, 5), null, 'a key no map holds');
	assert.equal(typed(1, 0), 'A', 'the own key goes first');
	assert.equal(typed(1, 1), 'b', 'the base of the same set');
	assert.equal(typed(1, 5), null);
	assert.equal(typed(2, 2), 't', 'the base of another set');
	assert.equal(typed(2, 0), 'A', 'a base has its own base');
	assert.equal(typed(2, 1), 'b');
	assert.equal(typed(4, 0), null, 'a base map that does not exist holds nothing');
	assert.equal(typed(5, 0), null, 'baseMapSet needs its baseIndex');
	assert.equal(typed(99, 0), null, 'a map that does not exist');
	refuses(
		() => typed(3, 0),
		'keylayout_no_map_set',
		'keylayout_no_map_set: gone',
		'unknown base set'
	);
}
{
	// Eight maps may chain; a ninth, or a loop, is refused.
	const chain = Array.from(
		{ length: 9 },
		(_, index) =>
			`<keyMap index="${index}" baseIndex="${index + 1}"><key code="${index}" output="${index}"/></keyMap>`
	).join('');
	const model = Composer.parseModel(keylayout({ sets: `<keyMapSet id="s">${chain}</keyMapSet>` }));
	assert.equal(Composer.keyEntry(model, 0, 7).value, '7');
	refuses(
		() => Composer.keyEntry(model, 0, 8),
		'keylayout_base_chain',
		'keylayout_base_chain',
		'nine maps'
	);
	assert.equal(Composer.keyEntry(model, 1, 8).value, '8');
}

console.log('test-editor-mutation-composer-model: OK');
