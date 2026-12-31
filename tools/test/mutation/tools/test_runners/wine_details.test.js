// tools/test/mutation/tools/test_runners/wine_details.test.js

/**
 * ==============================================================================
 * MODULE: The Small Parts Of The Wine Suite
 * DESCRIPTION:
 * How a run's plan and results are joined line by line, which file is replayed,
 * what a completed kernel32 forwards, and how few runs a search of a culprit takes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const batches = require('../../../lib/wine-batch-results.cjs');
const { smallestCause } = require('../../../lib/order-culprit.cjs');
const { FORWARDS, OVERRIDE, completeKernel32 } = require('../../../lib/wine-kernel32.cjs');
const TESTS = `Z:\\r\\${repoPaths.rel('ergoptia.windows').replaceAll('/', '\\')}\\tests\\`;
const planned = (file, name) => `m\t${TESTS}unit\\${file}.ahk\t${name}`;

test('a plan is read whole, and a test without a result has no detail', () => {
	assert.deepEqual(batches.joinResults('\uFEFF', ''), [], 'a mark alone is an empty plan');
	assert.deepEqual(
		batches.joinResults(
			planned('a', 'one\ttwo'),
			'# duration_ms 1 2.5\nok 9 - x\n# duration_ms 2 1.0'
		),
		[{ file: 'unit/a.ahk', test: 'one\ttwo', status: 'unfinished', detail: '', ms: 2.5 }]
	);
	const [first, second] = batches.joinResults(
		`${planned('a', 'x')}\n${planned('a', 'y')}`,
		'# duration_ms 1 3.0\n'
	);
	assert.deepEqual([first.ms, second.ms], [3, null]);
});

const open = (file) => ({
	file: `unit/${file}.ahk`,
	test: 'x',
	status: 'unfinished',
	detail: '',
	ms: null
});
const died = (tests, output = '') => ({ tests, empty: false, status: 5, stopped: null, output });

test('the file whose test was running is replayed, whatever its place in the batch', () => {
	const batch = ['unit/a.ahk', 'unit/b.ahk', 'unit/c.ahk'];
	assert.equal(batches.sortBatch(batch, died([open('c'), open('a')])).culprit, 'unit/c.ahk');
	assert.equal(
		batches.sortBatch(batch, died([])).culprit,
		'unit/a.ahk',
		'nothing ran: the first one'
	);
	assert.equal(batches.sortBatch(batch, { ...died([]), empty: true }).culprit, null);
});

test('the last four hundred characters of a crash are quoted', () => {
	const { reason } = batches.sortBatch(['unit/a.ahk'], died([], `${'x'.repeat(500)}\n`));
	assert.equal(reason, `AutoHotkey exited 5 before the end: ${'x'.repeat(400)}`);
});

test('a file that crashed before it listed its tests is one abort', () => {
	assert.deepEqual(batches.abortedFile('unit/a.ahk', [], 'why'), {
		results: [
			{ file: 'unit/a.ahk', test: '(whole file)', status: 'abort', detail: 'why', ms: null }
		],
		unreached: []
	});
	const [one, two] = [open('a'), { ...open('a'), test: 'y' }];
	const { results } = batches.abortedFile(batches.E2E_RUNNER, [one, two], 'why');
	assert.deepEqual(
		results.map(({ status }) => status),
		['abort', 'abort']
	);
});

test('each name Wine lacks is forwarded to the one it extends', () => {
	const pairs = Object.entries(FORWARDS);
	assert.equal(pairs.length, 2);
	for (const [name, target] of pairs) assert.equal(target, `kernelbase.${name.replace(/Ex$/, '')}`);
	assert.equal(OVERRIDE, 'kernel32=n,b', 'the copy of the prefix, then the one of Wine');
});

test('a completed kernel32 no longer says that it is the one of Wine', () => {
	const file = '/prefix/kernel32.dll';
	const mark = 'Wine builtin DLL';
	const image = Buffer.alloc(0x80, 7);
	image.write(mark, 0x40);
	const wrote = [];
	const { exports } = load(tool('test', 'lib', 'wine-kernel32.cjs'), {
		fakes: {
			fs: { readFileSync: () => 'source', writeFileSync: (...given) => wrote.push(given) },
			'./pe-export-forwards.cjs': { addExportForwards: () => image }
		}
	});
	exports.completeKernel32(file);
	assert.equal(wrote[0][0], file);
	const wanted = Buffer.alloc(0x80, 7).fill(0, 0x40, 0x40 + mark.length);
	assert.deepEqual(wrote[0][1], wanted);
	assert.throws(() => exports.completeKernel32(file), {
		message: `${file} is not Wine's own kernel32`
	});
	assert.equal(typeof completeKernel32, 'function');
});

test('a copy another run deleted first is no error', () => {
	const removed = [];
	const { exports } = load(tool('test', 'lib', 'private-runners.cjs'), {
		process: fakeProcess({ pid: 5 }),
		fakes: {
			fs: {
				readdirSync: () => ['.ergopti_x_child_1_2_3.ahk'],
				existsSync: () => false,
				rmSync: (...given) => removed.push(given)
			}
		}
	});
	assert.deepEqual(exports.removeLeftRunners('/tests'), ['.ergopti_x_child_1_2_3.ahk']);
	assert.deepEqual(removed, [[path.join('/tests', '.ergopti_x_child_1_2_3.ahk'), { force: true }]]);
});

// Each run of the search is seconds of Wine: the plan of its questions is counted.
for (const [count, needed, runs] of [
	[16, [1], 5],
	[16, [1, 14], 41],
	[16, [3, 4, 12], 73],
	[9, [2, 3], 7]
])
	test(`the search among ${count} tests for ${needed} takes ${runs} runs`, async () => {
		let asked = 0;
		const found = await smallestCause(
			Array.from({ length: count }, (_, index) => index),
			async (kept) => {
				asked += 1;
				return needed.every((one) => kept.includes(one));
			}
		);
		assert.deepEqual([found, asked], [needed, runs]);
	});
