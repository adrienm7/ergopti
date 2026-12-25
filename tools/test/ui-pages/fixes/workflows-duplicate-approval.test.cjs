// tools/test/ui-pages/fixes/workflows-duplicate-approval.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Duplicate Approval Tests
 * DESCRIPTION:
 * Only « Approve » or an edit of a shell step may let an imported workflow run
 * its shell steps. Duplicating one is neither: the copy must reach the host
 * still marked as an import, since the drivers run any other origin unasked.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage, workflow } = require('../support/mutation-user-workflows-page.cjs');

const SHELL = { kind: 'shell', command: 'true' };

/** Duplicates the only workflow of a window. */
function duplicated(source, data) {
	const page = openPage([source], data, { random: [0.5] });
	page.click('btn-duplicate');
	return page;
}

/** What Save posts for the copy. */
function savedCopy(page) {
	page.take();
	page.click('btn-save');
	const [message] = page.take();
	assert.equal(message.action, 'save');
	return message.doc.workflows[1];
}

test('a copy of an unapproved import is saved as an import (workflow-duplicate-approval)', () => {
	const page = duplicated(workflow([SHELL], { origin: 'import' }));
	assert.equal(page.byId('import-banner').hidden, false, 'the copy asks for its approval');
	assert.equal(savedCopy(page).origin, 'import');
});

test('a shell step nested in the copy stays unapproved too', () => {
	const nested = { kind: 'repeat', count: 2, steps: [SHELL] };
	const page = duplicated(workflow([nested], { origin: 'import' }));
	assert.equal(page.byId('import-banner').hidden, false);
	assert.equal(savedCopy(page).origin, 'import');
});

test('an approval covers its own workflow, not the copy', () => {
	const page = duplicated(workflow([SHELL], { origin: 'import' }), { approved: { wf_a: true } });
	assert.equal(page.byId('import-banner').hidden, false);
	assert.equal(savedCopy(page).origin, 'import');
});

test('editing the shell step of the copy approves the copy alone', () => {
	const page = duplicated(workflow([SHELL], { origin: 'import' }));
	page.change('f-1-command', 'false');
	page.take();
	page.click('btn-save');
	const [{ doc }] = page.take();
	assert.deepEqual(
		doc.workflows.map((entry) => entry.origin),
		['import', 'local']
	);
});

test('a copy of a workflow made here runs unasked', () => {
	const page = duplicated(workflow([SHELL]));
	assert.equal(page.byId('import-banner').hidden, true);
	assert.equal(savedCopy(page).origin, 'local');
});
