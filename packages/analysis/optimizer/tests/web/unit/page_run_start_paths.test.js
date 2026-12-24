// packages/analysis/optimizer/tests/web/unit/page_run_start_paths.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page, the Other Ways a Run Starts
 * DESCRIPTION:
 * What a click on « Optimize » gives, on the real page, when the corpus is
 * typed with the Ergopti+ shortcuts, when the constraints, the settings or a
 * worker refuse, when a stage fails, and when no worker starts and the page
 * searches by itself. The usual start is in page_run_start.test.js.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, openPage, plain, said, settle } = require('../support/optimizer_page.js');

const STORAGE_KEY = 'ergopti.layout_optimizer.v1';
const LAUNCH = ['lo-run', 'lo-stop', 'lo-retry'];
const READY = (seconds) => said('layout_optimizer.status.ready', { seconds });
const LOADING = said('layout_optimizer.status.loading');

/** The page on a library of two layouts: a run needs its start and QWERTY. */
const open = (options) => openPage({ library: ['azerty', 'qwerty'], workers: true, ...options });

/** The search's button: the one shown, whether Run and Stop answer, and the focus. */
const launch = (page) => ({
	shown: LAUNCH.filter((id) => !page.$(id).hidden),
	enabled: ['lo-run', 'lo-stop'].filter((id) => !page.$(id).disabled),
	focus: page.document.activeElement.id
});
const IDLE = { shown: ['lo-run'], enabled: ['lo-run'], focus: '' };
const RUNNING = { shown: ['lo-stop'], enabled: ['lo-stop'], focus: '' };
const FAILED = { shown: ['lo-retry'], enabled: ['lo-run'], focus: '' };

/** The line under the button: its words and whether they are an error's. */
const status = (page) => ({
	text: page.$('lo-status').textContent,
	error: page.$('lo-status').classList.contains('lo-error')
});

/** Clicks « Optimize » and lets the run reach its runners. */
async function run(page) {
	page.$('lo-run').click();
	await page.clock.advance(0);
}

const layoutOf = (page, id) => page.E.libraryLayouts().find((layout) => layout.id === id);

/** A host that loads the built-in corpora itself, as the app does; `load` answers. */
const corporaFrom = (load) => (window) => {
	const kept = window.LAYOUT_ANALYSIS_CORPORA;
	window.LAYOUT_ANALYSIS_CORPORA = {};
	window.LAYOUT_ANALYSIS_HOST = {
		loadCorpus: (id) =>
			load(id, () => {
				window.LAYOUT_ANALYSIS_CORPORA[id] = kept[id];
			})
	};
};

// ============================================
// ======= 1/ Typed with the shortcuts ========
// ============================================

// 399 characters; « ch★ » types each of the 40 « chat » in three presses, not four.
const CATS = 'chat brun '.repeat(40).trim();
const CAT = { trigger: 'ch★', output: 'chat' };

/** A page whose own runner only keeps what it is asked, on the given hotstrings. */
function shortcutPage({ hotstrings, before }) {
	const requests = [];
	const page = open({
		workers: false,
		host: hotstrings && { loadHotstrings: hotstrings },
		before(window) {
			window.LAYOUT_OPTIMIZER_RUNNER.start = (asked) => {
				requests.push(plain(asked));
				return { stop() {} };
			};
			if (before) before(window);
		}
	});
	change(page.$('lo-shortcuts'), true);
	return Object.assign(page, { requests });
}

test('a text typed with the shortcuts posts the magic key on the start’s character', async () => {
	const page = shortcutPage({ hotstrings: async () => ({ sections: [], personal: [CAT] }) });
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), CATS);
	await run(page);
	assert.deepEqual(page.requests[0].tables.chars, {
		...{ c: 40, h: 40, ù: 40, ' ': 79 },
		...{ b: 40, r: 40, u: 40, n: 40 }
	});
	const shown = (id) => (page.$(id).hidden ? null : page.$(id).textContent);
	assert.equal(
		shown('lo-shortcuts-report'),
		said('layout_analysis.plus_typing.report', { replaced: 40, saved: 40, share: '10.0', undos: 0 })
	);
	assert.equal(
		shown('lo-shortcuts-magic'),
		said('layout_optimizer.plus_typing.magic_char', { char: 'ù', layout: 'AZERTY (FR)' })
	);
	assert.equal(
		page.$('lo-shortcuts-savings-list').textContent,
		said('layout_analysis.plus_typing.saving', { layout: 'AZERTY (FR)', saved: 40, share: '10.0' })
	);
});

test('a built-in text typed with the shortcuts is read from its host', async () => {
	const asked = [];
	const page = shortcutPage({
		hotstrings: async () => ({ sections: [], personal: [CAT] }),
		before(window) {
			window.LAYOUT_ANALYSIS_HOST = {
				async loadCorpusText(corpus) {
					asked.push(corpus.id);
					return CATS;
				}
			};
		}
	});
	page.api.setCorpus({
		id: 'my_typing',
		title: 'My typing',
		tables: plain(page.E.ngramsFromText(TEXT))
	});
	change(page.$('lo-corpus'), 'en_don_quixote');
	await run(page);
	assert.deepEqual(asked, ['en_don_quixote']);
	assert.equal(page.requests[0].tables.chars.ù, 40);
});

test('with no hotstring enabled, the text is typed as written', async () => {
	const page = shortcutPage({});
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), CATS);
	await run(page);
	assert.deepEqual(page.requests[0].tables, plain(page.E.ngramsFromText(CATS)));
	assert.equal(page.$('lo-shortcuts-report').textContent, said('layout_analysis.plus_typing.none'));
	assert.equal(page.$('lo-shortcuts-magic').hidden, true);
});

test('a text the shortcuts cannot type is refused beside the option and under the button', async () => {
	const page = shortcutPage({ hotstrings: async () => ({ sections: [], personal: [CAT] }) });
	page.api.setCorpus({
		id: 'my_typing',
		title: 'My typing',
		tables: plain(page.E.ngramsFromText(TEXT)),
		default: true
	});
	await run(page);
	const refusal = said('layout_analysis.plus_typing.error.corpus_already_typed');
	assert.deepEqual(status(page), { text: refusal, error: true });
	assert.equal(page.$('lo-shortcuts-report').textContent, refusal);
	assert.deepEqual(launch(page), IDLE);
	assert.deepEqual([page.requests.length, page.logs.error.length], [0, 0]);

	change(page.$('lo-shortcuts'), false);
	await run(page);
	assert.deepEqual(launch(page), RUNNING, 'the same text is searched as written');
});

test('hotstrings that stop being readable are no longer counted beside the option', async () => {
	let readable = true;
	const page = shortcutPage({
		hotstrings: async () => {
			if (!readable) throw new Error('locked');
			return { sections: [], personal: [CAT] };
		}
	});
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), CATS);
	await page.clock.advance(1000);
	readable = false;
	await run(page);
	const refusal = said('layout_analysis.plus_typing.error.hotstrings_unreadable');
	assert.deepEqual(status(page), { text: refusal, error: true });
	assert.equal(page.$('lo-shortcuts-source').hidden, true);
});

// ===========================================
// ======= 2/ Refusals and failures ==========
// ===========================================

test('a click without a start layout starts nothing', async () => {
	const page = open();
	page.$('lo-start').value = 'gone';
	await run(page);
	assert.deepEqual(status(page), { text: READY('30'), error: false });
	assert.deepEqual(launch(page), IDLE);
	assert.equal(page.workers.length, 0);
});

test('constraints that cannot hold are refused with their values, before any loading', async () => {
	const asked = [];
	const page = open({
		local: {
			[STORAGE_KEY]: JSON.stringify({ qwertyPins: ['q'], pinnedCodes: ['KeyQ'] })
		},
		before: corporaFrom(async (id) => asked.push(id))
	});
	await run(page);
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.pin_conflict', { letter: 'q' }),
		error: true
	});
	assert.deepEqual(launch(page), IDLE);
	assert.deepEqual([asked, page.workers.length, page.logs.error], [[], 0, []]);
});

test('a settings check that breaks is a failure of the start, not a refusal', async () => {
	const page = open({
		before(window) {
			window.LAYOUT_OPTIMIZER.problem = () => {
				throw new TypeError('no slots');
			};
		}
	});
	await run(page);
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.stage.start', { message: 'no slots' }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
	assert.equal(page.logs.error[0][0], '[layout_optimizer] the run failed at its start stage:');
});

/** A page whose engine throws `error` when a run measures the start. */
const failingAnalysis = (error) =>
	open({
		before(window) {
			window.LAYOUT_ANALYSIS.analyse = () => {
				throw error;
			};
		}
	});

test('settings where QWERTY costs nothing are refused in the engine’s words', async () => {
	const refusal = { code: 'mark_reference_cost', values: { cost: 0 } };
	const page = failingAnalysis(Object.assign(new Error('no index'), refusal));
	await run(page);
	assert.deepEqual(status(page), {
		text: said('layout_analysis.error.mark_reference_cost', { cost: 0 }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
	assert.equal(page.logs.error[0][0], '[layout_optimizer] the run failed at its analysis stage:');
});

test('a failure with a code no locale words names its stage', async () => {
	const page = failingAnalysis(Object.assign(new Error('odd'), { code: 'unheard_of' }));
	await run(page);
	assert.equal(
		status(page).text,
		said('layout_optimizer.error.stage.analysis', { message: 'odd' })
	);
});

test('a failure before the locale has arrived still ends the run', async () => {
	const page = failingAnalysis(new Error('odd'));
	page.window._i18n_strings = undefined;
	await run(page);
	assert.deepEqual(status(page), { text: 'layout_optimizer.error.stage.analysis', error: true });
	assert.deepEqual(launch(page), FAILED);
});

test('a worker that cannot take the request ends the run and the workers started', async () => {
	const page = open();
	const post = page.window.Worker.prototype.postMessage;
	page.window.Worker.prototype.postMessage = function (message) {
		if (page.workers.length === 2) throw new Error('not cloned');
		post.call(this, message);
	};
	await run(page);
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.stage.search', { message: 'not cloned' }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
	assert.deepEqual(
		page.workers.map((worker) => worker.ended),
		[1, 1]
	);
});

test('a failure with nothing thrown still says its stage', async () => {
	const page = open();
	page.window.Worker.prototype.postMessage = () => {
		throw null;
	};
	await run(page);
	assert.equal(status(page).text, said('layout_optimizer.error.stage.search', { message: 'null' }));
	assert.deepEqual(launch(page), FAILED);
});

test('a hidden Try again a script clicks does not start a second search', async () => {
	const page = open();
	await run(page);
	page.$('lo-retry').click();
	await page.clock.advance(0);
	assert.equal(page.workers.length, 2);
	assert.deepEqual(status(page), { text: LOADING, error: false });
});

// ===========================================
// ======= 3/ The page's own runner ==========
// ===========================================

/** Runs one short search and gives the layout « Éditer » then receives. */
async function searchHere(options) {
	const opened = [];
	const page = open({
		workers: false,
		host: { openEditor: (layout) => opened.push(plain(layout)) },
		...options
	});
	change(page.$('lo-restarts'), '1');
	change(page.$('lo-iterations'), '10');
	await run(page);
	page.$('lo-open-editor').click();
	return { page, layout: opened[0] };
}

/** The core's own answer to the search searchHere() asks. */
function searchedByCore(page) {
	const { E, O } = page;
	const start = layoutOf(page, 'azerty');
	const analysis = {
		...page.window.LAYOUT_ANALYSIS_SCORE_SETTINGS.analysisOptions('iso'),
		keyboard: 'iso',
		format: E.defaultKeyboardFormat()
	};
	return O.run(O.problem(E, start, {}), {
		objective: O.incrementalObjective(E, E.ngramsFromText(TEXT), analysis),
		seed: 1,
		restarts: 1,
		iterations: 10,
		identity: { id: 'azerty_optimized', name: 'AZERTY (FR)' }
	});
}

/** Holds a page that searched by itself to the core's layout and count. */
function assertSearched({ page, layout }) {
	const expected = searchedByCore(page);
	assert.deepEqual(layout.rows, plain(expected.layout.rows));
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.status.done', {
			evaluations: expected.evaluations,
			seconds: '0.0'
		}),
		error: false
	});
	assert.equal(
		page.$('lo-library-status').textContent,
		said('layout_optimizer.library.done', { total: 2 })
	);
	assert.deepEqual(launch(page), IDLE);
	assert.deepEqual(page.logs.error, []);
}

test('a browser without workers searches on the page', async () => {
	assertSearched(await searchHere({}));
});

test('a page whose script has no URL searches on the page', async () => {
	const found = await searchHere({
		workers: true,
		before(window) {
			// An inlined script: the browser gives its element, with no address.
			Object.defineProperty(window.document, 'currentScript', {
				get: () => ({ src: '' }),
				set() {}
			});
		}
	});
	assert.equal(found.page.workers.length, 0);
	assertSearched(found);
});

test('a page whose policy refuses workers searches on the page', async () => {
	assertSearched(
		await searchHere({
			before(window) {
				window.Worker = class {
					constructor() {
						throw new Error('blocked by the page policy');
					}
				};
			}
		})
	);
});

test('Stop ends a search on the page at its next slice', async () => {
	const page = open({ workers: false });
	page.$('lo-run').click();
	await settle();
	page.$('lo-stop').click();
	await page.clock.advance(0);
	assert.deepEqual(launch(page), IDLE);
	// Each of the two shares has scored its start, and nothing more.
	assert.equal(
		status(page).text,
		said('layout_optimizer.status.stopped', { evaluations: 2, seconds: '0.0' })
	);
});

test('a search the page cannot build is said in words', async () => {
	const page = open({
		workers: false,
		before(window) {
			const { OptimizerError } = window.LAYOUT_OPTIMIZER;
			window.LAYOUT_OPTIMIZER.createSearch = () => {
				throw new OptimizerError('option_value', { option: 'method' }, 'bad method');
			};
		}
	});
	await run(page);
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.option_value', { option: 'method' }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
});

test('a new search on the page ends the library comparison under way', async () => {
	const scans = [];
	const page = open({
		workers: false,
		before(window) {
			const { scoreLibrary } = window.LAYOUT_OPTIMIZER_RUNNER;
			window.LAYOUT_OPTIMIZER_RUNNER.scoreLibrary = (asked, post) => {
				const posted = [];
				scans.push(posted);
				return scoreLibrary(asked, (message) => {
					posted.push(message.type);
					post(message);
				});
			};
		}
	});
	change(page.$('lo-restarts'), '1');
	change(page.$('lo-iterations'), '10');
	page.$('lo-run').click();
	await settle();
	// The timers one at a time, up to the comparison's first slice.
	while (scans.length === 0) {
		const [next] = [...page.clock.timers.values()].sort((a, b) => a.at - b.at || a.id - b.id);
		page.clock.clear(next.id);
		next.callback();
		await settle();
	}
	await run(page);
	assert.deepEqual(scans, [[], ['library_progress', 'library_done']]);
});
