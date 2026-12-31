// tools/test/editor-package/composer-typing.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Dead Key And Source Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-composer.md: the dead-key
 * state machine and the sources built from a registry or a reference layout.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written layouts, one rule each, so an expected value can be
 *    checked against the format by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, refuses, keylayout, oneMap } = require('../lib/editor-mutation-composer.cjs');

// ============================
// ======= 1/ Dead keys =======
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

// A reader that asks for the missing actions gets them, each once, and the other keys.
{
	const sets = `<keyMapSet id="s"><keyMap index="0"><key code="0" output="q"/><key code="1" action="gone"/><key code="2" action="gone"/></keyMap></keyMapSet>`;
	const table = { keys: [0, 1, 2].map((mac) => ({ code: `Key${mac}`, mac })) };
	const missing = [];
	const source = Composer.parseSource('x', keylayout({ sets }), 'iso', table, missing);
	assert.deepEqual(missing, ['gone']);
	assert.deepEqual(source.cells.Key0.base, { text: 'q' });
	assert.equal(source.cells.Key1.base, null);
	assert.throws(() => Composer.parseSource('x', keylayout({ sets }), 'iso', table), {
		code: 'keylayout_undefined_action',
		detail: 'gone'
	});
	const wrong = '<key code="0" output="q"/>';
	assert.throws(() => Composer.parseSource('x', wrong, 'iso', table, missing), {
		name: 'ComposerError'
	});
}

// ==========================
// ======= 2/ Sources =======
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

console.log('editor-package composer-typing: OK');
