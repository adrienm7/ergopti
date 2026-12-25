// packages/analysis/optimizer/tests/web/unit/page_run_start.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page, Start of a Run
 * DESCRIPTION:
 * What a click on « Optimize » checks, reads and posts, on the real page: the
 * one button of the search and its focus, the line under it, the corpus of
 * each source, the request each worker gets and the split of the restarts. The
 * refusals, the shortcuts and the page's own runner are in
 * page_run_start_paths.test.js, so each file stays fast.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, plain, said, settle } = require('./support/optimizer_page.js');
const {
	FAILED,
	IDLE,
	RUNNING,
	corporaFrom,
	launch,
	open,
	run,
	status
} = require('./support/search_launch.js');
const { storedKeys } = require('./support/stored_keys.js');

const WORKER_URL = 'http://studio.test/ui/layout_optimizer/optimizer_worker.js';
const READY = (seconds) => said('layout_optimizer.status.ready', { seconds });
const LOADING = said('layout_optimizer.status.loading');

const request = (page, i = 0) => page.workers[i].sent[0].request;
const layoutOf = (page, id) => page.E.libraryLayouts().find((layout) => layout.id === id);

// ==========================================
// ======= 1/ The button and its line =======
// ==========================================

test('the focus follows the button from Optimize to Stop', async () => {
	const page = open();
	page.$('lo-run').focus();
	await run(page);
	assert.deepEqual(launch(page), { ...RUNNING, focus: 'lo-stop' });
});

test('a run leaves the focus the reader put elsewhere', async () => {
	const page = open();
	page.$('lo-corpus').focus();
	await run(page);
	assert.deepEqual(launch(page), { ...RUNNING, focus: 'lo-corpus' });
});

test('before a run, the line says the seconds asked, or the default ones', () => {
	const page = open();
	assert.deepEqual(status(page), { text: READY('30'), error: false });
	change(page.$('lo-seconds'), '45');
	assert.equal(status(page).text, READY('45'));
	change(page.$('lo-seconds'), '');
	assert.equal(status(page).text, READY('30'));
});

test('a layout handed by the editor stays said until the run speaks', async () => {
	const page = open();
	const handed = said('layout_optimizer.start.handed', { name: 'Mine' });
	const mine = { ...plain(layoutOf(page, 'qwerty')), id: 'editor_1', name: 'Mine' };
	page.api.setStart('editor_1');
	page.window.LAYOUT_ANALYSIS_FILES.publishEditorLayouts([mine]);
	assert.deepEqual(status(page), { text: handed, error: false });
	change(page.$('lo-seconds'), '45');
	assert.equal(status(page).text, handed, 'the seconds do not replace it');

	page.$('lo-run').click();
	assert.equal(status(page).text, LOADING);
	assert.equal(page.root.querySelector('.lo-launch').classList.contains('is-ready'), false);
	change(page.$('lo-seconds'), '50');
	page.document.dispatchEvent({ type: 'i18n:applied' });
	assert.equal(status(page).text, LOADING, 'neither the seconds nor a language replace a run');
	await page.clock.advance(0);
	assert.equal(request(page).start.id, 'editor_1');
});

// ========================================
// ======= 2/ What a run posts ============
// ========================================

test('two workers get the whole request, one restart each', async () => {
	const page = open();
	await run(page);
	assert.deepEqual(
		page.workers.map((worker) => worker.url),
		[WORKER_URL, WORKER_URL]
	);
	const expected = {
		start: plain(layoutOf(page, 'azerty')),
		options: {
			pinnedCodes: [],
			qwertyPins: [],
			qwertyShortcuts: [],
			zones: {},
			moveDigits: false,
			digitsOutsideNumberRow: false,
			lettersOnNumberRow: false,
			movePunctuation: false,
			moveSymbols: false,
			altgr: false,
			deadKeyLayer: false,
			maxChanges: null,
			thumbKeys: null
		},
		tables: plain(page.E.ngramsFromText(TEXT)),
		analysis: plain({
			...page.window.LAYOUT_ANALYSIS_SCORE_SETTINGS.analysisOptions('iso'),
			keyboard: 'iso',
			format: page.E.defaultKeyboardFormat()
		}),
		share: 1,
		seed: 1,
		restarts: 1,
		firstRestart: 0,
		iterations: 4000,
		method: 'late_acceptance',
		startMode: 'layout',
		timeBudgetMs: 30000,
		identity: {
			id: 'azerty_optimized',
			name: said('layout_optimizer.result.name', { name: 'AZERTY (FR)' })
		},
		changeWeight: 0
	};
	assert.deepEqual(page.workers[0].sent, [{ type: 'start', request: expected }]);
	assert.deepEqual(page.workers[1].sent, [
		{ type: 'start', request: { ...expected, firstRestart: 1 } }
	]);
	assert.deepEqual(page.logs.error, []);
});

test('the reader’s own settings are the ones posted', async () => {
	const page = open();
	change(page.$('lo-start'), 'qwerty');
	change(page.$('lo-start-mode-random'), true);
	change(page.$('lo-seconds'), '12');
	change(page.$('lo-iterations'), '250');
	change(page.$('lo-restarts'), '5');
	change(page.$('lo-seed'), '42');
	change(page.$('lo-accuracy'), 'fast');
	change(page.$('lo-method'), 'tabu');
	change(page.$('lo-change-weight'), '0.5');
	await run(page);
	const asked = page.workers.map((worker) => {
		const { start, share, seed, restarts, firstRestart, iterations, method, ...rest } =
			worker.sent[0].request;
		const { startMode, timeBudgetMs, changeWeight, identity } = rest;
		return {
			...{ start: start.id, share, seed, restarts, firstRestart, iterations, method },
			...{ startMode, timeBudgetMs, changeWeight, id: identity.id }
		};
	});
	const common = {
		start: 'qwerty',
		share: 0.99,
		seed: 42,
		iterations: 250,
		method: 'tabu',
		startMode: 'random',
		timeBudgetMs: 12000,
		changeWeight: 0.5,
		id: 'qwerty_optimized'
	};
	assert.deepEqual(asked, [
		{ ...common, restarts: 3, firstRestart: 0 },
		{ ...common, restarts: 2, firstRestart: 3 }
	]);
});

/** Each worker's share of the restarts, as [first, count]. */
const shares = (page) =>
	page.workers.map(({ sent }) => [sent[0].request.firstRestart, sent[0].request.restarts]);

test('the restarts that do not divide go to the first workers, in order', async () => {
	const page = open({ threads: 5 });
	change(page.$('lo-restarts'), '10');
	await run(page);
	assert.deepEqual(shares(page), [
		[0, 3],
		[3, 3],
		[6, 2],
		[8, 2]
	]);
});

test('a machine with many threads gets eight workers, fewer restarts fewer workers', async () => {
	const many = open({ threads: 33 });
	change(many.$('lo-restarts'), '64');
	await run(many);
	assert.deepEqual(
		shares(many),
		[0, 8, 16, 24, 32, 40, 48, 56].map((first) => [first, 8])
	);
	const few = open({ threads: 33 });
	change(few.$('lo-restarts'), '3');
	await run(few);
	assert.deepEqual(shares(few), [
		[0, 1],
		[1, 1],
		[2, 1]
	]);
});

test('a number out of its bounds is replaced by the default, in its field too', async () => {
	const fields = ['lo-seconds', 'lo-iterations', 'lo-restarts', 'lo-seed'];
	const after = async (values) => {
		const page = open();
		fields.forEach((id, i) => change(page.$(id), values[i]));
		await run(page);
		const { timeBudgetMs, iterations, seed } = request(page);
		const restarts = shares(page).reduce((sum, [, count]) => sum + count, 0);
		return {
			fields: fields.map((id) => page.$(id).value),
			posted: [timeBudgetMs / 1000, iterations, restarts, seed]
		};
	};
	const defaults = { fields: ['30', '4000', '2', '1'], posted: [30, 4000, 2, 1] };
	assert.deepEqual(await after(['3601', '9', '65', '4294967296']), defaults);
	assert.deepEqual(await after(['3600', '1000000', '64', '4294967295']), {
		fields: ['3600', '1000000', '64', '4294967295'],
		posted: [3600, 1000000, 64, 4294967295]
	});
});

test('a run opens the result on the start layout, its buttons waiting for the end', async () => {
	const page = open();
	await run(page);
	assert.equal(page.$('lo-view_result').hidden, false);
	assert.equal(page.$('lo-result').hidden, false);
	assert.equal(page.$('lo-open-editor').disabled, true);
	assert.equal(page.$('lo-open-comparer').disabled, true);
	assert.equal(page.$('lo-get-download').disabled, true);
	assert.equal(page.$('lo-result-method').textContent, '');
	assert.equal(page.$('lo-score-best').textContent, page.$('lo-score-start').textContent);
	assert.equal(
		page.$('lo-changed').textContent,
		said('layout_optimizer.result.changed', { count: 0 })
	);
	assert.equal(page.$('lo-tradeoff-list').textContent, said('layout_optimizer.tradeoff.none'));
	assert.equal(page.$('lo-chart-summary').textContent, said('layout_optimizer.chart.waiting'));
});

// ========================================
// ======= 3/ The corpus of a run =========
// ========================================

test('the built-in text chosen is the one posted, whatever the host adds', async () => {
	const own = { chars: { a: 3 }, bigrams: { aa: 2 }, trigrams: { aaa: 1 } };
	const mine = { chars: { b: 3 }, bigrams: { bb: 2 }, trigrams: { bbb: 1 } };
	const page = open({
		before(window) {
			window.LAYOUT_ANALYSIS_CORPORA.fr_nemolivier = own;
		}
	});
	page.api.setCorpus({ id: 'my_typing', title: 'My typing', tables: mine });
	change(page.$('lo-corpus'), 'fr_nemolivier');
	await run(page);
	assert.deepEqual(request(page).tables, own);

	const hosted = open();
	hosted.api.setCorpus({ id: 'my_typing', title: 'My typing', tables: mine, default: true });
	await run(hosted);
	assert.deepEqual(request(hosted).tables, mine);
});

test('a text typed just now is read before the run, not after its pause', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	const text = 'portez ce vieux whisky au juge blond qui fume. '.repeat(6);
	change(page.$('lo-text'), text);
	await run(page);
	assert.deepEqual(request(page).tables, plain(page.E.ngramsFromText(text.trim())));
	const { text: key } = await storedKeys();
	assert.deepEqual(page.local.json(key), { text: text.trim() });
});

test('a run on a built-in text leaves the reader’s unfinished text alone', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), TEXT);
	change(page.$('lo-corpus'), 'fr_swann');
	await run(page);
	assert.deepEqual(launch(page), RUNNING);
	assert.equal(page.$('lo-text-status').textContent, '');
	const { text: key } = await storedKeys();
	assert.equal(page.local.json(key), null);
});

test('no text given is asked for, with nothing to try again', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	await run(page);
	const missing = said('layout_optimizer.error.text_missing');
	assert.deepEqual(status(page), { text: missing, error: true });
	assert.deepEqual(launch(page), IDLE);
	assert.deepEqual([page.workers.length, page.logs.error.length], [0, 0]);

	change(page.$('lo-text'), TEXT);
	await run(page);
	assert.deepEqual(launch(page), RUNNING, 'the text given, the same button searches');
	assert.deepEqual(status(page), { text: LOADING, error: false });
});

test('the start’s score waits for a text, and the console says why', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	await page.clock.advance(1000);
	assert.deepEqual(page.logs.warn, [
		['[layout_optimizer] the start layout has no score yet:', 'no text']
	]);
});

test('while its text loads, a second click asks for nothing more', async () => {
	const asked = [];
	const page = open({
		before: corporaFrom((id) => {
			asked.push(id);
			return new Promise(() => {});
		})
	});
	page.$('lo-run').click();
	await settle();
	page.$('lo-run').click();
	await settle();
	assert.deepEqual(asked, ['fr_swann']);
	assert.deepEqual(status(page), { text: LOADING, error: false });
	assert.deepEqual(launch(page), RUNNING);
	assert.equal(page.workers.length, 0);
});

test('a text that never comes can be stopped, and another searched', async () => {
	const loads = [];
	const page = open({
		before: corporaFrom(
			(id, give) => new Promise((resolve, reject) => loads.push({ give, resolve, reject }))
		)
	});
	page.$('lo-run').focus();
	page.$('lo-run').click();
	assert.deepEqual(launch(page), { ...RUNNING, focus: 'lo-stop' });
	page.$('lo-stop').click();
	assert.deepEqual(launch(page), { ...IDLE, focus: 'lo-run' });
	assert.deepEqual(status(page), { text: READY('30'), error: false });
	change(page.$('lo-seconds'), '45');
	assert.equal(status(page).text, READY('45'));

	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), TEXT);
	await run(page);
	assert.equal(page.workers.length, 2);
	assert.equal(request(page).start.id, 'azerty');
	const during = [launch(page), status(page)];
	// The text given up arrives, or fails, during the other search.
	loads[0].give();
	loads[0].resolve();
	await settle();
	assert.equal(page.workers.length, 2);
	assert.deepEqual([launch(page), status(page)], during);
});

test('a text given up that fails late says nothing and stops nothing', async () => {
	const loads = [];
	const page = open({
		before: corporaFrom(
			(id, give) => new Promise((resolve, reject) => loads.push({ give, resolve, reject }))
		)
	});
	page.$('lo-run').click();
	page.$('lo-stop').click();
	page.$('lo-run').click();
	loads[0].reject(Object.assign(new Error('late'), { code: 'text_missing' }));
	await settle();
	assert.deepEqual(status(page), { text: LOADING, error: false });
	assert.deepEqual(launch(page), RUNNING, 'the second launch still loads');
	assert.deepEqual(page.logs.error, []);
	page.$('lo-run').click();
	assert.equal(loads.length, 2, 'and is still the only one');
	loads[1].give();
	loads[1].resolve();
	await settle();
	assert.equal(page.workers.length, 2);
});

test('a text the page has read is not asked for again', async () => {
	const asked = [];
	const page = open({
		before: corporaFrom(async (id, give) => {
			asked.push(id);
			give();
		})
	});
	page.$('lo-run').click();
	await settle();
	page.window.LAYOUT_ANALYSIS_CORPORA = {};
	page.workers[0].onerror({ message: 'gone', preventDefault() {} });
	page.$('lo-retry').click();
	await settle();
	assert.deepEqual(asked, ['fr_swann']);
	assert.deepEqual(launch(page), RUNNING);
});

test('a text that fails to load is said with Try again, which searches', async () => {
	let fails = true;
	const page = open({
		before: corporaFrom(async (id, give) => {
			if (fails) throw new Error('disk');
			give();
		})
	});
	page.$('lo-run').focus();
	page.$('lo-run').click();
	await settle();
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.stage.corpus', { message: 'disk' }),
		error: true
	});
	assert.deepEqual(launch(page), { ...FAILED, focus: 'lo-retry' });
	const [[words, error]] = page.logs.error;
	assert.equal(words, '[layout_optimizer] the run failed at its corpus stage:');
	assert.equal(error.message, 'disk');

	fails = false;
	page.$('lo-retry').click();
	assert.deepEqual(launch(page), { ...RUNNING, focus: 'lo-stop' }, 'Stop while it loads');
	assert.deepEqual(status(page), { text: LOADING, error: false });
	await settle();
	assert.deepEqual(launch(page), { ...RUNNING, focus: 'lo-stop' });
	assert.equal(page.workers.length, 2);
});

test('a failure that is no error object is said as it is', async () => {
	const failing = async (thrown) => {
		const page = open({
			before: corporaFrom(() => Promise.reject(thrown))
		});
		page.$('lo-run').click();
		await settle();
		return status(page).text;
	};
	const stage = (message) => said('layout_optimizer.error.stage.corpus', { message });
	assert.equal(await failing('offline'), stage('offline'));
	assert.equal(await failing(new Error('')), stage('Error'));
});
