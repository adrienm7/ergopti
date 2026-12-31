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

import { copyTree, repository, write } from './lib/repository.js';
import { SCRIPT, SOURCE, openSumLane, subtraction } from './lib/sum-lane.js';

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
		openSumLane({ source: made.source, root, files: Object.keys(all), checks, entries }, options);
	const runs = () => fs.readFileSync(path.join(made.base, 'runs'), 'utf8').length;
	try {
		console.log = (text) => said.push(text);
		await body({ ...made, root, open, entries, said, runs });
	} finally {
		console.log = log;
		made.dispose();
	}
}

test('a check just measured green is not run again before it judges', () =>
	withRepository({ 'a.cjs': `${COUNT}${LOAD}` }, async ({ open, runs }) => {
		const lane = await open();
		assert.equal(runs(), 1);
		await lane.judgeMutant(0, subtraction(), ['a.cjs']);
		assert.equal(runs(), 2);
	}));

test('a check that fails once and then passes kills nothing', () => {
	const once = `const fs = require('node:fs');
const subtracted = require('./sample/sum.cjs')(1, 2) !== 3;
if (subtracted && !fs.existsSync('../once')) {
	fs.writeFileSync('../once', '');
	process.exit(1);
}
`;
	return withRepository({ 'a.cjs': once }, async ({ open, said }) => {
		const lane = await open();
		const { state } = await lane.judgeMutant(0, subtraction(), ['a.cjs']);
		assert.equal(state, 'survived');
		assert.equal(lane.kills.size, 0);
		const why = 'failed once with a mutant, then passed with the same one';
		assert.equal(said.at(-1), `  not believed, a.cjs: ${why}`);
	});
});

test('a check measured by an earlier run first passes alone, in a clean copy', () =>
	withRepository({ 'a.cjs': `${ONCE}${COUNT}${LOAD}` }, async ({ open, said, runs, root }) => {
		await open();
		const lane = await open();
		write(root, { left: '' });
		said.length = 0;
		assert.deepEqual(await lane.judgeMutant(0, subtraction(), ['a.cjs']), {
			state: 'survived',
			tests: ['a.cjs']
		});
		assert.deepEqual(said, []);
		assert.equal(runs(), 3);
	}));

test('what one mutant left in the copy does not reach the next', () =>
	withRepository({ 'a.cjs': `${ONCE}${LOAD}` }, async ({ open, said }) => {
		const lane = await open();
		said.length = 0;
		for (const turn of [1, 2])
			assert.equal(
				(await lane.judgeMutant(0, subtraction(), ['a.cjs'])).state,
				'survived',
				`${turn}`
			);
		assert.deepEqual(said, [], 'the check failed neither time');
	}));

test('a failure is confirmed in a clean copy', () => {
	const spoiled = `const fs = require('node:fs');
const subtracted = require('./sample/sum.cjs')(1, 2) !== 3;
if (subtracted && !fs.existsSync('left')) {
	fs.writeFileSync('left', '');
	process.exit(1);
}
`;
	return withRepository({ 'a.cjs': spoiled }, async ({ open }) => {
		const lane = await open();
		const { state } = await lane.judgeMutant(0, subtraction(), ['a.cjs']);
		assert.equal(state, 'killed', 'what the first run left did not hide the mutant');
	});
});

test('a check that only evaluates is run once, the mutant on disk', () =>
	withRepository({ 'a.cjs': `// sum.cjs\n${COUNT}${EVALUATE}` }, async ({ open, runs }) => {
		const lane = await open();
		await lane.judgeMutant(0, subtraction(), ['a.cjs']);
		assert.equal(runs(), 2);
	}));

test('the disk is put back before the next check reads it', () => {
	const reader = `if (!require('node:fs').readFileSync('sample/sum.cjs', 'utf8').includes('a + b'))
	process.exit(1);
`;
	const checks = { 'a.cjs': `// sum.cjs\n${EVALUATE}`, 'b.cjs': `${LOAD}${reader}` };
	return withRepository(checks, async ({ open, said }) => {
		const lane = await open();
		said.length = 0;
		const verdict = await lane.judgeMutant(0, subtraction(), ['a.cjs', 'b.cjs']);
		assert.deepEqual(verdict, { state: 'survived', tests: ['a.cjs', 'b.cjs'] });
		assert.deepEqual(said, [], 'the second check failed neither time');
	});
});

test('a measure never counts what the check before it executed', () =>
	withRepository({ 'a.cjs': LOAD, 'b.cjs': "const name = 'sum.cjs';\n" }, async ({ open }) => {
		const lane = await open();
		assert.deepEqual(lane.select([SCRIPT], subtraction()), ['a.cjs']);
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

test('a file is read once for its state: a lane judges the tree it opened', () =>
	withRepository({ 'a.cjs': LOAD }, async ({ open, source }) => {
		const lane = await open();
		const before = lane.fileHash(SCRIPT);
		write(source, { [SCRIPT]: `${SOURCE}\n` });
		assert.equal(lane.fileHash(SCRIPT), before);
	}));

test('a check left out after it was accepted no longer judges', () =>
	withRepository({ 'a.cjs': LOAD }, async ({ open }) => {
		const lane = await open();
		await lane.measure({ name: 'a.cjs', script: 'a.cjs', exclusive: true }, 0);
		assert.equal(lane.checks.has('a.cjs'), false);
		assert.deepEqual(lane.select([SCRIPT], subtraction()), []);
	}));

test('the state of a check changes with the fixture one of its scripts names', () => {
	const files = { 'a.cjs': `// fixtures/cases.csv\n${LOAD}`, 'fixtures/cases.csv': '1' };
	return withRepository(files, async ({ open, source }) => {
		const before = (await open()).hashOf('a.cjs');
		assert.equal((await open()).hashOf('a.cjs'), before);
		write(source, { 'fixtures/cases.csv': '2' });
		assert.notEqual((await open()).hashOf('a.cjs'), before);
	});
});
