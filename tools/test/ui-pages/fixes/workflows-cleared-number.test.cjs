// tools/test/ui-pages/fixes/workflows-cleared-number.test.cjs

/**
 * ==============================================================================
 * MODULE: Cleared Number of a Workflow Step
 * DESCRIPTION:
 * Emptying a required number field stores nothing, so Save refuses the step,
 * instead of storing 0 behind a box that looks empty
 * (workflow-cleared-number).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage, workflow } = require('../support/mutation-user-workflows-page.cjs');

test('a cleared wait duration is not saved as 0', () => {
	const step = { kind: 'wait', duration_ms: 500 };
	const page = openPage([workflow([step])]);
	page.take();
	page.change('f-1-duration_ms', '');
	assert.equal(Object.hasOwn(step, 'duration_ms'), false, 'no number is stored');
	page.click('btn-save');
	assert.deepEqual(
		page.take().filter((message) => message.action === 'save'),
		[],
		'the workflow with an empty number is refused'
	);
});

test('a typed 0 is still stored where the step allows it', () => {
	const step = { kind: 'wait', duration_ms: 500 };
	const page = openPage([workflow([step])]);
	page.change('f-1-duration_ms', '0');
	assert.equal(step.duration_ms, 0);
});
