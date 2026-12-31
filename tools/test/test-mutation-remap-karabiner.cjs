// tools/test/test-mutation-remap-karabiner.cjs

/**
 * ==============================================================================
 * MODULE: Karabiner Remap Import Check
 * DESCRIPTION:
 * What a Karabiner-Elements file shows in the import: the tap and hold of each
 * manipulator of the selected profile, or the reason the application cannot
 * reproduce it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, plain, same, source } = require('./support/mutation-import-plan.cjs');

const read = (document) =>
	Remap.parse(
		source({ 'k.json': typeof document === 'string' ? document : JSON.stringify(document) }),
		catalog,
		'karabiner'
	).items;

/** The items of manipulators, in one rule. */
const manipulators = (...list) => read({ rules: [{ manipulators: list }] });

const caps = { key_code: 'caps_lock' };
const key = (code, extra = {}) => ({ key_code: code, ...extra });
const fields = (item) => plain([item.tap ?? null, item.hold ?? null, item.kind, item.reason]);

// ====================================
// ======= 1/ Taps and holds ==========
// ====================================

{
	const items = manipulators(
		{ from: caps, to: [key('escape')] },
		{ from: caps, to: [key('left_control')], to_if_alone: [key('escape')] },
		{ from: caps, to_if_alone: [key('tab')], to_if_held_down: [key('left_shift')] },
		{
			from: caps,
			to: [{ set_variable: { name: 'nav' } }],
			to_if_alone: [key('return_or_enter')]
		},
		{ from: caps, to_if_alone: [key('escape')] },
		{ from: caps },
		{ from: caps, to: [key('spacebar', { modifiers: [] })] }
	);
	same(items.map(fields), [
		['escape', null, 'remap', null],
		['escape', { modifiers: ['ctrl'] }, 'tap_hold', null],
		['tab', { modifiers: ['shift'] }, 'tap_hold', null],
		['enter', { layer: 'nav' }, 'tap_hold', null],
		['escape', null, 'remap', null],
		[null, null, 'remap', null],
		['space', null, 'remap', null]
	]);
	assert.equal(items[0].key, 'caps_lock');
	// A manipulator that names no key is shown without one.
	const [keyless] = manipulators({ to: [key('escape')] });
	same([keyless.key, keyless.tap, keyless.kind], [null, 'escape', 'remap']);
}
{
	// Every modifier a held key or its modifiers may name.
	const modifiers = {
		control: 'ctrl',
		left_control: 'ctrl',
		right_control: 'ctrl',
		shift: 'shift',
		left_shift: 'shift',
		right_shift: 'shift',
		option: 'alt',
		left_option: 'alt',
		right_option: 'alt_gr',
		command: 'win',
		left_command: 'win',
		right_command: 'win'
	};
	const items = manipulators(
		...Object.keys(modifiers).map((name) => ({
			from: caps,
			to_if_alone: [key('escape')],
			to_if_held_down: [key(name)]
		}))
	);
	same(
		items.map((item) => item.hold.modifiers),
		Object.values(modifiers).map((modifier) => [modifier])
	);
	// The same names listed as the modifiers of another held modifier.
	const listed = manipulators(
		...Object.keys(modifiers).map((name) => ({
			from: caps,
			to_if_alone: [key('escape')],
			to_if_held_down: [key('left_shift', { modifiers: [name] })]
		}))
	);
	same(
		listed.map((item) => item.hold.modifiers),
		Object.values(modifiers).map((modifier) => [modifier, 'shift'])
	);
}
{
	// A held key with modifiers, a held key that is none, and a hyper name.
	const items = manipulators(
		...[
			key('left_control', { modifiers: ['left_command', 'x'] }),
			key('a', { modifiers: ['shift'] }),
			key('spacebar')
		].map((held) => ({ from: caps, to_if_alone: [key('escape')], to_if_held_down: [held] }))
	);
	same(
		items.map((item) => item.hold.modifiers),
		[['win', 'x', 'ctrl'], ['shift'], ['space']]
	);
}

// ====================================
// ======= 2/ What cannot be done =====
// ====================================

{
	const two = [key('a'), key('b')];
	const condition = (type) => ({ from: caps, to: [key('spacebar')], conditions: [{ type }] });
	const items = manipulators(
		condition('frontmost_application_if'),
		condition('device_if'),
		condition('input_source_if'),
		condition('variable_if'),
		{ from: { simultaneous: [key('j'), key('escape')] }, to: [key('a')] },
		{ from: { pointing_button: 'button1' }, to: [key('a')] },
		{ from: caps, to: [{ pointing_button: 'button1' }] },
		{ from: caps, to_if_alone: [{ mouse_key: { x: 1 } }] },
		{ from: caps, to: [{ shell_command: 'ls' }] },
		{ from: caps, to_if_alone: [{ select_input_source: {} }] },
		{ from: caps, to_if_held_down: [{ shell_command: 'ls' }], to: [key('a')] },
		{ from: key('a', { modifiers: { mandatory: ['command'] } }), to: [key('b')] },
		{ from: caps, to: two },
		{ from: caps, to_if_alone: two },
		{ from: caps, to_if_alone: [key('a', { modifiers: ['shift'] })] },
		{ from: caps, to: [key('a', { modifiers: ['shift'] })] }
	);
	same(
		items.map((item) => item.reason),
		[
			'app_specific',
			'app_specific',
			'app_specific',
			null,
			'combo',
			'mouse',
			'mouse',
			'mouse',
			'macro',
			'macro',
			'macro',
			'shortcut',
			'macro',
			'macro',
			'shortcut',
			'shortcut'
		]
	);
	assert.equal(items[4].key, 'j+escape');
	assert.equal(items[0].key, 'caps_lock');
	assert.equal(items[14].kind, 'shortcut');
	// Optional modifiers or an empty list make no shortcut.
	for (const modifiers of [{ optional: ['any'] }, { mandatory: [] }])
		assert.equal(
			manipulators({ from: key('caps_lock', { modifiers }), to: [key('escape')] })[0].reason,
			null
		);
}

// ====================================
// ======= 3/ Documents ===============
// ====================================

{
	const profile = (name, extra = {}) => ({
		simple_modifications: [{ from: caps, to: [key(name)] }],
		...extra
	});
	const taps = (profiles) => read({ profiles }).map((item) => item.tap);
	same(taps([profile('a', { selected: false }), profile('b'), profile('c', { selected: true })]), [
		'b',
		'c'
	]);
	same(taps([profile('a', { selected: false })]), ['a'], 'the only profile is read anyway');
	// An older file writes the target alone, not in a list.
	const [old] = read({ profiles: [{ simple_modifications: [{ from: caps, to: key('tab') }] }] });
	assert.equal(old.tap, 'tab');
	assert.equal(old.where, 'k.json#simple1');
	same(read({ profiles: [{}] }), []);
	same(read({ profiles: [{ complex_modifications: {} }] }), []);
	same(read({ rules: [{}] }), []);
	same(read({}), []);
}
{
	const items = read({
		rules: [
			{ description: 'Mine', manipulators: [{ from: caps, to: [key('escape')] }] },
			{ manipulators: [{ from: caps }] }
		]
	});
	same(
		items.map((item) => [item.where, item.label]),
		[
			['k.json#rule1.1', 'Mine'],
			['k.json#rule2.1', '']
		]
	);
}
{
	const [broken] = read('{ nonsense');
	same([broken.reason, broken.where, broken.key], ['unreadable', 'k.json', null]);
	const score = (text) => plain(Remap.detect(source({ 'k.json': text }))[0] || null);
	same(score('{"simple_modifications" : []}'), { id: 'karabiner', score: 0.99 });
	same(score('{"manipulators": []}'), { id: 'karabiner', score: 0.99 });
	same(score('{"other": []}'), null);
}

console.log('remap import Karabiner: OK');
