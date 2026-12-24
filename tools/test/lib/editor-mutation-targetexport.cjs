// tools/test/lib/editor-mutation-targetexport.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Export Test Harness
 * DESCRIPTION:
 * Loads LayoutTargetExport from the package and holds the refusal assertion and
 * the Windows document the test-editor-mutation-targetexport-*.cjs files share.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage, runScript, scriptPath } = require('./layout-editor-package.cjs');

loadEditorPackage();
runScript(scriptPath(['src', 'web', 'layout_composer', 'target_export.js']));
const E = vm.runInThisContext('LayoutTargetExport');
const clone = (value) => JSON.parse(JSON.stringify(value));

const NOT_GIVEN = Symbol('no details');
/** The call must refuse with this reason, and these details or none. */
function refused(call, reason, details = NOT_GIVEN) {
	assert.throws(call, (error) => {
		assert(error instanceof E.TargetExportError, String(error));
		assert.equal(error.name, 'TargetExportError');
		assert.equal(error.message, reason);
		if (details === NOT_GIVEN) assert(!('details' in error), 'no details');
		else assert.deepEqual(clone(error.details), details);
		return true;
	});
}

const WINDOWS = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdprobe' };
const klcDocument = (windows = {}, layout = {}) => ({
	layout: { id: 'probe', name: 'Probe', ...layout },
	exports: { windows: { ...WINDOWS, ...windows } }
});

module.exports = { E, clone, refused, WINDOWS, klcDocument };
