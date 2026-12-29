// tools/test/mutation/tools/mutation/ahk-red-test-files.test.js

/**
 * ==============================================================================
 * MODULE: Chosen Test Files That Fail Without A Mutant
 * DESCRIPTION:
 * A red test judges nothing, and what only it could kill then looks like a hole
 * of the tests: the lane's report names its file, and a file that does not even
 * load is named itself, not the first one measured beside it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { Coverage } from '../../../../mutation/ahk-coverage.cjs';
import { AhkLane } from '../../../../mutation/ahk-lane.cjs';

const SUITE = 'suite';
const [RED, DEAD, GREEN] = ['red', 'dead', 'green'].map((name) => `${SUITE}/unit/test_${name}.ahk`);

/** A lane after measuring three files: one partly red, one wholly, one green. */
async function measuredLane() {
	const cache = new Map();
	const coverage = new Coverage({
		suite: SUITE,
		roots: [],
		cache,
		hashes: new Map(),
		killStates: (file) => file,
		each: async (items, job) => {
			for (const item of items) await job(item, 0);
		}
	});
	coverage.run = async (batch) => {
		coverage.noteFailing({ file: 'unit/test_red.ahk', test: 'broken', detail: 'why' });
		coverage.noteFailing({ file: 'unit/test_dead.ahk', test: 'only', detail: 'why' });
		const passing = [
			{ file: RED, test: 'good', ms: 1, reached: [] },
			{ file: GREEN, test: 'fine', ms: 1, reached: [] }
		];
		return { tests: passing.filter(({ file }) => batch.includes(file)), loading: [] };
	};
	await coverage.measure([RED, DEAD, GREEN], new Map(), []);
	return new AhkLane({ coverage, cache, session: { dispose() {} } });
}

/** What the lane prints while it is used. */
async function printed(use) {
	const lines = [];
	const log = console.log;
	console.log = (line) => lines.push(line);
	try {
		await use();
	} finally {
		console.log = log;
	}
	return lines.join('\n');
}

test('the report names each red file and how much of it is red', async () => {
	let lane;
	await printed(async () => (lane = await measuredLane()));
	const report = await printed(() => lane.dispose());
	assert.match(report, /2 chosen test file\(s\) fail without any mutant/);
	assert.match(report, /test_red\.ahk: 1 of 2 test\(s\) red: « broken »/);
	assert.match(report, /test_dead\.ahk: all 1 test\(s\) red: « only »/);
	assert.doesNotMatch(report, /test_green/);
});

test('a test found red only while the mutants are judged is in the report too', async () => {
	let lane;
	await printed(async () => (lane = await measuredLane()));
	const report = await printed(() => {
		lane.tell([{ file: GREEN, test: 'fine' }], new Map());
		lane.dispose();
	});
	assert.match(report, /test_green\.ahk: all 1 test\(s\) red: « fine »/);
});

test('a file that does not load is named, not the first one measured with it', async () => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-red-'));
	fs.mkdirSync(path.join(root, SUITE));
	const coverage = new Coverage({
		suite: SUITE,
		roots: [root],
		runner: { write: () => 'TEST_STATE_PUT_BACK := ProcessStatePutBack\n' }
	});
	coverage.record = async (_worker, _runner, files) => ({
		results: [],
		output: files.includes('unit/test_dead.ahk') ? 'test_dead.ahk (3) : ==> Missing operand.' : '',
		reached: { tests: new Map(), files: new Map(), loading: [], once: new Map() },
		outside: []
	});
	try {
		await printed(() =>
			assert.rejects(coverage.run([GREEN, DEAD], 0), {
				message: /^the coverage of unit\/test_dead\.ahk ran nothing without any mutant:/
			})
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});
