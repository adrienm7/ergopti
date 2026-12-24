// tools/test/test-editor-mutation-composer.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Reader Behaviour Tests
 * DESCRIPTION:
 * Holds the reading half of composer_model.js to the .keylayout format (Apple
 * TN2056) and to packages/layout/editor/docs/layout-composer.md: the tags, the
 * modifier selection, the base keyMaps, the dead-key state machine and the
 * sources the composer builds from a registry or a reference layout.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written layouts, one rule each, so an expected value can be
 *    checked against the format by eye.
 * 2. The package source runs, never the app mount: a mutation run changes the
 *    package file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScript, scriptPath } = require('./lib/layout-editor-package.cjs');

runScript(scriptPath('src/common/layout_composer/composer_model.js'));
const Composer = globalThis.LayoutComposer;

/** Asserts that a call is refused with one stable code and message. */
function refuses(call, code, message, label) {
	assert.throws(
		call,
		(error) => {
			assert.ok(error instanceof Composer.ComposerError, `${label}: ${error}`);
			assert.ok(error instanceof Error, label);
			assert.equal(error.name, 'ComposerError', label);
			assert.equal(error.code, code, label);
			assert.equal(error.message, message, label);
			return true;
		},
		label
	);
}

const LAYOUT_TAG = '<layout first="0" last="0" mapSet="s" modifiers="m"/>';
const SHIFT_MAP =
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect></modifierMap>';

/** A .keylayout from its parts; every part has a plain default. */
function keylayout({
	open = '<keyboard id="-7" name="Mini">',
	layouts = LAYOUT_TAG,
	modifiers = SHIFT_MAP,
	sets = '<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	actions = '',
	terminators = ''
} = {}) {
	return (
		`${open}<layouts>${layouts}</layouts>${modifiers}${sets}` +
		`<actions>${actions}</actions><terminators>${terminators}</terminators></keyboard>`
	);
}

/** One keyMapSet "s" whose keyMap 0 holds these keys. */
const oneMap = (keys) => `<keyMapSet id="s"><keyMap index="0">${keys}</keyMap></keyMapSet>`;
/** What the keys of keyMap 0 of a text hold, as [code, kind, value]. */
const keysOf = (text, index = 0) =>
	[...Composer.parseModel(text).keyMapSets.get('s').get(index)].map(([code, entry]) => [
		code,
		entry.kind,
		entry.value
	]);

// =================================
// ======= 1/ Character text =======
// =================================

for (const [written, read] of [
	['&#x41;', 'A'],
	['&#x1F600;', '\u{1F600}'],
	['&#xe9;', 'é'],
	['&#65;', 'A'],
	['&#233;', 'é'],
	['&#9;', '\t'],
	['&lt;&gt;&amp;&quot;&apos;', '<>&"\''],
	['&amp;lt;', '&lt;'],
	['&#xZZ;', '&#xZZ;'],
	['&copy;', '&copy;'],
	['', '']
])
	assert.deepEqual(
		keysOf(keylayout({ sets: oneMap(`<key code="0" output="${written}"/>`) })),
		[[0, 'output', read]],
		`reference ${written}`
	);

for (const text of [' ', '~', '\u00a0', 'é', 'ab', '\u{1F600}'])
	assert.equal(Composer.isPrintable(text), true, JSON.stringify(text));
for (const text of ['', '\u0000', '\u0010', '\u001f', '\u007f', '\u0080', '\u009f', 'a\u0008'])
	assert.equal(Composer.isPrintable(text), false, JSON.stringify(text));
for (const value of [undefined, null, 5, ['a']]) assert.equal(Composer.isPrintable(value), false);

// ===========================
// ======= 2/ Comments =======
// ===========================

const withComment = (comment) =>
	keylayout({ sets: oneMap(`<key code="0" output="x${comment}y"/>`) });
assert.deepEqual(keysOf(withComment('<!-- one -->')), [[0, 'output', 'xy']]);
assert.deepEqual(keysOf(withComment('<!-- one --><!-- two -->z<!---->')), [[0, 'output', 'xzy']]);
// "<!-->" does not close itself: the comment runs to the next "-->".
assert.deepEqual(keysOf(withComment('<!--> hidden -->')), [[0, 'output', 'xy']]);
// Two fragments around a comment do not become a new comment.
assert.deepEqual(
	keysOf(keylayout({ sets: oneMap('<!<!-- x -->-- <key code="0" output="a"/> <!-- y -->') })),
	[[0, 'output', 'a']]
);
assert.deepEqual(
	keysOf(
		keylayout({ sets: oneMap('<!-- <key code="0" output="no"/> --><key code="1" output="b"/>') })
	),
	[[1, 'output', 'b']]
);
refuses(
	() => Composer.parseModel('<keyboard name="a">\n\n<!-- never\nclosed'),
	'keylayout_malformed_tag',
	'keylayout_malformed_tag: line 3',
	'unclosed comment'
);

// =======================
// ======= 3/ Tags =======
// =======================

// XML allows any white space around names, "=" and the tag end, in either quote.
assert.deepEqual(
	Composer.parseModel(
		keylayout({
			layouts:
				'<layout  first = "0"\n\tlast  =  \'17\'   mapSet="s"  modifiers="m" xml:lang="fr" _a.b-c9:Z="\'" B="" e=\'"\'  />' +
				'<layout first="18" last="20" mapSet="other" modifiers="m"  ></layout  >'
		})
	).layouts,
	[
		{
			first: '0',
			last: '17',
			mapSet: 's',
			modifiers: 'm',
			'xml:lang': 'fr',
			'_a.b-c9:Z': "'",
			B: '',
			e: '"'
		},
		{ first: '18', last: '20', mapSet: 'other', modifiers: 'm' }
	]
);

// A tag of a known element the grammar cannot read is refused, with its line.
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
	for (const bad of [`<${name} a=1>`, `<${name}\ta>`, `</${name} a>`, `<${name}/a>`, `<${name} <>`])
		refuses(
			() => Composer.parseModel(`${keylayout()}\n\n${bad}`),
			'keylayout_malformed_tag',
			'keylayout_malformed_tag: line 3',
			bad
		);
refuses(
	() => Composer.parseModel(`\n<key a>\n\n${keylayout()}\n`),
	'keylayout_malformed_tag',
	'keylayout_malformed_tag: line 2',
	'the lines after a malformed tag do not count'
);
// Anything else the readers do not walk is skipped, readable or not.
for (const other of [
	'<keyboards a=1>',
	'<foo a=1>',
	'<keyx=>',
	'<when',
	'<!DOCTYPE keyboard "x">',
	'<?xml a?>',
	'< key a>'
])
	assert.equal(Composer.parseModel(keylayout() + other).name, 'Mini', other);

{
	const model = Composer.parseModel(keylayout());
	assert.equal(model.name, 'Mini');
	assert.equal(model.keyboardId, '-7');
	assert.equal(model.mapSet, 's');
	assert.equal(model.defaultIndex, 0);
	assert.equal(model.layoutCount, 1);
	assert.deepEqual(model.selects, [
		{
			index: 1,
			modifiers: [{ required: new Set(['shift']), optional: new Set() }],
			keys: ['anyShift']
		}
	]);
	assert.equal(model.bases.size, 0);
	assert.equal(model.actions.size, 0);
	assert.equal(model.terminators.size, 0);
}
for (const open of ['<keyboard>', '']) {
	const model = Composer.parseModel(keylayout({ open }));
	assert.equal(model.name, '');
	assert.equal(model.keyboardId, '');
}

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
// ======= 4/ Modifier use =======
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
// ======= 5/ Base maps =======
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

// ============================
// ======= 6/ Dead keys =======
// ============================

const ACUTE = keylayout({
	sets: oneMap(
		'<key code="0" action="a"/><key code="1" output="b"/><key code="2" action="dead"/>' +
			'<key code="3" action="mute"/><key code="4" output="&#x10;"/><key code="5" action="gone"/>' +
			'<key code="6" action="bare"/><key code="7" output="a"/><key code="8" action="stateful"/>' +
			'<key code="9" action="control"/>'
	),
	actions:
		'<action id="a"><when state="none" output="a"/><when state="acute" output="á"/><when state="ring" output="&#x10;" next="acute"/></action>' +
		'<action id="dead"><when state="none" next="acute"/><when state="acute" output="´" next="ring"/></action>' +
		'<action id="mute"><when state="none" next="silent"/></action>' +
		'<action id="bare"><when state="none" next="control"/></action>' +
		'<action id="stateful"><when state="acute" output="é"/></action>' +
		'<action id="control"><when state="none" output="&#x8;"/></action>',
	// The neutral state is no dead key: a terminator for it types nothing.
	terminators:
		'<when state="acute" output="´"/><when state="control" output="&#x10;"/><when state="silent" output=""/><when state="none" output="!"/>'
});
const acute = Composer.parseModel(ACUTE);
const resolved = (code) => Composer.resolve(acute, 0, code);
assert.deepEqual(resolved(0), { kind: 'text', text: 'a', state: '', action: 'a' });
assert.deepEqual(resolved(1), { kind: 'text', text: 'b', state: '', action: '' });
assert.deepEqual(resolved(2), { kind: 'dead', text: '´', state: 'acute', action: 'dead' });
assert.deepEqual(
	resolved(3),
	{ kind: 'dead', text: 'mute', state: 'silent', action: 'mute' },
	'a dead key that types nothing alone is named by its action'
);
assert.deepEqual(resolved(4), { kind: 'none', text: '', state: '', action: '' });
assert.deepEqual(resolved(8), { kind: 'none', text: '', state: '', action: 'stateful' });
assert.deepEqual(resolved(9), { kind: 'none', text: '', state: '', action: 'control' });
assert.deepEqual(resolved(40), { kind: 'none', text: '', state: '', action: '' });
refuses(
	() => resolved(5),
	'keylayout_undefined_action',
	'keylayout_undefined_action: gone',
	'undefined action'
);
{
	const model = Composer.parseModel(
		keylayout({
			sets: oneMap('<key code="0" action="dead"/>'),
			actions: '<action id="dead"><when state="none" next="x"/></action>'
		})
	);
	assert.equal(Composer.resolve(model, 0, 0).text, 'dead', 'a state without a terminator');
	assert.deepEqual(Composer.step(model, 'x', 0, 9), { output: '', next: 'none' });
}

for (const [state, code, output, next, label] of [
	['none', 0, 'a', 'none', 'a letter'],
	['none', 1, 'b', 'none', 'a plain key ignores a neutral terminator'],
	['none', 2, '', 'acute', 'a dead key waits'],
	['none', 4, '', 'none', 'a control key'],
	['none', 40, '', 'none', 'no key'],
	['acute', 0, 'á', 'none', 'a composition'],
	['acute', 1, '´b', 'none', 'no composition types the accent, then the key'],
	['acute', 7, '´a', 'none', 'an output that spells an action id is no action'],
	['acute', 2, '´', 'ring', 'a composition can enter another state'],
	['acute', 3, '´', 'silent', 'another dead key types the first accent'],
	['acute', 40, '´', 'none', 'no key types the accent'],
	['ring', 0, '', 'acute', 'a control output of a composition is not typed'],
	['ring', 1, 'b', 'none', 'a state without a terminator'],
	['control', 1, 'b', 'none', 'a control terminator is not typed'],
	['silent', 1, 'b', 'none', 'an empty terminator']
])
	assert.deepEqual(Composer.step(acute, state, 0, code), { output, next }, label);
refuses(
	() => Composer.step(acute, 'acute', 0, 5),
	'keylayout_undefined_action',
	'keylayout_undefined_action: gone',
	'undefined action after a dead key'
);

// ==========================
// ======= 7/ Sources =======
// ==========================

const TABLE = {
	keys: [
		{ code: 'KeyA', mac: 0 },
		{ code: 'Backquote', mac: { iso: 10, ansi: 50 } }
	]
};
const FIVE_LEVELS = keylayout({
	// The default map is not the base one, so every level needs its own selector.
	modifiers:
		'<modifierMap id="m" defaultIndex="9">' +
		'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>' +
		'<keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect>' +
		'<keyMapSelect mapIndex="2"><modifier keys="anyOption"/></keyMapSelect>' +
		'<keyMapSelect mapIndex="3"><modifier keys="anyShift anyOption"/></keyMapSelect>' +
		'<keyMapSelect mapIndex="4"><modifier keys="command"/></keyMapSelect>' +
		'</modifierMap>',
	sets:
		'<keyMapSet id="s">' +
		'<keyMap index="0"><key code="0" action="a"/><key code="10" action="dead"/><key code="50" output="@"/></keyMap>' +
		'<keyMap index="1"><key code="0" output="A"/></keyMap>' +
		'<keyMap index="2"><key code="0" output="æ"/></keyMap>' +
		'<keyMap index="3"><key code="0" output="Æ"/></keyMap>' +
		'<keyMap index="4"><key code="0" output="q"/></keyMap>' +
		'</keyMapSet>',
	actions:
		'<action id="a"><when state="none" output="a"/><when state="acute" output="á"/><when state="twice" output="1"/><when state="moved" next="acute"/><when state="same" output="s"/></action>' +
		// The same character with another result, another next state, and the same result.
		'<action id="a2"><when state="none" output="a"/><when state="twice" output="2"/><when state="moved" next="twice"/><when state="same" output="s"/><when state="extra" output="x"/></action>' +
		'<action id="dead"><when state="none" next="acute"/><when state="acute" output="´"/></action>' +
		'<action id="shown"><when state="none" output="^" next="acute"/><when state="acute" output="?"/></action>' +
		'<action id="stateful"><when state="acute" output="?"/></action>' +
		'<action id="control"><when state="none" output="&#x8;"/><when state="acute" output="?"/></action>',
	terminators: '<when state="acute" output="´"/>'
});
const iso = Composer.parseSource('mini', FIVE_LEVELS, 'iso', TABLE);
const NONE = { base: null, shift: null, altgr: null, shift_altgr: null, command: null };
assert.deepEqual(iso, {
	id: 'mini',
	name: 'Mini',
	cells: {
		KeyA: {
			base: { text: 'a' },
			shift: { text: 'A' },
			altgr: { text: 'æ' },
			shift_altgr: { text: 'Æ' },
			command: { text: 'q' }
		},
		Backquote: { ...NONE, base: { dead: { action: 'dead' } } }
	},
	actions: {
		a: {
			none: { output: 'a', next: '' },
			acute: { output: 'á', next: '' },
			twice: { output: '1', next: '' },
			moved: { output: '', next: 'acute' },
			same: { output: 's', next: '' }
		},
		a2: {
			none: { output: 'a', next: '' },
			twice: { output: '2', next: '' },
			moved: { output: '', next: 'twice' },
			same: { output: 's', next: '' },
			extra: { output: 'x', next: '' }
		},
		dead: { none: { output: '', next: 'acute' }, acute: { output: '´', next: '' } },
		shown: { none: { output: '^', next: 'acute' }, acute: { output: '?', next: '' } },
		stateful: { acute: { output: '?', next: '' } },
		control: { none: { output: '\u0008', next: '' }, acute: { output: '?', next: '' } }
	},
	terminators: { acute: '´' },
	// Only what a character gives: dead, silent and control actions compose nothing.
	compositions: {
		acute: { a: { output: 'á', next: '' } },
		twice: { a: { output: '1', next: '' } },
		moved: { a: { output: '', next: 'acute' } },
		same: { a: { output: 's', next: '' } },
		extra: { a: { output: 'x', next: '' } }
	},
	ambiguous: new Set(['twice\u0000a', 'moved\u0000a'])
});
assert.deepEqual(
	Composer.parseSource('mini', FIVE_LEVELS, 'ansi', TABLE).cells.Backquote,
	{ ...NONE, base: { text: '@' } },
	'the convention names the code of the key that differs'
);
refuses(
	() => Composer.parseSource('mini', FIVE_LEVELS, 'jis', TABLE),
	'unknown_convention',
	'unknown_convention: jis',
	'unknown convention'
);

assert.deepEqual(
	Composer.referenceSource('ref', {
		name: 'Reference',
		dead: { acute: { terminator: '´', compose: { a: 'á', e: 'é' } } },
		rows: {
			KeyA: ['a', 'A', null, { dead: 'acute' }],
			Backquote: [{ dead: 'acute' }, '~', '`', null],
			Minus: [null, '_', null, null]
		}
	}),
	{
		id: 'ref',
		name: 'Reference',
		cells: {
			KeyA: {
				base: { text: 'a' },
				shift: { text: 'A' },
				altgr: null,
				shift_altgr: { dead: { action: 'dead_acute' } },
				command: { text: 'a' }
			},
			Backquote: {
				base: { dead: { action: 'dead_acute' } },
				shift: { text: '~' },
				altgr: { text: '`' },
				shift_altgr: null,
				command: null
			},
			Minus: { ...NONE, shift: { text: '_' } }
		},
		actions: { dead_acute: { none: { output: '', next: 'acute' } } },
		terminators: { acute: '´' },
		compositions: { acute: { a: { output: 'á', next: '' }, e: { output: 'é', next: '' } } },
		ambiguous: new Set()
	}
);

console.log('test-editor-mutation-composer: OK');
