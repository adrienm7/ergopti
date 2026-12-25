// tools/test/ui-pages/fixes/workflows-step-focus.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Step Focus Tests
 * DESCRIPTION:
 * Moving or adding a step redraws the list, so the page must hand the focus to
 * a control of that step that can take it: Up is disabled on the first step,
 * Down on the last one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage, workflow } = require('../support/mutation-user-workflows-page.cjs');

const NOTIFY = { kind: 'notify', text: 'hi' };
const REPEAT = { kind: 'repeat', count: 2, steps: [] };

/** The step holding the focus, and the focused control. */
function focus(page) {
	let at = page.document.focused;
	assert.ok(at && at.isConnected, 'the focus left the page');
	const control = page.document.focusedId;
	while (!at.classList.contains('step')) at = at.parentNode;
	return [at.id, control];
}

/** Presses one tool of a step, focused first as a keyboard press leaves it. */
function press(page, step, tool) {
	const button = page.byId(step).querySelector(tool);
	button.focus();
	page.click(button);
}

/** Presses the « Add » button of a list. */
function add(page, select, kind) {
	const choose = page.byId(select);
	choose.value = kind;
	const button = choose.parentNode.querySelector('button');
	button.focus();
	page.click(button);
}

test('a step moved to the first place keeps the focus (workflow-step-focus)', () => {
	const page = openPage([workflow([{ ...NOTIFY }, { ...NOTIFY }, { ...NOTIFY }])]);
	press(page, 'step-2', '.btn-up');
	assert.deepEqual(focus(page), ['step-1', 'btn-down']);
});

test('a step moved to the last place keeps the focus', () => {
	const page = openPage([workflow([{ ...NOTIFY }, { ...NOTIFY }])]);
	press(page, 'step-1', '.btn-down');
	assert.deepEqual(focus(page), ['step-2', 'btn-up']);
});

test('the first step added takes the focus in its first field, never on Remove', () => {
	const page = openPage([workflow()]);
	add(page, 'add-root', 'wait');
	assert.deepEqual(focus(page), ['step-1', 'f-1-duration_ms']);
});

test('the first step added to a nested list takes the focus', () => {
	const page = openPage([workflow([{ ...REPEAT, steps: [] }])]);
	add(page, 'add-1-', 'wait');
	assert.deepEqual(focus(page), ['step-1-1', 'f-1-1-duration_ms']);
});

test('a later step added takes the focus on Up', () => {
	const page = openPage([workflow([{ ...NOTIFY }])]);
	add(page, 'add-root', 'wait');
	assert.deepEqual(focus(page), ['step-2', 'btn-up']);
});
