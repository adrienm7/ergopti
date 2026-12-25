// tools/test/editor-package/editormodel-removals.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Removal Tests
 * DESCRIPTION:
 * Checks the removal of a dead key and of an NLS function the document does not
 * hold, the table that would hold it missing included.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { M, source, edit, refused } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor removal tests');

const circ = { id: 'circ', terminator: '^', rules: [] };

test('removing an undeclared dead key is refused (remove-dead-key-unknown)', () => {
	refused(() => M.removeDeadKey(source(), 'circ'), 'dead_key_unknown', 'dead_keys.circ');
	refused(
		() => M.removeDeadKey(source({ dead_keys: [circ] }), 'grave'),
		'dead_key_unknown',
		'dead_keys.grave'
	);
	assert.deepEqual(edit('removeDeadKey', source({ dead_keys: [circ] }), 'circ'), source());
});

test('a document without Windows records has no NLS function to remove (remove-nls-absent)', () => {
	assert.deepEqual(edit('removeNls', source(), 'KeyA', ['shift']), source());
	const flags = source({ windows: { flags: ['altgr'] } });
	assert.deepEqual(edit('removeNls', flags, 'KeyA', ['shift']), flags);
});

run();
