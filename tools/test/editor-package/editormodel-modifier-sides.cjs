// tools/test/editor-package/editormodel-modifier-sides.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Modifier Side Tests
 * DESCRIPTION:
 * Checks that only the built-in modifiers have a left and a right side when the
 * editor picks the layer of the held modifiers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { IO, M, letter, layer, source } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor modifier side tests');

const held = (id, key) => ({ id, mode: 'held', keys: [key] });
const DOC = source({
	modifiers: [
		held('nav', 'F1'),
		held('nav_left', 'F2'),
		held('nav_right', 'F3'),
		held('kana_left', 'F4')
	],
	layers: [
		layer('base', [], { KeyA: letter('a') }),
		layer('nav', ['nav'], { KeyA: letter('n') }),
		layer('right', ['nav_right'], { KeyA: letter('r') }),
		layer('kana', ['kana'], { KeyA: letter('k') }),
		{ ...layer('up', ['shift'], { KeyA: letter('A') }), optional: ['alt', 'nav'] }
	]
});

test('a custom modifier ending in a side is a modifier of its own (custom-modifier-side)', () => {
	assert.deepEqual(IO.check(DOC), { ok: true });
	assert.equal(M.layerFor(DOC, ['nav']), 'nav');
	assert.equal(M.layerFor(DOC, ['nav_left']), null, 'not the left side of « nav »');
	assert.equal(M.layerFor(DOC, ['nav_right']), 'right');
	assert.equal(M.layerFor(DOC, ['nav', 'nav_left']), null);
	assert.equal(M.layerFor(DOC, ['shift', 'nav_left']), null, 'nor an optional « nav »');
	assert.equal(M.layerFor(DOC, ['kana_left']), null, 'Kana has no sides');
});

test('the sides of a built-in modifier still belong to it', () => {
	assert.equal(M.layerFor(DOC, ['shift_left', 'alt_right', 'nav']), 'up');
	assert.equal(M.layerFor(DOC, ['shift_right', 'alt_left']), 'up');
	for (const id of ['control', 'meta', 'alt'])
		for (const side of ['left', 'right']) {
			const doc = source({ layers: [layer('base', []), layer('one', [id])] });
			assert.equal(M.layerFor(doc, [`${id}_${side}`]), 'one', `${id}_${side}`);
		}
});

run();
