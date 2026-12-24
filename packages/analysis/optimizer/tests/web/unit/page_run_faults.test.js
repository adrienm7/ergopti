// packages/analysis/optimizer/tests/web/unit/page_run_faults.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Run Faults Tests
 * DESCRIPTION:
 * What used to leave a run stuck, misread or misreported: a refusal of the
 * engine that quotes a fraction, a library scan that cannot start, a worker
 * that cannot be ended, a budget edited meanwhile, an emptied limit, and the
 * metrics of the run before.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change } = require('../support/optimizer_page.js');
const { launch, open, run, status } = require('../support/search_launch.js');

test('a text on which QWERTY costs nothing is refused in words, with a way to try again', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), 'chat '.repeat(50));
	await run(page);
	assert.equal(status(page).error, true);
	assert.match(status(page).text, /^layout_analysis\.error\.mark_reference_cost\|cost=-\d+\.\d\d$/);
	assert.deepEqual(launch(page).shown, ['lo-retry']);
});
