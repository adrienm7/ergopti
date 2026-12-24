// packages/analysis/optimizer/tests/web/unit/page_library_scan.test.js

/**
 * ==============================================================================
 * MODULE: Library Scan Tests
 * DESCRIPTION:
 * Holds what the page does once a run ends: it asks a second worker to score
 * the library, says how far it is, shows the comparison or why it failed, and
 * opens a compared layout in « Comparer » or « Éditer ». The test answers for
 * both workers.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const word = (key, values) => said(`layout_optimizer.library.${key}`, values);
const failed = () => word('failed', { message: said('common.reason.unexpected') });

// One page for the file: opening it takes most of a test's time, and each test
// starts its own run, which drops what the one before left.
const handed = [];
const page = openPage({
	workers: true,
	host: {
		openComparer: (layout) => handed.push(['comparer', plain(layout)]),
		openEditor: (layout) => handed.push(['editor', plain(layout)])
	}
});
// One search worker per run.
change(page.$('lo-restarts'), '1');

/** Starts a run and ends its search; returns the search and the library workers. */
async function finishRun() {
	page.$('lo-run').click();
	await page.clock.advance(1);
	const search = page.workers.at(-1);
	const { request } = search.sent[0];
	search.onmessage({
		data: {
			type: 'done',
			result: {
				method: request.method,
				layout: request.start,
				score: -10,
				engineScore: -10,
				evaluations: 7,
				change: { share: 0, count: 0, units: [] }
			}
		}
	});
	return { search, library: page.workers.at(-1) };
}

const answer = (worker, data) => worker.onmessage({ data });
const status = () => [
	page.$('lo-library-status').textContent,
	page.$('lo-library-status').classList.contains('lo-error')
];
const shown = (node) => !node.hidden;

/** Library entries as the worker sends them, on QWERTY's total of -100. */
const entries = (...ids) =>
	ids.map((id, i) => ({
		id,
		name: id,
		score: -90 - i,
		mark: 110 - i,
		reference: -100,
		incomplete: false,
		similarity: {
			weighted: { sameKey: 50 - i, sameFingerRow: 60 },
			unweighted: { sameKey: 40 }
		}
	}));

/** The answer's title on the « others » tab. */
function othersTitle() {
	page.root.querySelector('[data-view="others"]').click();
	return page.$('lo-answer-title').textContent;
}

test('a run that ends has the library scored on its corpus and settings', async () => {
	const { search, library } = await finishRun();
	const { request } = search.sent[0];

	assert.notEqual(library, search);
	assert.deepEqual(library.sent, [
		{
			type: 'library',
			request: { layout: request.start, tables: request.tables, analysis: request.analysis }
		}
	]);
	assert.equal(shown(page.$('lo-library')), true);
	assert.equal(shown(page.$('lo-library-progress')), true);
	assert.equal(page.$('lo-library-progress').value, 0);
	assert.deepEqual(status(), [word('starting'), false]);
	assert.equal(library.ended, 0);
});

test('the scan says how many layouts are scored', async () => {
	const { library } = await finishRun();

	answer(library, { type: 'library_progress', done: 1200, total: 4800 });

	assert.equal(page.$('lo-library-progress').value, 0.25);
	assert.deepEqual(status(), [word('scoring', { done: '1,200', total: '4,800' }), false]);
});

test('the end of the scan shows the comparison and lets its worker go', async () => {
	const { library } = await finishRun();
	assert.equal(othersTitle(), said('layout_optimizer.answer.none'));

	answer(library, { type: 'library_done', entries: entries('qwerty', 'bepo', 'ergol') });

	assert.equal(library.ended, 1);
	assert.equal(shown(page.$('lo-library-progress')), false);
	assert.deepEqual(status(), [word('done', { total: '3' }), false]);
	const body = page.$('lo-library-body');
	assert.deepEqual(
		body.querySelectorAll('.lo-library-item').map((item) => item.dataset.layout),
		['qwerty', 'bepo', 'ergol']
	);
	// The answer block is redrawn with the verdict's sentence, without a click.
	const [verdict] = /existing_better|small_gap|optimized_ahead/.exec(
		body.querySelector('.lo-library-verdict').className
	);
	assert.equal(
		page.$('lo-answer-title').textContent,
		said(`layout_optimizer.answer.library.${verdict}`, { name: 'qwerty' })
	);
});

test('the card lists at most five alike layouts', async () => {
	const { library } = await finishRun();

	answer(library, {
		type: 'library_done',
		entries: entries('qwerty', 'bepo', 'ergol', 'azerty', 'colemak', 'other')
	});

	assert.equal(page.$('lo-library-body').querySelectorAll('.lo-library-item').length, 5);
});

test('the comparison buttons hand the library layout to the host', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'library_done', entries: entries('bepo') });
	const bepo = plain(page.E.libraryLayouts().find((layout) => layout.id === 'bepo'));
	const [comparer, editor] = page.$('lo-library-body').querySelectorAll('button');
	handed.length = 0;

	comparer.click();
	editor.click();

	assert.deepEqual(handed, [
		['comparer', bepo],
		['editor', bepo]
	]);
});

test('a compared layout the library does not have is refused', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'library_done', entries: entries('gone') });
	const [comparer] = page.$('lo-library-body').querySelectorAll('button');

	handed.length = 0;

	assert.throws(() => comparer.click(), /no library layout gone/);
	assert.deepEqual(handed, []);
});

/** Checks a scan failed: said in words, the worker let go, the run's result kept. */
function assertFailed(library, detail) {
	assert.deepEqual(status(), [failed(), true]);
	assert.equal(shown(page.$('lo-library-progress')), false);
	assert.equal(shown(page.$('lo-library')), true);
	assert.equal(shown(page.$('lo-result')), true);
	assert.equal(library.ended, 1);
	const [first, second] = page.logs.error.slice(-2);
	assert.equal(first[0], '[layout_optimizer] the library comparison failed:');
	assert.match(first[1].message, detail);
	assert.deepEqual(second, [first[1]]);
}

test("the worker's error is said in words and logged with its detail", async () => {
	const { library } = await finishRun();

	answer(library, { type: 'error', code: 'worker', message: 'script not found' });

	assertFailed(library, /^script not found$/);
});

test('an error with no message is logged by its code', async () => {
	const { library } = await finishRun();

	answer(library, { type: 'error', code: 'mark_reference_cost', message: '' });

	assertFailed(library, /^mark_reference_cost$/);
});

test('a message the page does not know fails the comparison', async () => {
	const { library } = await finishRun();

	answer(library, { type: 'library_half' });

	assertFailed(library, /unknown library message library_half/);
});

test('a comparison that cannot be summed up is said to have failed', async () => {
	const { library } = await finishRun();

	answer(library, { type: 'library_done', entries: [] });

	assertFailed(library, /no library layout to compare with/);
});

test('a message after the scan failed or ended is ignored', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'error', message: 'broken' });

	answer(library, { type: 'library_progress', done: 1, total: 2 });

	assert.deepEqual(status(), [failed(), true]);
	assert.equal(library.ended, 1);
});

test('the next run drops the comparison and stops the scan under way', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'library_progress', done: 1, total: 2 });
	answer(library, { type: 'library_half' });
	const second = await finishRun();
	answer(second.library, { type: 'library_done', entries: entries('qwerty') });
	assert.notEqual(othersTitle(), said('layout_optimizer.answer.none'));

	page.$('lo-run').click();
	await page.clock.advance(1);

	assert.equal(shown(page.$('lo-library')), false);
	assert.equal(page.$('lo-library-body').childNodes.length, 0);
	assert.equal(othersTitle(), said('layout_optimizer.answer.none'));
});

test('a scan still running is stopped by the next run, and its late answers ignored', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'library_progress', done: 1, total: 2 });

	const second = await finishRun();

	assert.equal(library.ended, 1);
	assert.equal(page.$('lo-library-progress').value, 0);
	answer(library, { type: 'library_done', entries: entries('qwerty') });
	assert.deepEqual(status(), [word('starting'), false]);
	assert.equal(page.$('lo-library-body').childNodes.length, 0);
	assert.equal(second.library.ended, 0);
});

test('a new scan after a failed one starts over, with no error left', async () => {
	const { library } = await finishRun();
	answer(library, { type: 'error', message: 'broken' });

	await finishRun();

	assert.deepEqual(status(), [word('starting'), false]);
	assert.equal(shown(page.$('lo-library-progress')), true);
});
