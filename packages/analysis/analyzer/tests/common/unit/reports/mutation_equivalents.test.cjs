// packages/analysis/analyzer/tests/common/unit/reports/mutation_equivalents.test.cjs

/**
 * ==============================================================================
 * MODULE: Verdict Of The Analyzer's Mutation Run
 * DESCRIPTION:
 * The mutation run of the engine and the scorers passes only when every mutant
 * is killed or listed as equivalent with its proof. The reporter that decides
 * reads small hand-made reports here, so a survivor cannot pass unseen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { createRequire } = require('node:module');
const { pathToFileURL } = require('node:url');
const { createChecks, repoPaths } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('reports: mutation_equivalents');
const MODULES = repoPaths.abs('tools', 'mutation', 'modules');
const { strykerPlugins } = require(`${MODULES}/analyzer-scores.stryker.mjs`);
const [{ injectableClass: Reporter }] = strykerPlugins;
const FILE = 'folder/tried_source.js';
const RANGE = [`${FILE}:1-1`];

/** One mutant on « a + b » of a one-line file, with the status it ended with. */
const mutant = (status) => ({
	status,
	mutatorName: 'ArithmeticOperator',
	replacement: 'a - b',
	location: { start: { line: 1, column: 8 }, end: { line: 1, column: 13 } }
});

/** The lines the reporter prints and whether it fails the run. */
function verdict(mutate, statuses) {
	const lines = [];
	const { log, error } = console;
	const before = process.exitCode;
	console.log = console.error = (line) => lines.push(line);
	try {
		const files = { [FILE]: { source: 'return a + b;', mutants: statuses.map(mutant) } };
		new Reporter({ mutate }).onMutationTestReportReady({ files });
		return { lines, fails: process.exitCode === 1 };
	} finally {
		Object.assign(console, { log, error });
		process.exitCode = before;
	}
}

check('a run whose every mutant is killed passes', () => {
	const { lines, fails } = verdict(RANGE, ['Killed', 'Timeout']);
	assert.deepEqual(lines, [`${FILE}: 2 mutants, 0 equivalent.`]);
	assert.equal(fails, false);
});

check('one survivor that the list does not name fails the run', () => {
	for (const status of ['Survived', 'NoCoverage']) {
		const { lines, fails } = verdict(RANGE, ['Killed', status]);
		assert.equal(
			lines[1],
			`${FILE}:1 ${status}: return a + b; ¦ a + b ¦ ArithmeticOperator ¦ a - b`
		);
		assert.equal(fails, true);
	}
});
