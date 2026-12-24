// tools/test/test-editor-mutation-emulation-selection.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Selection Tests
 * DESCRIPTION:
 * Types on source_emulation.js and checks layer selection and key actions, as
 * layout-source-format.md, « Emulation of
 * what no .keylayout holds », describes them.
 *
 * FEATURES & RATIONALE:
 * 1. Small tables, one rule each: a wrong decision names the rule it breaks,
 *    which the shared corpus vectors (one large table) cannot do.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Engine,
	test,
	text,
	key,
	took,
	left,
	table,
	layer,
	start,
	press,
	once,
	report
} = require('./lib/editor-mutation-emulation.cjs');

// ============================
// ======= 1/ Selection =======
// ============================

test('the module names its format and the modifiers a driver reports', () => {
	assert.equal(Engine.FORMAT, 'ergopti-layout-emulation');
	assert.equal(Engine.VERSION, 1);
	assert.deepEqual(Engine.REPORTED, ['shift', 'control', 'alt', 'alt_right', 'meta', 'caps_lock']);
});

test('a selector takes an unsided modifier for either side, never one side for the other', () => {
	const matches = (required, pressed, optional = []) =>
		Engine.selectorMatches({ required, optional }, pressed);
	assert.equal(matches([], []), true);
	for (const id of ['shift', 'control', 'alt', 'meta'])
		for (const side of ['left', 'right']) {
			assert.equal(matches([id], [`${id}_${side}`]), true, `${id} is held on the ${side}`);
			assert.equal(matches([`${id}_${side}`], [id]), true, `an unsided ${id} may be the ${side}`);
			assert.equal(matches([`${id}_${side}`], [`${id}_${side}`]), true);
		}
	assert.equal(matches(['shift_left'], ['shift_right']), false);
	assert.equal(matches(['alt_right'], ['alt_left']), false);
	assert.equal(matches(['shift'], ['control']), false);
	assert.equal(matches(['shift_left'], ['control_left']), false);
});

test('a custom modifier ending in a side is a modifier of its own', () => {
	const matches = (required, pressed) =>
		Engine.selectorMatches({ required, optional: [] }, pressed);
	assert.equal(matches(['nav_left'], ['nav_left']), true);
	assert.equal(matches(['nav_left'], ['nav']), false);
	assert.equal(matches(['nav'], ['nav_right']), false);
	assert.equal(matches(['caps_lock'], ['caps_lock']), true);
});

test('a selector needs all its required modifiers and nothing beyond the optional ones', () => {
	const selector = { required: ['shift', 'control'], optional: ['caps_lock', 'alt'] };
	const matches = (pressed) => Engine.selectorMatches(selector, pressed);
	assert.equal(matches(['shift', 'control']), true);
	assert.equal(matches(['shift']), false, 'one required modifier is missing');
	assert.equal(matches([]), false);
	assert.equal(matches(['shift', 'control', 'caps_lock']), true);
	assert.equal(matches(['shift', 'control', 'alt_right', 'caps_lock']), true);
	assert.equal(matches(['shift', 'control', 'caps_lock', 'meta']), false, 'Meta is not allowed');
	assert.equal(matches(['caps_lock']), false);
});

test('the first matching layer types, through any of its selectors', () => {
	const records = {
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }),
			{
				id: 'upper',
				selectors: [
					{ required: ['shift'], optional: [] },
					{ required: ['caps_lock'], optional: ['control'] }
				],
				keys: { KeyA: { text: 'A' } }
			},
			layer('late', ['shift'], { KeyA: { text: 'never' } }),
			layer('altgr', ['alt_right'], { KeyA: { text: 'æ' } })
		]
	};
	assert.deepEqual(once(records, 'KeyA'), took(text('a')));
	assert.deepEqual(once(records, 'KeyA', ['shift']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['caps_lock']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['caps_lock', 'control']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['alt_right']), took(text('æ')));
	assert.deepEqual(once(records, 'KeyA', ['meta']), left(), 'no layer: the OS keeps the key');
	// A lock no driver reports selects nothing and stops nothing.
	assert.deepEqual(once(records, 'KeyA', ['num_lock']), took(text('a')));
});

test('a layer the emulation cannot select is skipped', () => {
	const layers = (selectable) => ({
		layers: [
			layer('first', [], { KeyA: { text: '1' } }, { selectable }),
			layer('second', [], { KeyA: { text: '2' } })
		]
	});
	assert.deepEqual(once(layers(false), 'KeyA'), took(text('2')));
	assert.deepEqual(once(layers(true), 'KeyA'), took(text('1')));
	assert.deepEqual(once(layers(undefined), 'KeyA'), took(text('1')), 'selectable by default');
});

test('an unmapped key goes to the OS on a native layer and types nothing on an emulated one', () => {
	const layers = (native) => ({ layers: [layer('base', [], {}, { native })] });
	assert.deepEqual(once(layers(true), 'KeyA'), left());
	assert.deepEqual(once(layers(false), 'KeyA'), took());
	assert.deepEqual(once(layers(undefined), 'KeyA'), took());
});

test('a key press without a held list has no modifier', () => {
	const session = start({ layers: [layer('base', [], { KeyA: { text: 'a' } })] });
	assert.deepEqual(Engine.press(session, 'KeyA', undefined, 0), took(text('a')));
});

// ==============================
// ======= 2/ Key actions =======
// ==============================

test('a key chord sends its key with its own modifiers and a disabled key nothing', () => {
	const records = {
		layers: [
			layer('base', [], {
				KeyA: { key: 'KeyC', modifiers: ['control', 'shift'] },
				KeyB: { key: 'Escape' },
				KeyC: { disabled: true },
				KeyD: { text: '' }
			})
		]
	};
	assert.deepEqual(once(records, 'KeyA'), took(key('KeyC', ['control', 'shift'])));
	assert.deepEqual(once(records, 'KeyB'), took(key('Escape')));
	assert.deepEqual(once(records, 'KeyC'), took());
	const session = start(records);
	press(session, 'KeyA').actions[0].modifiers.push('meta');
	assert.deepEqual(
		press(session, 'KeyA'),
		took(key('KeyC', ['control', 'shift'])),
		'a caller changing an action does not change the layout'
	);
});

test('a compiled layer holds each mapping of its keys', () => {
	const model = Engine.compile(
		table({
			layers: [
				layer('base', [], { KeyA: { text: 'a' }, KeyB: { disabled: true, note: 'dropped' } })
			]
		})
	);
	assert.deepEqual(
		[...model.layers[0].keys],
		[
			['KeyA', { text: 'a' }],
			['KeyB', { disabled: true }]
		]
	);
});

test('the auto-repeat of a text key types again and its release is left alone', () => {
	const session = start({ layers: [layer('base', [], { KeyA: { text: 'a' } })] });
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
	assert.deepEqual(Engine.release(session, 'KeyA', 1), left());
});

test('a compiled table does not follow later changes of its source', () => {
	const source = table({
		layers: [layer('up', ['shift'], { KeyA: { key: 'KeyB', modifiers: ['control'] } })],
		shortcuts: [{ key: 'KeyS', modifiers: ['meta'], send_key: 'KeyT', send_modifiers: ['alt'] }]
	});
	const session = Engine.newSession(Engine.compile(source));
	source.layers[0].selectors[0].required.push('meta');
	source.layers[0].keys.KeyA.modifiers.push('meta');
	source.shortcuts[0].modifiers.push('shift');
	source.shortcuts[0].send_modifiers.push('shift');
	assert.deepEqual(press(session, 'KeyA', ['shift']), took(key('KeyB', ['control'])));
	assert.deepEqual(press(session, 'KeyS', ['meta']), took(key('KeyT', ['alt'])));
});

test('a shortcut matches its exact modifiers, Caps Lock ignored unless it names it', () => {
	const send = (send_key, k, modifiers, send_modifiers) => ({
		key: k,
		modifiers,
		send_key,
		send_modifiers
	});
	const records = {
		layers: [layer('any', [], {}, { native: true })],
		shortcuts: [
			send('KeyX', 'KeyA', ['control'], ['meta', 'shift']),
			send('KeyY', 'KeyB', ['control', 'caps_lock'], []),
			send('KeyZ', 'KeyB', ['control'], [])
		]
	};
	const session = start(records);
	assert.deepEqual(press(session, 'KeyA', ['control']), took(key('KeyX', ['meta', 'shift'])));
	press(session, 'KeyA', ['control']).actions[0].modifiers.push('alt');
	assert.deepEqual(
		press(session, 'KeyA', ['control', 'caps_lock']),
		took(key('KeyX', ['meta', 'shift']))
	);
	assert.deepEqual(press(session, 'KeyA', []), left(), 'its modifier is not held');
	assert.deepEqual(press(session, 'KeyA', ['control', 'alt']), left(), 'one modifier too many');
	assert.deepEqual(press(session, 'KeyC', ['control']), left(), 'another key');
	assert.deepEqual(press(session, 'KeyB', ['control', 'caps_lock']), took(key('KeyY')));
	assert.deepEqual(press(session, 'KeyB', ['control']), took(key('KeyZ')));
});

test('a remap sends its target with the held modifiers and an empty one disables the key', () => {
	const session = start({
		layers: [layer('base', [], { Home: { text: 'no' }, Insert: { text: 'i' } })],
		remaps: [
			{ key: 'Home', to: 'End' },
			{ key: 'PageDown', to: '' }
		]
	});
	assert.deepEqual(press(session, 'Home'), took(key('End')));
	assert.deepEqual(
		press(session, 'Home', ['caps_lock', 'meta', 'alt_right', 'alt', 'control', 'shift']),
		took(key('End', ['shift', 'control', 'alt', 'alt_right', 'meta'])),
		'Caps Lock is a lock, not a modifier of the hand'
	);
	assert.deepEqual(press(session, 'PageDown'), took());
	assert.deepEqual(press(session, 'Insert'), took(text('i')));
});

report('selection and key actions');
