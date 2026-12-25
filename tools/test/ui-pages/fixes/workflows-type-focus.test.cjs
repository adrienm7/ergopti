// tools/test/ui-pages/fixes/workflows-type-focus.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Type Focus Tests
 * DESCRIPTION:
 * Picking another target or condition type redraws the editor to show the
 * fields of that type; the redrawn select must take the focus back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage, workflow } = require('../support/mutation-user-workflows-page.cjs');

/** Picks a type from the keyboard. */
function pick(page, id, type) {
	const before = page.byId(id);
	before.focus();
	page.change(id, type);
	assert.notEqual(page.byId(id), before, 'the editor was redrawn');
	assert.equal(page.byId(id).value, type);
}

test('a condition type keeps the focus on its select (workflow-type-focus)', () => {
	const step = { kind: 'if', condition: { type: 'app_front', app: 'A' }, then: [], else: [] };
	const page = openPage([workflow([step])]);
	pick(page, 'f-1-condition-type', 'matches');
	assert.equal(page.document.focusedId, 'f-1-condition-type');
});

test('a target type keeps the focus on its select', () => {
	const step = { kind: 'click_target', target: { type: 'text', text: 'A' } };
	const page = openPage([workflow([step])]);
	pick(page, 'f-1-target-type', 'image');
	assert.equal(page.document.focusedId, 'f-1-target-type');
});
