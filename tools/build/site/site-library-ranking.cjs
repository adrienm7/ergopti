// tools/build/site/site-library-ranking.cjs

/**
 * ==============================================================================
 * MODULE: Published Ranking of the Layout Library
 * DESCRIPTION:
 * The Lab's editor ranks the edited layout among the 819 of the library: three
 * seconds of computing on a laptop, over ten on a phone, the same for every
 * visitor who changed no setting. The site's build computes that default case
 * once, with the page's own scripts, and publishes the result.
 *
 * FEATURES & RATIONALE:
 * 1. Made when the site is built, never committed: it follows the engine, the
 *    layouts and the corpus of the same build, so it cannot be stale.
 * 2. The page checks the whole key before using it (published_ranking.js) and
 *    computes every other case.
 * 3. Exact numbers: a library layout opened unchanged must tie with itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const PAGE = 'layout_editor';
const FOLDER = 'ui/layout_analysis';
const FILE = `${FOLDER}/_generated/library_ranking_default.js`;
const LOADER = /<script src="\.\.\/layout_analysis\/board\/published_ranking\.js"><\/script>/;
// The keyboard the panel describes a layout on until the visitor picks one
// (analysis_panel.js SOURCE_BOARD).
const KEYBOARD = 'iso';
const SCRIPTS = [
	'_generated/analysis_data.js',
	'analysis_engine.js',
	'corpus_files.js',
	'score_settings.js',
	'board/library_ranking.js'
];

/**
 * The page's modules, in one global, for a visitor who saved nothing.
 * @param {string} [id] A corpus; the first one, the page's own choice, when none is named.
 */
function loadPage(id) {
	const page = vm.createContext({
		console,
		URL,
		document: { currentScript: null },
		localStorage: { getItem: () => null },
		// No fingering profile saved.
		LAYOUT_ANALYSIS_FINGERING: { current: () => null }
	});
	page.window = page;
	const run = (file) =>
		vm.runInContext(fs.readFileSync(shared(FOLDER, file), 'utf8'), page, { filename: file });
	for (const file of SCRIPTS) run(file);
	const { corpora } = page.LAYOUT_ANALYSIS_DATA;
	const corpus = id ? corpora.find((entry) => entry.id === id) : corpora[0];
	if (!corpus) throw new Error(`site-library-ranking: no corpus ${id}`);
	run(corpus.script);
	return { page, corpus };
}

/**
 * A ranking by columns, a quarter lighter to download than by layout.
 * @param {string[]} ids The metrics.
 * @param {string} key The ranking's key.
 * @param {object[]} scores scoreOf()'s of its layouts, in order.
 * @returns {{key: string, incomplete: boolean[], total: number[], metrics: object}}
 */
function toColumns(ids, key, scores) {
	return {
		key,
		incomplete: scores.map((entry) => entry.incomplete),
		total: scores.map((entry) => entry.score.total),
		metrics: Object.fromEntries(ids.map((id) => [id, scores.map((entry) => entry.metrics[id])]))
	};
}

/**
 * The ranking the editor shows a visitor who changed no setting.
 * @param {string} [id] Another corpus than the page's own.
 * @returns {{columns: object, hash: string, ids: string[]}} toColumns(),
 *   its key's hash, and the layouts in order.
 */
function defaultRanking(id) {
	const { page, corpus } = loadPage(id);
	const E = page.LAYOUT_ANALYSIS;
	const RANKING = page.LAYOUT_ANALYSIS_RANKING;
	const settings = page.LAYOUT_ANALYSIS_SCORE_SETTINGS.analysisOptions(KEYBOARD);
	const format = E.defaultKeyboardFormat();
	const pool = E.libraryLayouts();
	const tables = E.prepareNgrams(page.LAYOUT_ANALYSIS_CORPORA[corpus.id]);
	const options = { keyboard: KEYBOARD, format, ...settings };
	const key = RANKING.keyOf({
		corpus: corpus.id,
		textMode: page.LAYOUT_ANALYSIS_FILES.TEXT_MODES.typed,
		typed: 0,
		keyboard: KEYBOARD,
		format,
		settings,
		pool
	});
	const scores = pool.map((layout) => RANKING.scoreOf(layout, tables, options));
	return {
		columns: toColumns(RANKING.METRICS, key, scores),
		hash: E.hashText(key),
		ids: pool.map((layout) => layout.id)
	};
}

/**
 * The files the ranking adds to or changes in the published shared tree.
 * @param {function(string): string} markupOf A page's published markup.
 * @returns {Map<string, string>} Path below the shared tree → text.
 * @throws {Error} When the page no longer loads published_ranking.js.
 */
function libraryRanking(markupOf) {
	const markup = markupOf(PAGE);
	if (!LOADER.test(markup))
		throw new Error(`site-library-ranking: ${PAGE} does not load published_ranking.js`);
	const { columns, hash } = defaultRanking();
	const file = JSON.stringify({ script: `../${FILE.slice('ui/'.length)}`, hash });
	return new Map([
		[FILE, `LAYOUT_ANALYSIS_PUBLISHED_RANKING.receive(${JSON.stringify(columns)});\n`],
		[
			`ui/${PAGE}/index.html`,
			markup.replace(
				LOADER,
				(tag) => `<script>window.LAYOUT_ANALYSIS_RANKING_FILE = ${file};</script>\n\t\t${tag}`
			)
		]
	]);
}

module.exports = { FILE, PAGE, defaultRanking, libraryRanking };
