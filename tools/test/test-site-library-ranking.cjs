// tools/test/test-site-library-ranking.cjs

/**
 * ==============================================================================
 * TEST: Published Ranking of the Layout Library
 * DESCRIPTION:
 * The site publishes the ranking of the whole library its editor shows by
 * default (site-library-ranking.cjs). A ranking of other data, another engine
 * or other settings would show wrong places and percentiles, plausible ones.
 *
 * WHAT IT PROVES:
 * 1. the published numbers are the engine's own for every layout, exactly:
 *    asked of the engine here with its default settings, not through the build;
 * 2. the ranking serves its whole key only: any other corpus, text, typing,
 *    keyboard, format, setting or set of layouts is computed;
 * 3. a page downloads it for that key alone, once, and a ranking that does not
 *    load or is of another key is computed;
 * 4. the published page names it before published_ranking.js, nothing else of its
 *    markup changes, and the file stays within its budget.
 * The page itself is driven by library-ranking.cjs (studio-try suite).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { shared } = require('../lib/paths.cjs');
const { FILE, PAGE, libraryRanking } = require('../build/site/site-library-ranking.cjs');

// Compressed bytes (93 KB today, 819 layouts by 18 exact numbers).
const BUDGET = 120_000;
const DIR = 'ui/layout_analysis';

const SCRIPTS = [
	'_generated/analysis_data.js',
	'analysis_engine.js',
	'board/library_ranking.js',
	'board/published_ranking.js'
];

const read = (file) => fs.readFileSync(shared(file), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));

const markup = read(`ui/${PAGE}/index.html`);
const files = libraryRanking(() => markup);
const script = files.get(FILE);

// 4. The page
const published = files.get(`ui/${PAGE}/index.html`);
const added = /<script>window\.LAYOUT_ANALYSIS_RANKING_FILE = (\{[^<]+\});<\/script>\n\t\t/;
const [tag, json] = added.exec(published);
assert.equal(published.replace(tag, ''), markup, 'only the ranking is added');
assert.ok(published.indexOf(tag) < published.indexOf('/published_ranking.js"'));
const file = JSON.parse(json);
assert.equal(file.script, `../${FILE.slice('ui/'.length)}`);
assert.throws(() => libraryRanking(() => '<html></html>'), /does not load published_ranking.js/);
const bytes = zlib.gzipSync(script).length;
assert.ok(bytes < BUDGET, `the ranking is ${bytes} bytes compressed`);

/**
 * A page holding the engine and the ranking module.
 * @param {string|null} served What its server answers for the ranking.
 */
function load(served) {
	const page = vm.createContext({ console: { warn() {} } });
	page.window = page;
	page.loads = 0;
	page.LAYOUT_ANALYSIS_RANKING_FILE = file;
	page.document = {
		createElement: () => ({}),
		head: {
			append(node) {
				page.loads++;
				assert.equal(node.src, file.script);
				if (served === null) return node.onerror();
				vm.runInContext(served, page);
				node.onload();
			}
		}
	};
	for (const name of SCRIPTS) vm.runInContext(read(`${DIR}/${name}`), page, { filename: name });
	return page;
}

/** The default case, as the panel states it. */
function defaultCase(page) {
	const E = page.LAYOUT_ANALYSIS;
	const [corpus] = page.LAYOUT_ANALYSIS_DATA.corpora;
	const settings = {
		weights: E.defaultWeights(),
		floors: E.defaultFloors(),
		grades: E.defaultGrades(),
		idealLoad: E.defaultIdealLoad(),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights(),
		profile: undefined
	};
	return {
		corpus: corpus.id,
		textMode: 'typed',
		typed: 0,
		keyboard: 'iso',
		format: E.defaultKeyboardFormat(),
		settings,
		pool: E.libraryLayouts()
	};
}

/** 1/ The engine's own numbers. */
function exactNumbers(page, on, scores) {
	const E = page.LAYOUT_ANALYSIS;
	const { METRICS } = page.LAYOUT_ANALYSIS_RANKING;
	assert.equal(scores.length, on.pool.length);
	vm.runInContext(read(`${DIR}/${page.LAYOUT_ANALYSIS_DATA.corpora[0].script}`), page);
	const tables = E.prepareNgrams(page.LAYOUT_ANALYSIS_CORPORA[on.corpus]);
	on.pool.forEach((layout, at) => {
		// As the panel analyses the edited layout: with every setting given.
		const r = E.analyse(layout, tables, { keyboard: 'iso', format: on.format, ...on.settings });
		const metrics = Object.fromEntries(METRICS.map((id) => [id, r.metrics[id]]));
		for (const [id, value] of Object.entries(metrics))
			assert.ok(Number.isFinite(value), `${layout.id}: ${id} survives JSON`);
		assert.deepEqual(
			plain(scores[at]),
			plain({ incomplete: r.incomplete, score: { total: r.score.total }, metrics }),
			layout.id
		);
	});
}

/** 2/ Another key. */
async function otherKeys(page, on) {
	const RANKING = page.LAYOUT_ANALYSIS_RANKING;
	const PUBLISHED = page.LAYOUT_ANALYSIS_PUBLISHED_RANKING;
	const heavier = { ...on.settings.weights, sfb: on.settings.weights.sfb + 1 };
	const others = [
		{ corpus: page.LAYOUT_ANALYSIS_DATA.corpora[1].id },
		{ textMode: 'text' },
		{ typed: 1 },
		{ keyboard: 'ansi' },
		{ format: 'another' },
		{ settings: { ...on.settings, weights: heavier } },
		{ settings: { ...on.settings, profile: { id: 'custom' } } },
		{ pool: on.pool.slice(1) }
	];
	for (const other of others)
		assert.equal(
			await PUBLISHED.publishedFor(RANKING.keyOf({ ...on, ...other })),
			null,
			`${Object.keys(other)} is computed`
		);
	assert.equal(page.loads, 0, 'another key downloads nothing');
}

/** 3/ Not loaded, of another key, or none. */
async function unusable(key) {
	assert.equal(
		await load(null).LAYOUT_ANALYSIS_PUBLISHED_RANKING.publishedFor(key),
		null,
		'not loaded'
	);
	const stale = script.replace('"key":"[', '"key":" [');
	assert.notEqual(stale, script);
	assert.equal(
		await load(stale).LAYOUT_ANALYSIS_PUBLISHED_RANKING.publishedFor(key),
		null,
		'another key'
	);
	const app = load(script);
	delete app.LAYOUT_ANALYSIS_RANKING_FILE;
	assert.equal(
		await app.LAYOUT_ANALYSIS_PUBLISHED_RANKING.publishedFor(key),
		null,
		'none in the app'
	);
	assert.equal(app.loads, 0);
}

(async () => {
	const page = load(script);
	const on = defaultCase(page);
	await otherKeys(page, on);
	const key = page.LAYOUT_ANALYSIS_RANKING.keyOf(on);
	const { publishedFor } = page.LAYOUT_ANALYSIS_PUBLISHED_RANKING;
	const scores = await publishedFor(key);
	exactNumbers(page, on, scores);
	await publishedFor(key);
	assert.equal(page.loads, 1, 'one download');
	await unusable(key);
	console.log(
		`test-site-library-ranking: ${scores.length} layouts, ${Math.round(bytes / 1000)} KB, the engine's numbers.`
	);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
