// tests/helpers/planted_checks.cjs

/** Runs small checks of a test's own, and reads what the run left. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { runChecks } = require('../../src/runner.cjs');
const { temporaryFolder } = require('./temporary_folder.cjs');

/** A check that runs one line of JavaScript, numbered as the first of a longer list. */
const planted = (id, source, more = {}) => ({
	id,
	ordinal: 7,
	name: `planted ${id}`,
	cmd: '$NODE_EXECUTABLE',
	args: ['-e', source],
	repro: `run ${id}`,
	...more
});

/** The rows of the journal in a folder. */
const rowsIn = (folder) =>
	fs
		.readFileSync(path.join(folder, 'timings.ndjson'), 'utf8')
		.trimEnd()
		.split('\n')
		.map((row) => JSON.parse(row));

/**
 * Runs checks in a folder of their own.
 * @param {{after: Function}} t The test.
 * @param {object[]} checks What to run.
 * @param {object} [more] Options of the runner.
 * @returns {Promise<{isGreen?: boolean, error?: Error, folder: string, lines: string[], rows: object[]}>}
 */
async function runPlanted(t, checks, more = {}) {
	const folder = temporaryFolder(t, 'planted');
	const lines = [];
	const options = {
		root: folder,
		folder,
		jobs: 1,
		header: { suite: 'planted' },
		secondsOf: () => 1,
		marks: { skipped: 'SKIPPED:', measured: 'MEASURED:' },
		words: { title: 'Planted checks', noun: 'check' },
		say: (line) => lines.push(line),
		...more
	};
	const outcome = await runChecks(checks, options).catch((error) => ({ error }));
	return { ...outcome, folder, lines, rows: rowsIn(folder) };
}

module.exports = { planted, runPlanted };
