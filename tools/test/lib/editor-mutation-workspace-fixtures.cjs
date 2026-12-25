// tools/test/lib/editor-mutation-workspace-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Workspace Test Fixtures
 * DESCRIPTION:
 * The package globals of the workspace tests and the check of a refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./layout-editor-package.cjs');

const { W, Zip } = loadEditorPackage();

/** The refusal of a call: its error type, code, path and message. */
const refusal = (code, path) => (error) => {
	assert.ok(error instanceof W.WorkspaceError, `${error} is a WorkspaceError`);
	assert.equal(error.code, code);
	assert.equal(error.path, path);
	assert.equal(error.message, `${code}: ${path}`);
	return true;
};
const invalid = (path) => refusal('workspace_invalid', path);
const badBackup = (path) => refusal('backup_invalid', path);

module.exports = { W, Zip, refusal, invalid, badBackup };
