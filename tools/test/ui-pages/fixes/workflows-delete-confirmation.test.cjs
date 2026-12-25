// tools/test/ui-pages/fixes/workflows-delete-confirmation.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Delete Confirmation Tests
 * DESCRIPTION:
 * The first press of Delete asks about one named workflow. The request must die
 * with the selection: WebKit gives a clicked button no focus, so no blur event
 * can be relied on to cancel it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage, workflow } = require('../support/mutation-user-workflows-page.cjs');

/** A window on two workflows whose first one waits for its confirmation. */
function armedOnFirst() {
	const page = openPage(
		[workflow([], { id: 'wf_a', name: 'Alpha' }), workflow([], { id: 'wf_b', name: 'Beta' })],
		{},
		{ random: [0.5] }
	);
	page.click('btn-delete');
	assert.equal(page.byId('btn-delete').textContent, '<editor.confirm_delete Alpha>');
	return page;
}

/** The names left in the list. */
const names = (page) =>
	page.document.querySelectorAll('.workflow-item').map((button) => button.textContent);

/** Every gesture or host answer that selects another workflow. */
const SELECTIONS = {
	'another row': (page) => page.click(page.document.querySelectorAll('.workflow-item')[1]),
	New: (page) => page.click('btn-new'),
	Duplicate: (page) => page.click('btn-duplicate'),
	'an import': (page) =>
		page.window.onImported({ ok: true, workflows: [workflow([], { id: 'wf_c', name: 'Gamma' })] })
};

for (const [gesture, act] of Object.entries(SELECTIONS)) {
	test(`${gesture} cancels the pending deletion (workflow-delete-confirmation)`, () => {
		const page = armedOnFirst();
		act(page);
		const before = names(page);
		assert.equal(page.byId('btn-delete').textContent, '<editor.delete>');
		page.click('btn-delete');
		assert.deepEqual(names(page), before, 'one press deletes nothing');
	});
}

test('two presses on the same workflow still delete it', () => {
	const page = armedOnFirst();
	page.click('btn-delete');
	assert.deepEqual(names(page), ['Beta']);
	assert.equal(page.byId('btn-delete').textContent, '<editor.delete>');
});
