// tools/test/mutation/tools/build/site-library-ranking.test.js

/**
 * ==============================================================================
 * MODULE: Published Library Ranking Tests
 * DESCRIPTION:
 * The ranking the site's build publishes, computed here by small page scripts
 * of the test's own that report what they were asked: the page they find, the
 * order they load in, the key, the options and the columns.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import paths from '../../../../lib/paths.cjs';
import { loadBuildTool, tableFs } from './lib/load-build-tool.cjs';

const TOOL = 'site-library-ranking.cjs';
const RANKING_FILE = 'ui/layout_analysis/_generated/library_ranking_default.js';
const LOADER = '<script src="../layout_analysis/board/published_ranking.js"></script>';
const MARKUP = `<html>\n\t\t${LOADER}\n\t\t<p>$&</p></html>`;

// Each script fails when the page or the scripts before it are not what it needs.
const SCRIPTS = {
	'_generated/analysis_data.js': `
		const need = (ok, what) => { if (!ok) throw new Error('the page lacks ' + what); };
		need(window === globalThis, 'window');
		console.log('the page speaks');
		need(new URL('https://a.org/b').pathname === '/b', 'URL');
		need(document.currentScript === null, 'document');
		need(localStorage.getItem('x') === null, 'localStorage');
		need(LAYOUT_ANALYSIS_FINGERING.current() === null, 'fingering');
		var LAYOUT_ANALYSIS_DATA = {
			corpora: [
				{ id: 'first', script: 'corpora/first.js' },
				{ id: 'second', script: 'corpora/second.js' }
			],
			at: new Error().stack
		};`,
	'analysis_engine.js': `
		var LAYOUT_ANALYSIS = {
			data: LAYOUT_ANALYSIS_DATA,
			defaultKeyboardFormat: () => 'format',
			libraryLayouts: () => [{ id: 'a', total: 1.5 }, { id: 'b', total: null }],
			prepareNgrams: (corpus) => ({ prepared: corpus }),
			hashText: (text) => 'hash of ' + text
		};`,
	'corpus_files.js': `
		var LAYOUT_ANALYSIS_CORPORA = {};
		var LAYOUT_ANALYSIS_FILES = { TEXT_MODES: { typed: 'as typed' }, engine: LAYOUT_ANALYSIS };`,
	'score_settings.js': `
		var LAYOUT_ANALYSIS_SCORE_SETTINGS = {
			files: LAYOUT_ANALYSIS_FILES,
			analysisOptions: (keyboard) => ({ weights: 'for ' + keyboard })
		};`,
	'board/library_ranking.js': `
		var LAYOUT_ANALYSIS_RANKING = {
			settings: LAYOUT_ANALYSIS_SCORE_SETTINGS,
			METRICS: ['sfb', 'asked'],
			keyOf: (parts) => JSON.stringify(parts),
			scoreOf: (layout, tables, options) => ({
				incomplete: layout.total === null,
				score: { total: layout.total },
				metrics: { sfb: layout.id + '1', asked: { tables, options }, other: 'left out' }
			})
		};`,
	'corpora/first.js': `
		LAYOUT_ANALYSIS_CORPORA[LAYOUT_ANALYSIS_RANKING && 'first'] = 'ngrams';`
};

/** The tool on the fake page, some scripts replaced: its exports and what it logs. */
const run = (changes = {}) =>
	loadBuildTool(TOOL, {
		fs: tableFs(
			Object.fromEntries(
				Object.entries({ ...SCRIPTS, ...changes }).map(([file, text]) => [
					paths.shared('ui', 'layout_analysis', file),
					text
				])
			)
		)
	});
const load = (changes) => run(changes).exports;

test('the default ranking is published by columns, with its key and hash', () => {
	const key = JSON.stringify({
		corpus: 'first',
		textMode: 'as typed',
		typed: 0,
		keyboard: 'iso',
		format: 'format',
		settings: { weights: 'for iso' },
		pool: [
			{ id: 'a', total: 1.5 },
			{ id: 'b', total: null }
		]
	});
	const asked = {
		tables: { prepared: 'ngrams' },
		options: { keyboard: 'iso', format: 'format', weights: 'for iso' }
	};
	const columns = {
		key,
		incomplete: [false, true],
		total: [1.5, null],
		metrics: { sfb: ['a1', 'b1'], asked: [asked, asked] }
	};
	const pages = [];
	const files = load().libraryRanking((page) => {
		pages.push(page);
		return MARKUP;
	});
	const announced = JSON.stringify({
		script: '../layout_analysis/_generated/library_ranking_default.js',
		hash: `hash of ${key}`
	});
	assert.deepEqual(pages, ['layout_editor']);
	assert.deepEqual(
		[...files],
		[
			[RANKING_FILE, `LAYOUT_ANALYSIS_PUBLISHED_RANKING.receive(${JSON.stringify(columns)});\n`],
			[
				'ui/layout_editor/index.html',
				`<html>\n\t\t<script>window.LAYOUT_ANALYSIS_RANKING_FILE = ${announced};</script>` +
					`\n\t\t${LOADER}\n\t\t<p>$&</p></html>`
			]
		]
	);
});

test('the names other build steps read', () => {
	const { FILE, PAGE } = load();
	assert.deepEqual([FILE, PAGE], [RANKING_FILE, 'layout_editor']);
});

test('a page that no longer loads the published ranking is refused', () => {
	const { libraryRanking } = load();
	for (const markup of ['', '<html></html>', LOADER.replace('"></script>', '" defer></script>')])
		assert.throws(() => libraryRanking(() => markup), {
			message: 'site-library-ranking: layout_editor does not load published_ranking.js'
		});
});

test('the page scripts write to the console of the build', () => {
	const tool = run();
	tool.exports.libraryRanking(() => MARKUP);
	assert.deepEqual(tool.logs, ['the page speaks']);
});

test('an error of a page script names it', () => {
	for (const file of Object.keys(SCRIPTS)) {
		const { libraryRanking } = load({ [file]: 'throw new Error(new Error().stack);' });
		assert.throws(
			() => libraryRanking(() => MARKUP),
			(error) => error.message.includes(`at ${file}:1`),
			file
		);
	}
});

test('another corpus than the page first one is ranked on request', () => {
	const { defaultRanking } = load({
		'corpora/second.js': `
			LAYOUT_ANALYSIS_CORPORA[LAYOUT_ANALYSIS_RANKING && 'second'] = 'other ngrams';`
	});
	const ranking = defaultRanking('second');
	assert.equal(JSON.parse(ranking.columns.key).corpus, 'second');
	assert.deepEqual(ranking.columns.metrics.asked[0].tables, { prepared: 'other ngrams' });
	assert.deepEqual(ranking.ids, ['a', 'b']);
});

test('a corpus the page does not list is refused by name', () => {
	const { defaultRanking } = load();
	assert.throws(() => defaultRanking('third'), {
		message: 'site-library-ranking: no corpus third'
	});
});
