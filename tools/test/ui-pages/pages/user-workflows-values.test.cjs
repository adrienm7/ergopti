// tools/test/ui-pages/pages/user-workflows-values.test.cjs

/**
 * ==============================================================================
 * MODULE: Values of Action Steps in the Workflow Editor
 * DESCRIPTION:
 * The value the host's prompt collects, the workflows a step may run, the
 * refusal to save a step still missing its value, and an action of another
 * system kept as stored.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	openPage,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const ACTIONS = [
	{ id: 'run_command', label: 'Command', parameter: 'command' },
	{ id: 'open_url', label: 'Address', parameter: 'url' },
	{ id: CATALOGUE.workflow_action, label: 'Workflow', parameter: 'workflow' },
	{ id: 'select_all', label: 'All' }
];
const step = (action, extra) => ({ kind: 'run_action', action, ...extra });
const open = (steps, extra = {}, others = []) =>
	openPage([workflow(steps, extra), ...others], { actions: ACTIONS });

/** Presses « choose » on the first step and returns what the host is asked. */
function ask(page) {
	page.take();
	page.click('f-1-parameter-choose');
	return page.take();
}

test('the host is asked for the value of the action, with what is stored', () => {
	const empty = open([step('open_url')]);
	assert.deepEqual(ask(empty), [{ action: 'pick_parameter', target: 'open_url', value: '' }]);
	const stored = open([step('open_url', { parameter: 'https://a' })]);
	assert.deepEqual(ask(stored), [
		{ action: 'pick_parameter', target: 'open_url', value: 'https://a' }
	]);
});

test('the picked value is stored on the step that asked, which keeps the focus', () => {
	const asked = step('open_url');
	const page = open([asked]);
	ask(page);
	page.window.onParameterPicked({ target: 'open_url', value: 'https://b' });
	assert.equal(asked.parameter, 'https://b');
	assert.equal(page.document.focusedId, 'f-1-parameter-choose');
	ask(page);
	page.window.onParameterPicked({ target: 'open_url', value: '' });
	assert.equal(Object.hasOwn(asked, 'parameter'), false, 'no value is no parameter');
});

test('an answer nobody waits for, or for another action, changes nothing', () => {
	const asked = step('open_url');
	const page = open([asked]);
	page.window.onParameterPicked({ target: 'open_url', value: 'early' });
	assert.equal(asked.parameter, undefined);
	ask(page);
	page.window.onParameterPicked({ target: 'run_command', value: 'other' });
	assert.equal(asked.parameter, undefined);
	page.window.onParameterPicked({ target: 'open_url', value: 'late' });
	assert.equal(asked.parameter, undefined, 'one question takes one answer');
	ask(page);
	asked.action = 'run_command';
	page.window.onParameterPicked({ target: 'open_url', value: 'stale' });
	assert.equal(asked.parameter, undefined);
});

test('a picked command of an imported workflow is its approval, another value is not', () => {
	const banner = (action, value) => {
		// A shell step still waits for approval, so the banner has a reason to show.
		const waiting = { kind: 'shell', command: 'true' };
		const page = open([step(action), waiting], { origin: 'import' });
		ask(page);
		page.window.onParameterPicked({ target: action, value });
		return page.byId('import-banner').hidden;
	};
	assert.equal(banner('run_command', '{"command":"ls"}'), true);
	assert.equal(banner('open_url', 'https://a'), false);
});

test('an answer for a step deleted meanwhile approves nothing', () => {
	const asked = step('run_command');
	const page = open([asked, { kind: 'shell', command: 'rm' }], { origin: 'import' });
	ask(page);
	page.click(page.document.querySelectorAll('.btn-remove')[0]);
	page.window.onParameterPicked({ target: 'run_command', value: '{"command":"ls"}' });
	assert.equal(asked.parameter, undefined);
	assert.equal(page.byId('import-banner').hidden, false, 'the other command still waits');
});

test('an answer for a step moved up meanwhile is still stored on it', () => {
	const asked = step('open_url');
	const page = open([{ kind: 'shell', command: 'true' }, asked]);
	page.click('f-2-parameter-choose');
	page.click(page.document.querySelectorAll('.btn-remove')[0]);
	page.window.onParameterPicked({ target: 'open_url', value: 'https://b' });
	assert.equal(asked.parameter, 'https://b');
	assert.equal(page.document.getElementById('f-2-parameter-choose'), null);
	assert.ok(page.byId('f-1-parameter-choose'), 'the step is drawn at its new place');
});

test('a step may run every workflow but its own', () => {
	const page = open([step(CATALOGUE.workflow_action)], {}, [
		workflow([], { id: 'wf_b', name: 'Beta' })
	]);
	const values = page
		.byId('f-1-parameter')
		.querySelectorAll('option')
		.map((option) => option.value);
	assert.deepEqual(values, ['', 'wf_b']);
});

test('a step still missing its value is selected, named and not saved', () => {
	const page = open([step('select_all')], {}, [
		workflow([step('select_all'), step('open_url')], { id: 'wf_b', name: 'Beta' })
	]);
	page.take();
	page.click('btn-save');
	assert.deepEqual(plain(page.take()), []);
	assert.deepEqual(page.status(), ['<editor.value_missing 2>', true]);
	assert.equal(page.byId('input-name').value, 'Beta');
});

test('every value given, the file is saved', () => {
	const page = open([step('open_url', { parameter: 'https://a' }), step('select_all')]);
	page.take();
	page.click('btn-save');
	assert.equal(page.take()[0].action, 'save');
});

test('an action of another system stays listed and stored', () => {
	const other = step('elsewhere_only');
	const page = open([other]);
	const select = page.byId('f-1-action');
	assert.equal(select.value, 'elsewhere_only');
	const values = select.querySelectorAll('option').map((option) => option.value);
	assert.deepEqual(values, ['elsewhere_only', ...ACTIONS.map((action) => action.id)]);
	assert.equal(page.byId('f-1-action').querySelectorAll('option')[0].textContent, 'elsewhere_only');
});

test('changing the action drops the value of the former one', () => {
	const changed = step('open_url', { parameter: 'https://a' });
	const page = open([changed]);
	page.change('f-1-action', 'run_command');
	assert.equal(changed.action, 'run_command');
	assert.equal(Object.hasOwn(changed, 'parameter'), false);
	assert.equal(page.document.focusedId, 'f-1-action');
});
