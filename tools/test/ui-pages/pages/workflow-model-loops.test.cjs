// tools/test/ui-pages/pages/workflow-model-loops.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflows That Run Each Other, and Menu Rows
 * DESCRIPTION:
 * A file is refused at the first step that starts a chain of workflows coming
 * back to its own, at any depth; a chain that ends is accepted. A menu row is
 * named with or without an argument after « @ ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	TIMINGS,
	VOCABULARY,
	loadModel,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const Model = loadModel();
const CONTEXT = { vocabulary: VOCABULARY, timings: TIMINGS };
const RUN = CATALOGUE.workflow_action;

const call = (id) => ({ kind: 'run_action', action: RUN, parameter: id });
const inside = (steps, otherwise) => ({
	kind: 'if',
	condition: { type: 'app_front', app: 'x' },
	then: steps,
	else: otherwise
});
const again = (steps) => ({ kind: 'repeat', count: 2, steps });

/** The refusal of a file of these « id: steps » workflows, or null. */
function refusal(steps) {
	const workflows = Object.entries(steps).map(([id, list]) => workflow(list, { id }));
	const answer = plain(Model.validateFile({ schema_version: 1, workflows }, CATALOGUE, CONTEXT));
	return answer.ok ? null : `${answer.reason} ${answer.path}`;
}

test('a chain of workflows that ends is accepted', () => {
	assert.equal(
		refusal({ wf_a: [call('wf_b'), call('wf_c')], wf_b: [call('wf_c')], wf_c: [] }),
		null
	);
	assert.equal(refusal({ wf_a: [call('wf_gone')] }), null, 'a workflow the file does not hold');
	assert.equal(refusal({ wf_a: [{ kind: 'run_action', action: RUN }] }), null, 'no workflow yet');
});

test('a workflow that runs itself is refused at its step', () => {
	assert.equal(refusal({ wf_a: [call('wf_a')] }), 'workflow_loop /workflows/0/steps/0/parameter');
});

test('a longer circle is refused at the first step that closes it', () => {
	assert.equal(
		refusal({ wf_a: [call('wf_x'), call('wf_b')], wf_b: [call('wf_c')], wf_c: [call('wf_a')] }),
		'workflow_loop /workflows/0/steps/1/parameter'
	);
	assert.equal(
		refusal({ wf_a: [call('wf_b')], wf_b: [call('wf_c')], wf_c: [call('wf_b')] }),
		'workflow_loop /workflows/1/steps/0/parameter',
		'the workflow that only leads into the circle is not the one refused'
	);
});

test('a call inside a branch counts as any other', () => {
	for (const [steps, path] of [
		[[inside([call('wf_a')], [])], 'then/0'],
		[[inside([], [call('wf_a')])], 'else/0'],
		[[again([call('wf_a')])], 'steps/0']
	])
		assert.equal(refusal({ wf_a: steps }), `workflow_loop /workflows/0/steps/0/${path}/parameter`);
});

test('only the action that runs a workflow makes a call', () => {
	const other = { kind: 'run_action', action: 'run_command', parameter: 'wf_a' };
	assert.equal(refusal({ wf_a: [other] }), null);
});

test('a menu row takes an argument of words and path marks, never an empty one', () => {
	const row = (item) => refusal({ wf_a: [{ kind: 'menu_command', item }] });
	for (const item of ['m/x', 'm/x.y@a', 'm/x@a_B9.%/-', 'm/x@ab'])
		assert.equal(row(item), null, item);
	for (const item of ['m/x@', 'm/x@!', 'm/x@a b', 'm/x@a!'])
		assert.equal(row(item), 'bad_menu_item /workflows/0/steps/0/item', item);
});

test('the value of a run action has its own bound, above the one of other texts', () => {
	const { text_bytes, parameter_bytes } = CATALOGUE.limits;
	const holding = (bytes) => ({
		wf_a: [{ kind: 'run_action', action: 'cmd', parameter: 'x'.repeat(bytes) }]
	});
	assert.ok(parameter_bytes > text_bytes, 'the two bounds differ');
	assert.equal(refusal(holding(text_bytes + 1)), null);
	assert.equal(refusal(holding(parameter_bytes)), null);
	assert.equal(refusal(holding(parameter_bytes + 1)), 'too_long /workflows/0/steps/0/parameter');
});
