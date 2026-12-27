// tools/test/mutation/tools/mutation-lanes/node-lane-runs.test.js

/**
 * ==============================================================================
 * MODULE: Runs of the Node Lane
 * DESCRIPTION:
 * What one run of a check leaves for the next, how often a check is started,
 * how long its measure may take and what its recorded state depends on.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import { listNodeMutants } from '../../../../mutation/node-mutants.cjs';
import { copyTree, repository, write } from './lib/repository.js';

const SCRIPT = 'sample/sum.cjs';
const SOURCE = `'use strict';
module.exports = (a, b) => a + b;
`;
const LOAD = "require('./sample/sum.cjs')(1, 2);\n";
const EVALUATE = `const vm = require('node:vm');
const file = require('node:path').resolve('sample/sum.cjs');
vm.runInNewContext(require('node:fs').readFileSync(file, 'utf8'), { module: {} }, { filename: file });
`;
// Each start of a check, counted outside the copy.
const COUNT = "require('node:fs').appendFileSync('../runs', 'x');\n";
// Fails when an earlier run of it left its mark in the copy.
const ONCE = `const fs = require('node:fs');
if (fs.existsSync('left')) process.exit(1);
fs.writeFileSync('left', '');
`;

/** Runs a body over lanes on one small repository; `open` makes a lane. */
async function withRepository(checks, body) {
	const all = { [SCRIPT]: SOURCE, ...checks };
	const made = repository(all);
	const root = copyTree(made.source, path.join(made.base, 'w0'));
	const entries = new Map();
	const log = console.log;
	const said = [];
	const open = (options = {}) =>
		openNodeLane({
			source: made.source,
			files: Object.keys(all),
			roots: [root],
			checks: Object.keys(checks).map((name) => ({ name, args: [name], script: name, seconds: 0 })),
			tests: () => true,
			mutated: [SCRIPT],
			coverage: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			},
			...options
		});
	const runs = () => fs.readFileSync(path.join(made.base, 'runs'), 'utf8').length;
	try {
		console.log = (text) => said.push(text);
		await body({ ...made, root, open, entries, said, runs });
	} finally {
		console.log = log;
		made.dispose();
	}
}

const mutant = () => {
	const found = listNodeMutants(SOURCE).find(({ replacement }) => replacement === '-');
	return { ...found, file: SCRIPT, source: SOURCE, paths: [SCRIPT] };
};

test('a check just measured green is not run again before it judges', () =>
	withRepository({ 'a.cjs': `${COUNT}${LOAD}` }, async ({ open, runs }) => {
		const lane = await open();
		assert.equal(runs(), 1);
		await lane.judgeMutant(0, mutant(), ['a.cjs']);
		assert.equal(runs(), 2);
	}));

test('a check measured by an earlier run first passes alone, in a clean copy', () =>
	withRepository({ 'a.cjs': `${ONCE}${COUNT}${LOAD}` }, async ({ open, said, runs, root }) => {
		await open();
		const lane = await open();
		write(root, { left: '' });
		said.length = 0;
		assert.deepEqual(await lane.judgeMutant(0, mutant(), ['a.cjs']), {
			state: 'survived',
			tests: ['a.cjs']
		});
		assert.deepEqual(said, []);
		assert.equal(runs(), 3);
	}));

test('what one mutant left in the copy does not reach the next', () =>
	withRepository({ 'a.cjs': `${ONCE}${LOAD}` }, async ({ open }) => {
		const lane = await open();
		for (const turn of [1, 2])
			assert.equal((await lane.judgeMutant(0, mutant(), ['a.cjs'])).state, 'survived', `${turn}`);
	}));

test('a check that only evaluates is run once, the mutant on disk', () =>
	withRepository({ 'a.cjs': `// sum.cjs\n${COUNT}${EVALUATE}` }, async ({ open, runs }) => {
		const lane = await open();
		await lane.judgeMutant(0, mutant(), ['a.cjs']);
		assert.equal(runs(), 2);
	}));

test('the disk is put back before the next check reads it', () => {
	const reader = `if (!require('node:fs').readFileSync('sample/sum.cjs', 'utf8').includes('a + b'))
	process.exit(1);
`;
	const checks = { 'a.cjs': `// sum.cjs\n${EVALUATE}`, 'b.cjs': `${LOAD}${reader}` };
	return withRepository(checks, async ({ open }) => {
		const lane = await open();
		const verdict = await lane.judgeMutant(0, mutant(), ['a.cjs', 'b.cjs']);
		assert.deepEqual(verdict, { state: 'survived', tests: ['a.cjs', 'b.cjs'] });
	});
});

test('a measure never counts what the check before it executed', () =>
	withRepository({ 'a.cjs': LOAD, 'b.cjs': "const name = 'sum.cjs';\n" }, async ({ open }) => {
		const lane = await open();
		assert.deepEqual(lane.select([SCRIPT], mutant()), ['a.cjs']);
	}));

test('the first run of a check may take longer than the ceiling', () =>
	withRepository({ 'a.cjs': `${LOAD}setTimeout(() => {}, 4000);\n` }, async ({ open, entries }) => {
		await open({ ceiling: 3 });
		assert.equal(entries.get('a.cjs').over, undefined);
	}));

test('a check stopped for its time records no execution', () => {
	const hang = `require('node:child_process').execFileSync(process.execPath, ['-e', ${JSON.stringify(LOAD)}]);
setInterval(() => {}, 1000);
`;
	return withRepository({ 'a.cjs': hang }, async ({ open, entries }) => {
		await open({ ceiling: 2 });
		assert.equal(entries.get('a.cjs').over, 2000);
		assert.deepEqual(entries.get('a.cjs').scripts, {});
	});
});

test('the state of a check changes with the scripts it runs', () =>
	withRepository({ 'a.cjs': LOAD }, async ({ open, source }) => {
		const before = (await open()).hashOf('a.cjs');
		write(source, { [SCRIPT]: `${SOURCE}\n` });
		assert.notEqual((await open()).hashOf('a.cjs'), before);
	}));

test('a check that killed before is worth its time divided by one more than its kills', () =>
	withRepository({ 'a.cjs': LOAD }, async ({ open }) => {
		const lane = await open();
		lane.checks.clear();
		const scripts = { [SCRIPT]: { ranges: [[0, 100]] } };
		lane.checks.set('quick', { name: 'quick', ms: 100, scripts });
		lane.checks.set('deadly', { name: 'deadly', ms: 190, scripts });
		lane.kills.set('deadly', 1);
		assert.deepEqual(lane.select([SCRIPT], { reach: 5 }), ['deadly', 'quick']);
	}));
