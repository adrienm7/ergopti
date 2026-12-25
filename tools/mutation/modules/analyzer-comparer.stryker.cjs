// tools/mutation/modules/analyzer-comparer.stryker.cjs

/**
 * ==============================================================================
 * MODULE: Stryker Configuration of the Lot analyzer-comparer
 * DESCRIPTION:
 * Mutates the Comparer's page (comparer_page.js and comparer/) area by area and
 * runs the behaviour tests of the analyzer-comparer folder against each mutant.
 *
 * FEATURES & RATIONALE:
 * 1. Run one area at a time: AREA=<name> npx stryker run <this file>. The
 *    command runner runs test files in order until one fails, so the tests that
 *    drive the area go first.
 * 2. An area of comparer_page.js starts at a function it names and ends where
 *    the next begins, so an edit does not shift the ranges; its prefixes name the
 *    test files that drive it.
 * 3. The mounted copy is mutated: it is what the tests load.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path').posix;

const repoPaths = require('../../lib/repo-paths.cjs');
const { sharedRel } = require('../../lib/paths.cjs');

const PAGE_DIR = path.join(sharedRel('ui'), 'layout_analysis');
const PAGE = path.join(PAGE_DIR, 'comparer_page.js');
const TESTS = path.join(repoPaths.rel('tools.test'), 'analyzer-comparer');

// comparer_page.js in file order: the area, the function it starts at (null:
// the file's first line) and the prefixes of the test files that run first.
const PAGE_AREAS = [
	['state', null, ['state-']],
	['analysis', 'analysisOptions', ['analysis-']],
	['pareto', 'paretoName', ['pareto-']],
	['trace', 'traceInput', ['trace-']],
	['tabs', 'showTab', ['pareto-', 'trace-']],
	['duel', 'frameDiffRows', ['duel-', 'bug-store-']],
	['table', 'renderNgrams', ['table-', 'bug-csv-']],
	['details', 'renderHands', ['details-']],
	['heatmap', 'drawBoard', ['heatmap-', 'bug-board-']],
	['movement', 'movementOf', ['movement']],
	['layouts', 'shareLink', ['layouts-', 'bug-corpus-']],
	['settings', 'configStatus', ['settings-']],
	['host', 'visibleLayoutIds', ['host-', 'bug-store-']]
];

// The files of comparer/, each area mutated whole.
const FILE_AREAS = {
	analysers: {
		files: [
			'analyser_tab.js',
			'shared_view.js',
			'tabs_markup.js',
			'markup.js',
			'views_markup.js',
			'sheets_markup.js'
		],
		prefixes: ['analysers-']
	},
	answers: { files: ['answers.js'], prefixes: ['answers-', 'bug-answers-'] }
};

/** The first and last line of a page area, from the functions that bound it. */
function pageRange(index) {
	const lines = fs.readFileSync(PAGE, 'utf8').split('\n');
	const startOf = (name) => {
		if (name === null) return 1;
		const found = new RegExp(`^\\t\\t(async )?function ${name}\\(`);
		const at = lines.findIndex((line) => found.test(line));
		if (at < 0) throw new Error(`analyzer-comparer: comparer_page.js has no function ${name}`);
		return at + 1;
	};
	const next = PAGE_AREAS[index + 1];
	return [startOf(PAGE_AREAS[index][1]), next ? startOf(next[1]) - 1 : lines.length];
}

/** What an area mutates and the prefixes of the tests that run against it. */
function areaOf(name) {
	const index = PAGE_AREAS.findIndex(([area]) => area === name);
	if (index >= 0) {
		const [first, last] = pageRange(index);
		return { mutate: [`${PAGE}:${first}-${last}`], prefixes: PAGE_AREAS[index][2] };
	}
	const area = FILE_AREAS[name];
	if (!area) throw new Error(`analyzer-comparer: set AREA to one of the areas, not ${name}`);
	return {
		mutate: area.files.map((file) => path.join(PAGE_DIR, 'comparer', file)),
		prefixes: area.prefixes
	};
}

const name = process.env.AREA;
const { mutate, prefixes } = areaOf(name);
const all = fs
	.readdirSync(TESTS)
	.filter((file) => file.endsWith('.test.cjs'))
	.sort();
const own = all.filter((file) => prefixes.some((p) => file.startsWith(p)));
if (own.length === 0) throw new Error(`analyzer-comparer: the area ${name} has no test`);
// The command stops at the first failing file: the area's own go first, so a
// killed mutant is quick, and a survivor has passed every file of the folder.
const tests = own.concat(all.filter((file) => !own.includes(file)));

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: { command: tests.map((file) => `node ${path.join(TESTS, file)}`).join(' && ') },
	mutate,
	reporters: ['json', 'clear-text', 'progress'],
	clearTextReporter: { allowColor: false, logTests: false, maxTestsToLog: 0 },
	jsonReporter: { fileName: path.join('reports', `analyzer-comparer-${name}.json`) },
	thresholds: { break: 100, low: 100, high: 100 },
	timeoutMS: 60000,
	concurrency: Number(process.env.JOBS || 4),
	tempDirName: path.join('.stryker-tmp', name),
	cleanTempDir: true,
	ignorePatterns: ['reports', '.stryker-tmp', '.claude', '.git', 'docs', 'build']
};

module.exports = config;
