// tools/test/mutation/tools/mutation-lanes/scores-reporter.test.js

/**
 * ==============================================================================
 * MODULE: The Verdict Of The Analyzer's Scores
 * DESCRIPTION:
 * The lot runs what its sandbox holds, and its reporter is its whole verdict: it
 * fails on a mutant alive that is not listed, and on an entry that no longer names one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadModule, mutatedFiles, scriptsOf, workers } from './lib/stryker-config.js';

const NAME = 'analyzer-scores.stryker.mjs';
const { rel } = repoPaths;
const { default: config, strykerPlugins } = await loadModule(NAME);

test('the lot copies its package, its tools and what finds them, and no more', async () => {
	const common = `${rel('analyzer')}/src/common`;
	const mutation = `${rel('tools')}/mutation`;
	const { plugins, ...rest } = config;
	assert.equal(plugins[0], '@stryker-mutator/*');
	assert.match(plugins[1], /^file:.*analyzer-scores\.stryker\.mjs/, 'its reporter is its own');
	assert.deepEqual(rest, {
		testRunner: 'command',
		commandRunner: { command: `node ${mutation}/modules/analyzer-scores.harness.cjs` },
		mutate: [`${common}/analysis_engine.js`, `${common}/analyser_scores.js`],
		ignorePatterns: [
			'**',
			`!${rel('analyzer')}/**`,
			`!${rel('ergoptia.shared')}/ui/_generated/key_legend.js`,
			`!${mutation}/**`,
			`!${rel('tools.lib')}/**`,
			'!manifest/**',
			'!package.json'
		],
		reporters: ['json', 'equivalents'],
		jsonReporter: { fileName: 'reports/mutation/analyzer-scores.json' },
		thresholds: { high: 100, low: 100, break: null },
		timeoutMS: 120000,
		concurrency: 9,
		tempDirName: '.stryker-tmp',
		cleanTempDir: true
	});
	assert.equal(mutatedFiles(config).length, 2);
	assert.ok(!scriptsOf(config)[0].startsWith('no '));
	assert.deepEqual(await workers(NAME, {}, 1, 3), [1, 3]);
});

const [{ kind, name, injectableClass: Reporter }] = strykerPlugins;
const SOURCE = ['const a = 1;', '\tif (a < 2) run(', '\t\ta', '\t);'].join('\n');
const FILE = `${rel('analyzer')}/src/common/one.js`;
const at = (line, column, endLine, endColumn) => ({
	start: { line, column },
	end: { line: endLine, column: endColumn }
});
const mutant = (status, location = at(2, 6, 2, 11), replacement = 'a <= 2') => ({
	status,
	location,
	replacement,
	mutatorName: 'Equality'
});
const LISTED = 'if (a < 2) run( ¦ a < 2 ¦ Equality ¦ a <= 2';

/** What the reporter says of these mutants, with these entries in the list of the lot. */
function verdict(mutants, equivalents, mutate = ['one.js'], file = FILE) {
	const { readFileSync } = fs;
	const { log, error } = console;
	const before = process.exitCode;
	const told = { said: [], problems: [] };
	fs.readFileSync = (name, ...rest) =>
		String(name).endsWith('analyzer-scores.equivalents.json')
			? JSON.stringify({ equivalents })
			: readFileSync(name, ...rest);
	console.log = (line) => told.said.push(line);
	console.error = (line) => told.problems.push(line);
	process.exitCode = 0;
	try {
		new Reporter({ mutate }).onMutationTestReportReady({
			files: { [file]: { source: SOURCE, mutants } }
		});
		return { ...told, status: process.exitCode };
	} finally {
		Object.assign(fs, { readFileSync });
		Object.assign(console, { log, error });
		process.exitCode = before;
	}
}

test('the reporter is found by the name the configuration gives, and told its options', () => {
	assert.deepEqual([kind, name, Reporter.inject], ['Reporter', 'equivalents', ['options']]);
});

test('a mutant alive that is listed passes, once for each time it is listed', () => {
	const entry = { file: 'one.js', mutant: LISTED };
	const alive = mutant('Survived');
	const passed = (count, problems = []) => ({
		said: [`${FILE}: ${count + 1} mutants, ${count} equivalent.`],
		problems,
		status: problems.length > 0 ? 1 : 0
	});
	assert.deepEqual(verdict([alive, mutant('Killed')], [entry]), passed(1));
	const twice = [alive, mutant('NoCoverage'), mutant('Timeout')];
	assert.deepEqual(verdict(twice, [{ ...entry, count: 2 }]), passed(2));
	assert.deepEqual(verdict(twice, [entry, entry]), passed(2));
	assert.deepEqual(verdict(twice, [entry]), {
		said: [`${FILE}: 3 mutants, 1 equivalent.`],
		problems: [`${FILE}:2 NoCoverage: ${LISTED}`],
		status: 1
	});
});

test('one that is not listed is named by its text, up to the end of its line', () => {
	const long = mutant('Survived', at(2, 13, 4, 3), '');
	assert.deepEqual(verdict([long], [{ file: 'other.js', mutant: LISTED }]), {
		said: [`${FILE}: 1 mutants, 0 equivalent.`],
		problems: [`${FILE}:2 Survived: if (a < 2) run( ¦ run( ¦ Equality ¦ `],
		status: 1
	});
});

test('an entry that names no survivor fails a whole run, not a part of one', () => {
	const entry = { file: 'one.js', mutant: LISTED };
	const { problems, status } = verdict([mutant('Killed')], [entry]);
	assert.deepEqual(problems, [`${FILE}: listed as equivalent but not a survivor: ${LISTED}`]);
	assert.equal(status, 1);
	assert.equal(verdict([mutant('Killed')], [entry], ['two.js', 'one.js:1-3']).status, 0);
});
