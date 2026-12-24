// tools/test/test-editor-mutation-compiler-import.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (import)
 * DESCRIPTION:
 * Imports small hand-written .keylayout files into structured records, against
 * the records that {format}/schema/layout-source-format.md
 * defines (« Structured import »).
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. Fixtures written here, one per rule: a registry file would exercise the
 *    refusals and the name collisions too rarely.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	act,
	action,
	key,
	map,
	selected,
	read
} = require('./lib/editor-mutation-compiler-keylayout.cjs');
const { refuses } = require('./lib/editor-mutation-compiler.cjs');

// =========================
// ======= 1/ Import =======
// =========================

{
	const source = read({
		attributes: 'name="My Kb" id="-5"',
		selects: [
			selected(0, ''),
			selected(3, 'anyShift  caps?', ' rightOption\tcommand', 'control?'),
			selected(4, 'rightOption anyShift'),
			selected(5, 'caps?')
		],
		maps: [
			map(0, [
				act(0, 'a'),
				key(1, 's'),
				key(2, '&#x0010;'),
				key(3, 'e'),
				act(8, 'dead^'),
				key(9, ''),
				act(14, 'e'),
				// The standard output of a system key stays implicit, another one does not.
				key(36, '&#x000D;'),
				key(48, 'T'),
				key(51, '&#x0010;'),
				// Codes no table names: only a visible text there is a mapping.
				key(52, '&#x0003;'),
				key(57, '&#x0010;'),
				key(66, '*'),
				key(63, '&#x0003;'),
				act(68, 'star'),
				key(127, '!')
			]),
			map(3, [key(0, 'A')]),
			map(4, [key(2, 'D')], ' baseMapSet="ISO" baseIndex="3"'),
			map(5, [])
		],
		actions: [
			action('a', 'state="none" output="a"', 'state="S 1" output="â"', 'state="s_1" next="S 1"'),
			action('e', 'state="none" output="e"', 'state="S 1" output="ê" next="none"'),
			action('dead^', 'state="none" next="S 1"', 'state="S 1" output="^^"'),
			action('star', 'state="none" output="☆"'),
			action('D2', 'state="none" next="s_1"')
		],
		terminators: { 'S 1': '^' }
	});
	assert.deepEqual(source, {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'kb', name: 'My Kb' },
		physical: { base: 'iso' },
		layers: [
			{
				id: 'base',
				required: [],
				optional: [],
				keys: {
					KeyA: { text: 'a' },
					KeyS: { text: 's' },
					KeyD: { disabled: true },
					// A plain output types outside the dead keys the action e answers.
					KeyF: { text: 'e', compose: false },
					KeyC: { dead_key: 's_s_1' },
					KeyV: { text: '' },
					KeyE: { text: 'e' },
					Tab: { text: 'T' },
					Backspace: { disabled: true },
					MacCode66: { text: '*' },
					MacCode68: { text: '☆', compose_as: 'star' },
					MacCode127: { text: '!' }
				}
			},
			{
				id: 'shift',
				required: ['shift'],
				optional: ['caps_lock'],
				alternatives: [
					{ required: ['alt_right', 'meta'], optional: [] },
					{ required: [], optional: ['control_left'] }
				],
				keys: { KeyA: { text: 'A' } }
			},
			{
				id: 'shift_alt_right',
				required: ['alt_right', 'shift'],
				optional: [],
				keys: { KeyA: { text: 'A' }, KeyD: { text: 'D' } }
			},
			{ id: 'base_5', required: [], optional: ['caps_lock'], keys: {} }
		],
		dead_keys: [
			{
				id: 's_s_1',
				state: 'S 1',
				action_id: 'dead^',
				terminator: '^',
				rules: [
					{ input: 'a', text: 'â' },
					{ input: 'e', text: 'ê' },
					{ input_dead_key: 's_s_1', text: '^^' }
				]
			},
			{ id: 's_1', action_id: 'D2', terminator: '', rules: [{ input: 'a', next: 's_s_1' }] }
		],
		exports: { macos: { format: 'bundle', internal_name: 'My Kb', keyboard_id: -5 } }
	});
}

{
	// A file named as the source, without an integer id, needs no macOS name or id.
	for (const id of ['', ' id=""', ' id="1.5"', ' id="abc"'])
		assert.deepEqual(read({ attributes: `name="kb"${id}` }), {
			format: 'ergopti-layout',
			version: 1,
			layout: { id: 'kb', name: 'kb' },
			physical: { base: 'iso' },
			layers: [{ id: 'base', required: [], optional: [], keys: { KeyA: { text: 'a' } } }],
			exports: { macos: { format: 'bundle' } }
		});
	// The convention chooses which position the two codes Apple numbers apart are.
	const maps = [map(0, [key(10, '$')])];
	assert.deepEqual(read({ maps }).layers[0].keys, { Backquote: { text: '$' } });
	assert.deepEqual(read({ maps }, 'ansi').layers[0].keys, { IntlBackslash: { text: '$' } });
}

{
	// Every state gets one identifier: its name when it is one, else a unique spelling.
	const states = ['A-B', 'a b', 'a+b', 's_a_b', 'É9', '9z', 'abC', 'ab c', 'x'];
	const ids = ['s_a_b', 's_a_b_2', 's_a_b_3', 's_a_b_4', 's__9', 's_9z', 's_abc', 's_ab_c', 'x'];
	const { dead_keys: dead } = read({
		terminators: Object.fromEntries(states.map((state) => [state, '~']))
	});
	assert.deepEqual(
		dead.map(({ id, state }) => [id, state]),
		states.map((state, index) => [ids[index], ids[index] === state ? undefined : state])
	);
	assert(!('state' in dead[8]) && !('action_id' in dead[8]));
}

{
	// An action id the compiler derives anyway is dropped, any other name is kept.
	const named = (id, terminator, { keys = [], actions = [], whens = [] } = {}) =>
		read({
			maps: [map(0, [act(8, id), ...keys])],
			actions: [action(id, 'state="none" next="circ"', ...whens), ...actions],
			terminators: { circ: terminator }
		}).dead_keys[0].action_id;
	assert.equal(named('^', '^'), undefined);
	assert.equal(named('dead_circ', ''), undefined);
	assert.equal(named('dead_circ', '^^'), undefined);
	assert.equal(named('dead_circ', '^'), 'dead_circ');
	assert.equal(named('mine', '^'), 'mine');
	// The terminator is taken once a rule answers to it, or a key composes as it.
	const answers = { actions: [action('^', 'state="none" output="^"', 'state="circ" output="x"')] };
	assert.equal(named('dead_circ', '^', answers), undefined);
	const composes = {
		keys: [act(0, '^')],
		actions: [action('^', 'state="none" output="★"')]
	};
	assert.equal(named('dead_circ', '^', composes), undefined);
}

{
	// An action with an empty id that no key reaches has no behaviour (Bépo has one).
	const source = read({
		actions: [action('', 'state="none" output=""', 'state="circ" output="^"')],
		terminators: { circ: '^' }
	});
	assert.deepEqual(source.dead_keys, [{ id: 'circ', terminator: '^', rules: [] }]);
	// A key typing no text is no reference to it.
	const silent = read({
		maps: [map(0, [key(9, '')])],
		actions: [action('', 'state="none" output=""', 'state="circ" output="^"')],
		terminators: { circ: '^' }
	});
	assert.deepEqual(silent.dead_keys, source.dead_keys);
	assert.equal(silent.layers[0].keys.KeyV.text, '');
	// A key reaching it, even on a layer nothing selects, gives it one no rule can hold.
	refuses(
		() =>
			read({
				maps: [map(0, [key(0, 'a')]), map(7, [act(0, '')])],
				actions: [action('', 'state="none" output=""', 'state="circ" output="^"')]
			}),
		'source_invalid',
		'dead_keys[0].rules[0].input'
	);
}

{
	// A rule keeps its text, its next dead key or both, an empty text included.
	const source = read({
		maps: [map(0, [act(0, 'a'), key(1, 'c'), act(8, 'circ')])],
		actions: [
			action('a', 'state="none" output="a"', 'state="s" output="â"', 'state="t" output=""'),
			action('b', 'state="none" output="b"', 'state="s" output="x" next="t"'),
			action('c', 'state="none" output="c"'),
			action('circ', 'state="none" next="s"', 'state="s" next="t"')
		],
		terminators: { s: '^' }
	});
	assert.deepEqual(source.dead_keys, [
		{
			id: 's',
			action_id: 'circ',
			terminator: '^',
			rules: [
				{ input: 'a', text: 'â' },
				{ input: 'b', text: 'x', next: 't' },
				{ input_dead_key: 's', next: 't' }
			]
		},
		{ id: 't', terminator: '', rules: [{ input: 'a', text: '' }] }
	]);
	// No dead key answers to c: its key needs no compose field to type it plainly.
	assert.deepEqual(source.layers[0].keys, {
		KeyA: { text: 'a' },
		KeyS: { text: 'c' },
		KeyC: { dead_key: 's' }
	});
}

console.log('layout source compiler import: ok');
