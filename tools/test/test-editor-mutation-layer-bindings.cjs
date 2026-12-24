// tools/test/test-editor-mutation-layer-bindings.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Binding Tests
 * DESCRIPTION:
 * Runs the package's layer_model.js in this realm on chosen inputs and checks
 * what a binding means and where it exists.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Model, DATA, OSES } = require('./lib/editor-mutation-layer.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor binding tests');

// =====================================
// =====================================
// ======= 1/ Meaning of a value =======
// =====================================
// =====================================

test('the registry entry of a code, indexed once per data object', () => {
	let reads = 0;
	const keys = [{ code: 'KeyA', kind: 'key' }];
	const data = {
		get keys() {
			reads += 1;
			return keys;
		}
	};
	assert.equal(Model.keyEntry('KeyA', data), keys[0]);
	assert.equal(Model.keyEntry('KeyB', data), undefined);
	assert.equal(Model.keyEntry('KeyA', data), keys[0]);
	assert.equal(reads, 1);
});

test('the binding forms', () => {
	const parse = (value) => Model.parseBinding(value, DATA);
	const invalid = (value, problem) =>
		assert.deepEqual(parse(value), { type: 'invalid', problem }, String(value));
	invalid(3, 'a binding must be a string');
	invalid('nope', '"nope" is not a layer action');
	invalid('toString', '"toString" is not a layer action');
	invalid(':x', '":" is not a binding form');
	invalid('mouse:x', '"mouse:" is not a binding form');
	assert.deepEqual(parse('arrow_up'), { type: 'action', id: 'arrow_up' });
	for (const [text, count] of [
		['1', 1],
		['99', 99],
		['42', 42]
	])
		assert.deepEqual(parse(`repeat_count:${text}`), { type: 'repeat_count', count });
	for (const text of ['0', '100', '', 'x5', '5x', ' 5', '+5', '1e1', '5.0'])
		invalid(`repeat_count:${text}`, 'repeat_count takes an integer from 1 to 99');
	assert.deepEqual(parse('keystroke:KeyZ'), {
		type: 'keystroke',
		chords: [{ mods: [], key: 'KeyZ' }]
	});
	assert.deepEqual(parse('keystroke:primary+shift+KeyZ,fn+F2'), {
		type: 'keystroke',
		chords: [
			{ mods: ['primary', 'shift'], key: 'KeyZ' },
			{ mods: ['fn'], key: 'F2' }
		]
	});
	invalid('keystroke:', '"" is not a keyboard key');
	invalid('keystroke:KeyZ,', '"" is not a keyboard key');
	invalid('keystroke:ctrl+Nope', '"Nope" is not a keyboard key');
	invalid('keystroke:MouseLeft', '"MouseLeft" is not a keyboard key');
	invalid('keystroke:hyper+KeyZ', 'unknown modifier "hyper"');
	invalid('keystroke:ctrl+ctrl+KeyZ', 'modifier "ctrl" named twice');
});

test('a binding exists on the OSes the data says', () => {
	const data = {
		actions: { only: { platforms: ['macos'], reason_key: 'r.action' } },
		repeat_count: { min: 1, max: 9, platforms: ['linux'], reason_key: 'r.count' },
		modifier_order: ['ctrl', 'fn'],
		primary_modifier: { windows: 'ctrl', macos: 'fn', linux: 'fn' },
		modifiers: {
			ctrl: { platforms: OSES, reason_key: null },
			fn: { platforms: ['macos'], reason_key: 'r.fn' }
		},
		keys: [{ code: 'KeyA', kind: 'key' }]
	};
	const on = (value, os) => Model.bindingAvailability(value, os, data);
	const yes = { ok: true, reason_key: null };
	const no = (reason_key) => ({ ok: false, reason_key });
	assert.deepEqual(on('gone', 'macos'), no(null));
	assert.deepEqual(on('only', 'macos'), yes);
	assert.deepEqual(on('only', 'linux'), no('r.action'));
	assert.deepEqual(on('repeat_count:2', 'linux'), yes);
	assert.deepEqual(on('repeat_count:2', 'macos'), no('r.count'));
	assert.deepEqual(on('keystroke:ctrl+KeyA', 'linux'), yes);
	assert.deepEqual(on('keystroke:fn+KeyA', 'macos'), yes);
	assert.deepEqual(on('keystroke:fn+KeyA', 'linux'), no('r.fn'));
	assert.deepEqual(on('keystroke:KeyA,ctrl+fn+KeyA', 'windows'), no('r.fn'));
	// `primary` is the OS's own main modifier.
	assert.deepEqual(on('keystroke:primary+KeyA', 'windows'), yes);
	assert.deepEqual(on('keystroke:primary+KeyA', 'linux'), no('r.fn'));
});

test('a physical input is a layer key where its kind is taken', () => {
	const data = {
		keys: [
			{ code: 'KeyA', kind: 'key' },
			{ code: 'Wheel', kind: 'wheel' }
		],
		source_kinds: {
			key: { platforms: OSES, reason_key: null },
			wheel: { platforms: ['linux'], reason_key: 'r.wheel' }
		}
	};
	const on = (code, os) => Model.inputAvailability(code, os, data);
	assert.deepEqual(on('Nope', 'linux'), { ok: false, reason_key: null });
	assert.deepEqual(on('KeyA', 'macos'), { ok: true, reason_key: null });
	assert.deepEqual(on('Wheel', 'linux'), { ok: true, reason_key: null });
	assert.deepEqual(on('Wheel', 'macos'), { ok: false, reason_key: 'r.wheel' });
});

run();
