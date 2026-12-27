// tools/test/mutation/tools/mutation/node-truncated-coverage.test.js

/**
 * ==============================================================================
 * MODULE: Truncated Coverage Reports
 * DESCRIPTION:
 * A process can leave a V8 coverage report cut short. The check that left it is
 * measured once more, and one that does it again is named and left out: the
 * other checks are still measured, and it never counts as reading nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { TruncatedCoverage } from '../../../../mutation/node-coverage.cjs';
import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import { copyTree, repository } from '../mutation-lanes/lib/repository.js';

const SCRIPT = 'module.exports = 4 + 1;\n';
const FILE = 'sample/limit.cjs';
const SOUND = "if (require('./sample/limit.cjs') !== 5) process.exit(1);\n";

/** A check that also leaves a cut report, every time or only the first. */
const cut = (marker, always, text) => `const fs = require('node:fs');
const folder = process.env.NODE_V8_COVERAGE;
if (folder && (${always} || !fs.existsSync(${JSON.stringify(marker)}))) {
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(folder + '/coverage-1-1-0.json', ${JSON.stringify(text)});
}
if (folder) fs.appendFileSync(${JSON.stringify(marker)}, 'run\\n');
${SOUND}`;

/** Opens the lane on the checks built from a marker file, and returns what it says. */
async function opened(build) {
	const files = { [FILE]: SCRIPT, 'test-sound.cjs': SOUND, 'test-cut.cjs': '' };
	const { base, source, dispose } = repository(files);
	const marker = path.join(base, 'runs');
	fs.writeFileSync(path.join(source, 'test-cut.cjs'), build(marker));
	const copy = copyTree(source, path.join(base, 'copy'));
	const said = [];
	const { log } = console;
	console.log = (...parts) => said.push(parts.join(' '));
	try {
		const entries = new Map();
		const check = (name) => ({
			name,
			args: [`test-${name}.cjs`],
			script: `test-${name}.cjs`,
			seconds: 0
		});
		const lane = await openNodeLane({
			source,
			files: Object.keys(files),
			roots: [copy],
			checks: [check('cut'), check('sound')],
			tests: () => true,
			mutated: [FILE],
			coverage: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		const mutant = { file: FILE, paths: [FILE] };
		lane.annotate([mutant]);
		return {
			judges: lane.select(mutant.paths, { reach: 0 }).sort(),
			unrun: mutant.unrun,
			cached: [...entries.keys()].sort(),
			runs: fs.readFileSync(marker, 'utf8').split('\n').length - 1,
			said: said.join('\n')
		};
	} finally {
		console.log = log;
		dispose();
	}
}

test('a check whose report is cut once is run again and judges', async () => {
	const found = await opened((marker) => cut(marker, false, '{"result":[{"url":'));
	assert.deepEqual(found.judges, ['cut', 'sound']);
	assert.equal(found.runs, 2);
	assert.match(found.said, /cut: truncated coverage report coverage-1-1-0\.json/);
});

test('a check whose report stays cut is named and left out, not the others', async () => {
	// An empty file is the shortest cut.
	for (const text of ['{"result":[{"url":', '']) {
		const found = await opened((marker) => cut(marker, true, text));
		assert.deepEqual(found.judges, ['sound'], 'it never counts as reading nothing');
		assert.deepEqual(found.cached, ['sound'], 'nor is that kept for a later run');
		assert.deepEqual(found.unrun, ['cut (truncated coverage report)']);
		assert.equal(found.runs, 2, 'run again once, no more');
		assert.match(found.said, /ERROR cut: truncated coverage report .*left out/);
	}
});

test('a cut report names its kind wherever the error is printed', () => {
	// A log prints the error as text: its name says which failure it was.
	const cause = new SyntaxError('Unexpected end of JSON input');
	const error = new TruncatedCoverage('/tmp/coverage-1-1-0.json', cause);
	assert.equal(
		String(error),
		'TruncatedCoverage: truncated coverage report coverage-1-1-0.json (Unexpected end of JSON input)'
	);
	assert.equal(error.cause, cause);
});
