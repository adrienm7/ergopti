// tools/mutation/modules/analyzer-scores.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Analyzer Scores Mutation Configuration
 * DESCRIPTION:
 * Mutates the layout analysis engine and the other analysers' scorers, and
 * runs the analyzer package's unit tests against every mutant, with
 * « npx stryker run » and this file. A range (`--mutate "<file>:<from>-<to>"`)
 * serves the work in progress.
 *
 * FEATURES & RATIONALE:
 * 1. The harness beside this file runs only the test files that reach a
 *    mutant: all of them for each of fifteen thousand mutants would take days.
 * 2. No partial score passes: the reporter fails the run on every survivor that
 *    analyzer-scores.equivalents.json does not list with its proof, and on
 *    every entry of that list whose mutant is killed or gone.
 * 3. shortcut_typing.js is not here: the root stryker.config.mjs holds it at
 *    100 % already.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';

import { PluginKind, commonTokens, declareClassPlugin } from '@stryker-mutator/api/plugin';

import repoPaths from '#paths';

const EQUIVALENTS = new URL('./analyzer-scores.equivalents.json', import.meta.url);
const COMMON = repoPaths.rel('analyzer', 'src', 'common');
const MUTATION = repoPaths.rel('tools', 'mutation');
// All the sandbox needs: the package, the path resolver and the key legend.
const SANDBOX = [
	`${repoPaths.rel('analyzer')}/**`,
	repoPaths.rel('ergoptia.shared', 'ui', '_generated', 'key_legend.js'),
	`${MUTATION}/**`,
	`${repoPaths.rel('tools.lib')}/**`,
	'manifest/**',
	'package.json'
];
// A mutant that no test noticed.
const UNNOTICED = new Set(['Survived', 'NoCoverage']);

/** A mutant's name without its line number, which any edit above it moves. */
function mutantKey(source, mutant) {
	const { start, end } = mutant.location;
	const lines = source.split('\n');
	const text =
		start.line === end.line
			? lines[start.line - 1].slice(start.column - 1, end.column - 1)
			: lines[start.line - 1].slice(start.column - 1);
	return [lines[start.line - 1].trim(), text, mutant.mutatorName, mutant.replacement].join(' ¦ ');
}

/** Fails the run on an unlisted survivor and on a stale entry of the list. */
class EquivalentsReporter {
	static inject = [commonTokens.options];

	constructor(options) {
		// A range names lines after the file: the entries outside it did not run.
		this.partial = options.mutate.some((pattern) => pattern.includes(':'));
	}

	onMutationTestReportReady(report) {
		const listed = JSON.parse(fs.readFileSync(EQUIVALENTS, 'utf8')).equivalents;
		const problems = [];
		for (const [file, { source, mutants }] of Object.entries(report.files)) {
			const left = new Map();
			for (const entry of listed.filter((e) => file.endsWith(e.file)))
				left.set(entry.mutant, (left.get(entry.mutant) || 0) + (entry.count || 1));
			let equivalent = 0;
			for (const mutant of mutants.filter((m) => UNNOTICED.has(m.status))) {
				const key = mutantKey(source, mutant);
				if (left.get(key) > 0) {
					left.set(key, left.get(key) - 1);
					equivalent += 1;
				} else problems.push(`${file}:${mutant.location.start.line} ${mutant.status}: ${key}`);
			}
			for (const [key, count] of left)
				if (count > 0 && !this.partial)
					problems.push(`${file}: listed as equivalent but not a survivor: ${key}`);
			console.log(`${file}: ${mutants.length} mutants, ${equivalent} equivalent.`);
		}
		for (const problem of problems) console.error(problem);
		if (problems.length > 0) process.exitCode = 1;
	}
}

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: { command: `node ${MUTATION}/modules/analyzer-scores.harness.cjs` },
	mutate: [`${COMMON}/analysis_engine.js`, `${COMMON}/analyser_scores.js`],
	ignorePatterns: ['**', ...SANDBOX.map((pattern) => `!${pattern}`)],
	plugins: ['@stryker-mutator/*', import.meta.url],
	reporters: ['json', 'equivalents'],
	jsonReporter: { fileName: 'reports/mutation/analyzer-scores.json' },
	thresholds: { high: 100, low: 100, break: null },
	// The harness stops a looping test itself, with a delay fitted to that test.
	timeoutMS: 120000,
	concurrency: Math.max(1, os.availableParallelism()),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true
};

export const strykerPlugins = [
	declareClassPlugin(PluginKind.Reporter, 'equivalents', EquivalentsReporter)
];
export default config;
