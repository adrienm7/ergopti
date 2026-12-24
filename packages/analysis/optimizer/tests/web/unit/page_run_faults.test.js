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
const { startRun, traded } = require('../support/answered_run.js');
const { change, openPage, said } = require('../support/optimizer_page.js');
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

test('a library scan that cannot start says so, and the result stays', async () => {
	const page = open({ threads: 2 });
	await startRun(page);
	page.window.Worker.prototype.postMessage = () => {
		throw new Error('the request cannot be sent');
	};
	page.done(110);
	assert.equal(
		page.$('lo-library-status').textContent,
		said('layout_optimizer.library.failed', { message: said('common.reason.unexpected') })
	);
	assert.equal(page.$('lo-library-progress').hidden, true);
	assert.equal(page.$('lo-score-best').textContent, '110.00');
	assert.deepEqual(launch(page).shown, ['lo-run']);
});

test('a worker that cannot be ended does not take the result away', async () => {
	const page = open({ threads: 2 });
	const [worker] = await startRun(page);
	worker.terminate = () => {
		throw new Error('already gone');
	};
	page.done(110);
	assert.match(status(page).text, /^layout_optimizer\.status\.done\|/);
	assert.equal(page.$('lo-open-editor').disabled, false);
});

test('the bar follows the seconds the run was given, not the field edited since', async () => {
	const page = open({ threads: 2 });
	await startRun(page, { 'lo-seconds': '30' });
	await page.clock.advance(3000);
	change(page.$('lo-seconds'), '3');
	page.report(100, 1);
	assert.equal(page.$('lo-progress').value, 0.1);
});

test('an emptied limit of changes, or seed, takes its default', async () => {
	const page = open();
	change(page.$('lo-change-limit'), true);
	change(page.$('lo-change-max'), '');
	change(page.$('lo-seed'), '');
	await run(page);
	const { options, seed } = page.workers[0].sent[0].request;
	assert.deepEqual([options.maxChanges, seed], [6, 1]);
	assert.deepEqual([page.$('lo-change-max').value, page.$('lo-seed').value], ['6', '1']);
});

test('a run begun right after another shows its own metrics from the start', async () => {
	const page = openPage({ workers: true, threads: 2 });
	await startRun(page);
	const metrics = () => page.$('lo-metrics').textContent;
	const start = metrics();
	page.done(110, { layout: traded(page.start, ['KeyF', 'KeyP'], ['KeyJ', 'KeyA']) });
	assert.notEqual(metrics(), start);
	page.$('lo-run').click();
	await page.clock.advance(0);
	assert.equal(metrics(), start);
});
