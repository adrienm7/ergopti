// tools/test/analyzer-comparer/analysis-refusals.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Re-score, Refusals And Options Gate
 * DESCRIPTION:
 * A weight edit re-scores without a new analysis, settings the mark refuses are
 * said in words, other errors surface, a detailed layout is analysed once, and
 * every analysis takes the board, the weights and the visitor's fingering.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');
const LIBRARY = ['bepo', 'ergol', 'qwerty'];
// Only two weights: without them QWERTY costs nothing.
let weights = null;

const marks = (page) =>
	Array.from(page.all('#la-chart tr .la-chart-value'), (cell) => cell.textContent);
const refusalError = () =>
	Object.assign(new Error('mark'), {
		name: 'AnalysisError',
		code: 'mark_reference_cost',
		values: { cost: 3 }
	});

/** The marks of the compared layouts by the engine's own public functions. */
function expected(seen, set, extra = {}) {
	const E = read('LAYOUT_ANALYSIS');
	const options = {
		...window.LAYOUT_ANALYSIS_SCORE_SETTINGS.parse({ weights: set }),
		keyboard: 'ansi',
		format: E.defaultKeyboardFormat(),
		...extra
	};
	return E.rank(
		seen.results.map((r) => E.analyse(h.libraryOf(r.layout.id), seen.context.tablesOf(r), options))
	).map((r) => window.LAYOUT_ANALYSIS_INFO.format(r.score.mark, 1));
}

async function checkRescore(page, seen) {
	assert.deepEqual(marks(page), expected(seen, weights));
	const initial = marks(page);
	// A weight edit re-scores without a new analysis, draws and saves.
	h.page_.analysed = [];
	await page.choose('la-weight-sfb', '0');
	assert.deepEqual(h.page_.analysed, []);
	assert.equal(page.saved().weights.sfb, 0);
	assert.deepEqual(marks(page), expected(seen, { ...weights, sfb: 0 }));
	assert.notDeepEqual(marks(page), initial);
	// Settings where QWERTY costs nothing: said in words, nothing changes.
	const kept = marks(page);
	await page.choose('la-weight-lsb', '0');
	// A zero cost is written with or without its sign.
	const status = page.text('la-status').replace('-0 ', '0 ');
	assert.equal(status, say('error.mark_reference_cost', { cost: 0 }));
	assert.deepEqual(marks(page), kept);
	assert.equal(page.saved().weights.lsb, 1);
}

/** Anything else the re-score throws is not turned into words. */
async function checkRescoreBug(page) {
	const E = read('LAYOUT_ANALYSIS');
	const thrown = [
		Object.assign(new Error('other'), { name: 'AnalysisError', code: 'other' }),
		Object.assign(new TypeError('bug'), { code: 'mark_reference_cost' }),
		undefined
	];
	for (const error of thrown) {
		E.rescore = () => {
			throw error;
		};
		let caught = 'nothing';
		try {
			await page.choose('la-weight-lsb', '2');
		} catch (raised) {
			caught = raised;
		}
		assert.equal(caught, error);
	}
	E.rescore = h.originals.rescore;
}

/** The mark's refusal during an analysis leaves no result; another error surfaces. */
async function checkAnalysisRefusal(page, formats) {
	h.page_.analyseHook = () => {
		throw refusalError();
	};
	await page.api.setFormat(formats[1]);
	await page.settle();
	assert.equal(page.text('la-status'), say('error.mark_reference_cost', { cost: 3 }));
	assert.deepEqual(h.busy(page), ['false', false]);
	assert.equal(page.all('#la-chart tr').length, 0);
	assert.equal(page.text('la-table-count'), '');
	const bug = new TypeError('broken engine');
	h.page_.analyseHook = () => {
		throw bug;
	};
	const rejected = new Promise((resolve) => process.once('unhandledRejection', resolve));
	page.api.setFormat(formats[0]);
	assert.equal(await rejected, bug);
	h.page_.analyseHook = null;
}

/** Each key's worst groups are analysed once per result, on the layout shown. */
async function checkDetail(page, formats) {
	await page.api.setFormat(formats[1]);
	await page.settle();
	const detailed = () => h.page_.analysed.filter((a) => a.options.keyGroups === true);
	h.page_.analysed = [];
	await page.openView('details');
	await page.openView('chains');
	assert.equal(detailed().length, 1);
	await page.choose('la-worst-event', 'sfs');
	assert.ok(page.all('#la-worst tbody td.la-keys').length > 0, 'same-finger skipgrams named');
	assert.equal(detailed().length, 1);
	await page.api.setFormat(formats[0]);
	await page.settle();
	assert.equal(detailed().length, 2, 'a new analysis is detailed again');
	await page.openView('overview');
}

/** Every analysis takes the board, the weights and the visitor's fingering. */
async function checkOptions(page, seen, format) {
	const { fingers } = window.LAYOUT_ANALYSIS_DATA.model;
	const profile = { base: 'angle', fingers: { KeyE: fingers[0] } };
	const FINGERING = window.LAYOUT_ANALYSIS_FINGERING;
	FINGERING.restore({ version: 2, profiles: { ansi: profile } });
	await page.settle();
	await page.choose('la-weight-sfb', '1');
	await page.choose('la-weight-lsb', '1');
	const options = { profile: FINGERING.current('ansi'), format };
	assert.deepEqual(marks(page), expected(seen, weights, options));
	assert.notDeepEqual(expected(seen, weights, options), expected(seen, weights, { format }));
}

async function main() {
	const hosted = [];
	const page = await mount({
		saved: { selected: LIBRARY, keyboard: 'ansi' },
		host: { corpora: hosted },
		before: (p) => {
			// The engine exists once the page's scripts are loaded.
			const zero = Object.keys(read('LAYOUT_ANALYSIS').defaultWeights());
			weights = { ...Object.fromEntries(zero.map((id) => [id, 0])), sfb: 1, lsb: 1 };
			hosted.push(corpusOf('sample'));
			h.harness(LIBRARY);
			const key = window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY;
			const saved = JSON.parse(p.localStorage.getItem(key));
			p.localStorage.setItem(key, JSON.stringify({ ...saved, weights }));
		}
	});
	const seen = h.follow(page);
	await checkRescore(page, seen);
	await checkRescoreBug(page);
	const current = page.$('la-format').value;
	const formats = read('LAYOUT_ANALYSIS').keyboardFormats();
	const pair = [current, formats.find((f) => f.id !== current).id];
	await checkAnalysisRefusal(page, pair);
	await checkDetail(page, pair);
	await checkOptions(page, seen, current);
	console.log('OK: the Comparer re-scores, refuses in words and analyses with its settings.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
