// tools/test/test-mutation-shortcut-sequences-editor-panels.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, Open Options Panels
 * DESCRIPTION:
 * The options panel a user opened stays open on the same shortcut when the
 * host answers with its list again, even when rows before it have gone or
 * moved.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { hostState, binding, loadEditor } = require('./support/shortcut-sequences-page.cjs');

const A = binding('double-primary_a');
const K = binding('double-primary_k');
const Z = binding('double-primary_z');

/** A page listing bindings, the panel of one of its rows opened. */
function opened(bindings, index) {
	const page = loadEditor(hostState({ bindings }));
	page.el(`binding-${index}-details`).open = true;
	return page;
}

/** Which rows show their options open. */
const openRows = (page) =>
	page.el('bindings').children.map((row) => row.byTag('details').some((panel) => panel.open));

test('an open panel stays open when the list comes back unchanged', () => {
	const page = opened([A, K], 1);
	page.send(hostState({ bindings: [A, K] }));
	assert.deepEqual(openRows(page), [false, true]);
});

test('an open panel follows its shortcut when a row before it is removed', () => {
	const page = opened([A, K, Z], 1);
	page.send(hostState({ bindings: [K, Z] }));
	assert.deepEqual(openRows(page), [true, false]);
});

test('removing the open shortcut opens no other panel', () => {
	const page = opened([A, K], 0);
	page.send(hostState({ bindings: [K] }));
	assert.deepEqual(openRows(page), [false]);
});

test('an open panel follows its shortcut when the rows change order', () => {
	const page = opened([A, K], 1);
	page.send(hostState({ bindings: [K, A] }));
	assert.deepEqual(openRows(page), [true, false]);
});
