// tools/test/editor-package/editormodel-reference-scope.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Reference Scope Tests
 * DESCRIPTION:
 * A dead key may share its id with a modifier: what names the modifier does
 * not use the dead key. A key no rule can answer ends the pending dead key, and
 * a dead key created by the editor starts with no terminator.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO, M } = loadEditorPackage();

// A dead key called like the built-in modifier an NLS chord names.
const shared = M.setDeadKey(IO.create('demo', 'Demo'), 'shift', '', 'x');
shared.windows = { nls: [{ key: 'KeyA', modifiers: ['shift'], function: 'kana_lock' }] };
assert.equal(IO.check(shared).ok, true, JSON.stringify(IO.check(shared)));
assert.deepEqual([...M.references(shared, 'dead_key', 'shift')], []);
assert.deepEqual([...M.references(shared, 'modifier', 'shift')], ['windows.nls[0]']);
assert.equal(M.removeDeadKey(shared, 'shift').dead_keys, undefined);

// An action key is no rule's input, not even an input_dead_key rule's.
let doc = M.setDeadKey(IO.create('demo', 'Demo'), 'circ', '', '^');
doc = M.setDeadRule(doc, 'circ', 'a', { text: 'â' });
doc.dead_keys[0].rules.push({ input_dead_key: 'circ', text: 'DOUBLE' });
doc.layers[0].keys = { KeyC: { dead_key: 'circ' }, KeyX: { action: 'arrow_left' } };
assert.equal(IO.check(doc).ok, true, JSON.stringify(IO.check(doc)));
const typed = M.simulate(doc, [
	{ code: 'KeyC', held: [] },
	{ code: 'KeyX', held: [] }
]);
assert.deepEqual({ ...typed }, { text: '^', pending: null });

assert.equal(
	M.setDeadKey(IO.create('demo', 'Demo'), 'grave', '', '`').dead_keys[0].terminator,
	'`'
);

console.log('editor-package editormodel-reference-scope: OK');
