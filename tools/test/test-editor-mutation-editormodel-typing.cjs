// tools/test/test-editor-mutation-editormodel-typing.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Typing Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the simulated typing and the preview typist.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: {tools.test}/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { M, letter, layer, source, TYPED } = require('./lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model typing tests');

// =============================
// =============================
// ======= 1/ Simulation =======
// =============================
// =============================

test('the simulation types the keys, their dead keys and chains', () => {
	const typed = (presses, platform = null) =>
		M.simulate(
			TYPED,
			presses.map((press) =>
				typeof press === 'string' ? { code: `Key${press}`, held: [] } : press
			),
			platform
		);
	const is = (presses, text, pending = null, platform = null) =>
		assert.deepEqual(typed(presses, platform), { text, pending }, JSON.stringify(presses));
	const shifted = { code: 'KeyA', held: ['shift_left'] };
	const nowhere = { code: 'KeyA', held: ['meta'] };
	is([], '');
	is(['A', shifted, 'X'], 'aAx');
	is(['A', 'X'], 'aks', null, 'linux');
	is(['D'], '', 'circ');
	is(['D', 'A', 'A'], 'âa');
	is(['D', shifted], '^A');
	is(['D', 'X', 'A'], '^xa');
	is(['D', 'T'], '', 'tilde');
	is(['D', 'T', 'A', 'A'], 'ãa');
	is(['D', 'U'], '1', 'tilde');
	is(['D', 'U', 'X'], '1~x');
	is(['D', 'G'], '^', 'tilde');
	is(['D', 'G', 'A'], '^ã');
	is(['Z', 'A'], 'a');
	is(['D', 'Z', 'A'], '^a', null);
	is(['D', nowhere, 'Q', 'A'], 'â', null);
	is(['A', nowhere], 'a');
});

test('what the emulation typed or sent ends a pending dead key', () => {
	const dead = { code: 'KeyD', held: [] };
	const plain = { code: 'KeyA', held: [] };
	const type = (...presses) => M.simulate(TYPED, presses, null);
	assert.deepEqual(type({ text: 'xy' }, plain), { text: 'xya', pending: null });
	assert.deepEqual(type({ label: 'control+KeyC' }), { text: '⟨control+KeyC⟩', pending: null });
	assert.deepEqual(type(dead, { text: '!' }, plain), { text: '^!a', pending: null });
	assert.deepEqual(type(dead, { label: 'meta+KeyC' }, plain), {
		text: '^⟨meta+KeyC⟩a',
		pending: null
	});
});

test('a layout without dead keys types its texts', () => {
	const doc = source({ layers: [layer('base', [], { KeyA: letter('a') })] });
	assert.deepEqual(M.simulate(doc, [{ code: 'KeyA', held: [] }], null), {
		text: 'a',
		pending: null
	});
});

// =========================
// =========================
// ======= 2/ Typist =======
// =========================
// =========================

test('the typist folds the sides of the held modifiers and keeps them on a sent key', () => {
	const typist = M.previewTypist(source({ remap: { Home: 'End' } }), 'linux');
	const home = (...held) => typist.down('Home', held, 0);
	const sent = (...held) => [{ code: 'End', held }];
	const label = (id) => [{ label: `${id}+End` }];
	assert.deepEqual(home(), sent());
	for (const id of ['shift', 'shift_left', 'shift_right'])
		assert.deepEqual(home(id), sent('shift'), id);
	assert.deepEqual(home('alt_right'), sent('alt_right'), 'AltGr types a level, not a chord');
	for (const [family, ids] of [
		['control', ['control', 'control_left', 'control_right']],
		['alt', ['alt', 'alt_left']],
		['meta', ['meta', 'meta_left', 'meta_right']]
	])
		for (const id of ids) assert.deepEqual(home(id), label(family), id);
	assert.deepEqual(home('shift_left', 'control_left'), [{ label: 'shift+control+End' }]);
	assert.deepEqual(home('num_lock', 'shift'), sent('shift'), 'a lock no driver reports');
});

test('the typist gives a native key back with what is held', () => {
	const typist = M.previewTypist(source(), 'macos');
	assert.deepEqual(typist.down('KeyA', ['shift_left', 'caps_lock'], 0), [
		{ code: 'KeyA', held: ['shift_left', 'caps_lock'] }
	]);
	assert.deepEqual(typist.up('KeyA', 1), []);
	assert.equal(typist.pendingThreshold(), null);
});

test('the typist reports Caps Lock to a shortcut that names it', () => {
	const send = (modifiers, send_key) => ({
		key: 'KeyA',
		modifiers,
		send_key,
		send_modifiers: ['meta']
	});
	const typist = M.previewTypist(
		source({ shortcuts: [send(['caps_lock'], 'KeyC'), send(['control'], 'KeyD')] }),
		'linux'
	);
	assert.deepEqual(typist.down('KeyA', ['caps_lock'], 0), [{ label: 'meta+KeyC' }]);
	assert.deepEqual(typist.down('KeyA', ['control_right'], 0), [{ label: 'meta+KeyD' }]);
	assert.deepEqual(typist.down('KeyA', [], 0), [{ code: 'KeyA', held: [] }]);
});

const HELD = source({
	modifiers: [{ id: 'nav', mode: 'held', keys: ['KeyN'] }],
	layers: [
		layer('base', [], { KeyA: letter('a'), KeyB: letter('b'), KeyK: { key: 'KeyB' } }),
		layer('up', ['shift'], { KeyA: letter('A'), KeyB: letter('B'), KeyK: { key: 'KeyB' } }),
		layer('nav', ['nav'], { KeyA: letter('n') })
	],
	tap_holds: [
		{ key: 'Space', tap: letter(' '), hold_modifier: 'shift', threshold_ms: 200 },
		{ key: 'Enter', tap: letter('!'), hold_modifier: 'nav', threshold_ms: 90 }
	]
});

test('the typist owns the keys of the custom modifiers and the tap-holds', () => {
	const typist = M.previewTypist(HELD, 'linux');
	for (const code of ['KeyN', 'Space', 'Enter']) assert.equal(typist.owns(code), true, code);
	assert.equal(typist.owns('KeyA'), false);
});

test('the typist types a tap, and types shifted while a hold holds Shift', () => {
	const typist = M.previewTypist(HELD, 'linux');
	const type = (entries) => M.simulate(HELD, entries, null).text;
	assert.deepEqual(typist.down('Space', [], 1000), []);
	assert.equal(typist.pendingThreshold(), 200);
	assert.deepEqual(typist.tick(1199), []);
	assert.deepEqual(typist.up('Space', 1199), [{ text: ' ' }]);
	assert.equal(typist.pendingThreshold(), null);
	typist.down('Space', [], 2000);
	assert.deepEqual(typist.tick(2200), []);
	assert.equal(typist.pendingThreshold(), null, 'the hold has started');
	assert.deepEqual(typist.down('KeyA', [], 2210), [{ code: 'KeyA', held: ['shift'] }]);
	assert.equal(
		type(typist.down('KeyA', ['caps_lock'], 2220)),
		'',
		'no layer has Shift and Caps Lock'
	);
	assert.equal(type(typist.down('KeyK', [], 2230)), 'B', 'a sent key is shifted too');
	assert.deepEqual(typist.up('Space', 2300), []);
	assert.deepEqual(typist.down('KeyA', [], 2310), [{ code: 'KeyA', held: [] }]);
	assert.equal(type(typist.down('KeyK', [], 2320)), 'b');
});

test('the typist types the emulated layer a custom modifier selects', () => {
	const typist = M.previewTypist(HELD, 'linux');
	assert.deepEqual(typist.down('KeyN', [], 0), []);
	assert.deepEqual(typist.down('KeyA', [], 1), [{ text: 'n' }]);
	assert.deepEqual(typist.up('KeyN', 2), []);
	assert.deepEqual(typist.down('KeyA', [], 3), [{ code: 'KeyA', held: [] }]);
	typist.down('Enter', [], 100);
	assert.equal(typist.pendingThreshold(), 90);
	assert.deepEqual(typist.down('KeyA', [], 190), [{ text: 'n' }]);
});

run();
