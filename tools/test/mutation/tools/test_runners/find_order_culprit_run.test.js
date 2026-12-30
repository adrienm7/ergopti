// tools/test/mutation/tools/test_runners/find_order_culprit_run.test.js

/**
 * ==============================================================================
 * MODULE: The Search Of An Earlier Test At Fault, Its Command
 * DESCRIPTION:
 * What the command replays, when it says that the test is red alone or not red at
 * all, and the exit status of each answer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const SCRIPT = tool('test', 'find-order-culprit.cjs');
const DRIVER = repoPaths.abs('ergoptia.windows');
const RED = { file: 'unit/z.ahk', test: 'types' };
const SUITE = [
	{ file: 'unit/a.ahk', test: 'one' },
	{ file: 'unit/a.ahk', test: 'two' },
	{ file: 'unit/b.ahk', test: 'three' },
	RED,
	{ file: 'unit/z.ahk', test: 'after' }
];

/**
 * Runs the command over a suite whose test is red after some others.
 * @param {string[]} args The command line.
 * @param {function(string[]): string} state The state of the red test after these names.
 */
async function culprit(args, state, { tests = SUITE, fails } = {}) {
	const runs = [];
	const deadlines = [];
	const session = {
		desktops: ['the desktop'],
		disposed: 0,
		dispose: () => (session.disposed += 1)
	};
	let end;
	const over = new Promise((resolve) => (end = resolve));
	const process_ = fakeProcess({ argv: ['node', SCRIPT, ...args], exit: (code) => end(code) });
	const console_ = fakeConsole();
	load(SCRIPT, {
		main: true,
		process: process_,
		console: console_,
		fakes: {
			fs,
			'./lib/wine-host.cjs': { openSession: (count) => (assert.equal(count, 1), session) },
			'./lib/ahk-wine-ledger.cjs': {},
			'./run-ahk-wine-suite.cjs': {
				BATCH_FILES: 60,
				LISTED: 'listed',
				allFiles: (driver) => (
					assert.equal(driver, DRIVER),
					['unit/a.ahk', 'unit/b.ahk', 'unit/z.ahk']
				),
				async runFiles(...given) {
					if (fails) throw new Error('no desktop');
					const [on, desktop, folder, files, only, deadline, order] = given;
					assert.deepEqual(
						[on, desktop, folder],
						[session, 'the desktop', path.join(DRIVER, 'tests')]
					);
					deadlines.push(deadline);
					runs.push({ files, only: only?.map((one) => one.test) ?? null, order });
					const before = [];
					return {
						tests: (only ?? tests).map((one) => {
							const status = one.test === RED.test ? state([...before]) : 'pass';
							before.push(one.test);
							return { ...one, status };
						})
					};
				}
			}
		}
	});
	const code = await over;
	return {
		code,
		runs,
		deadlines,
		disposed: session.disposed,
		out: console_.out,
		err: console_.err
	};
}
const PROCESS = '--process=unit/a.ahk,unit/b.ahk,unit/z.ahk';
const ASKED = '--red=unit/z.ahk - types';
const after =
	(...names) =>
	(before) =>
		names.every((name) => before.includes(name)) ? 'fail' : 'pass';

test('the test at fault is named after the least it needs', async () => {
	const { code, runs, disposed, out } = await culprit([ASKED, PROCESS], after('two'));
	assert.deepEqual([code, disposed], [0, 1]);
	assert.deepEqual(runs[0], {
		files: ['unit/a.ahk', 'unit/b.ahk', 'unit/z.ahk'],
		only: null,
		order: undefined
	});
	assert.deepEqual(
		runs[1],
		{ files: runs[0].files, only: ['types'], order: 'listed' },
		'first alone'
	);
	assert.ok(runs.slice(1).every(({ only }) => only.at(-1) === 'types' && !only.includes('after')));
	assert.deepEqual(out, [
		'Replaying the 3 files of that process…',
		'  still red after 2 of the 3 tests before it',
		'  still red after 1 of the 3 tests before it',
		'Red after this test:',
		'  unit/a.ahk - two'
	]);
});

test('two tests that are both needed are both named', async () => {
	const { code, out } = await culprit([ASKED, PROCESS], after('one', 'three'));
	assert.equal(code, 0);
	assert.deepEqual(out.slice(-3), [
		'Red after these tests, all needed:',
		'  unit/a.ahk - one',
		'  unit/b.ahk - three'
	]);
});

test('a test that ends its process is red too', async () => {
	const { out } = await culprit([ASKED, PROCESS], (before) =>
		before.includes('one') ? 'abort' : 'pass'
	);
	assert.equal(out.at(-1), '  unit/a.ahk - one');
});

test('a test red alone has no one before it to blame', async () => {
	const { code, runs, out } = await culprit([ASKED, PROCESS], () => 'fail');
	assert.deepEqual([code, runs.length], [0, 2]);
	assert.equal(out.at(-1), 'The test is red alone: no other test is at fault.');
});

test('a test that is not red there is no answer', async () => {
	const said = 'The test is not red there: check the seed, the list and the checkout.';
	const green = await culprit([ASKED, PROCESS], () => 'pass');
	assert.deepEqual([green.code, green.runs.length, green.out.at(-1)], [1, 1, said]);
	const absent = await culprit(['--red=unit/z.ahk - other', PROCESS], () => 'fail');
	assert.deepEqual([absent.code, absent.out.at(-1)], [1, said]);
	const elsewhere = await culprit(['--red=unit/b.ahk - types', PROCESS], () => 'fail');
	assert.equal(elsewhere.code, 1, 'the file is the one that was named');
});

test('the message a report cut short still names the first test of the file', async () => {
	const { code } = await culprit(['--red=unit/a.ahk - tw', PROCESS], () => 'pass', {
		tests: SUITE
	});
	assert.equal(code, 1, 'the test is found, and is green');
	const first = await culprit(['--red=unit/z.ahk - typ', PROCESS], () => 'fail');
	assert.equal(first.code, 0);
});

test('without its process, the run is cut as it was, from the seed and the list', async (t) => {
	const { runs } = await culprit([ASKED, '--shuffle=4'], () => 'pass');
	assert.deepEqual([...runs[0].files].sort(), ['unit/a.ahk', 'unit/b.ahk', 'unit/z.ahk']);
	assert.equal(runs[0].order, 4);
	const list = path.join(temporary(t), 'list');
	fs.writeFileSync(list, 'unit/z.ahk\r\nunit/q.ahk\n\n');
	const listed = await culprit([ASKED, '--shuffle=4', `--files=${list}`], () => 'pass');
	assert.deepEqual([...listed.runs[0].files].sort(), ['unit/q.ahk', 'unit/z.ahk']);
});

test('a mistake or a host error ends with 2 and closes the session', async () => {
	const failed = await culprit([ASKED, PROCESS], () => 'pass', { fails: true });
	assert.deepEqual(
		[failed.code, failed.disposed, failed.err],
		[2, 1, ['find-order-culprit: no desktop']]
	);
	for (const [args, said] of [
		[['--red=unit/z.ahk', PROCESS], '--red needs "<file> - <test>", as the run printed it'],
		[['--red=unit/z.ahkx - y', PROCESS], '--red needs "<file> - <test>", as the run printed it'],
		[[PROCESS], '--red needs "<file> - <test>", as the run printed it'],
		[[ASKED, '--shuffle=0'], '--shuffle needs the seed of the run'],
		[[ASKED, '--shuffle=12x'], '--shuffle needs the seed of the run'],
		[[ASKED, '--shuffle=x12'], '--shuffle needs the seed of the run'],
		[[ASKED], '--shuffle needs the seed of the run'],
		[[ASKED, '--files='], 'unknown or incomplete option --files='],
		[[`x${ASKED}`], `unknown or incomplete option x${ASKED}`]
	]) {
		const { code, err, runs } = await culprit(args, () => 'pass');
		assert.deepEqual([code, err, runs], [2, [`find-order-culprit: ${said}`], []]);
	}
});

test('a run that hangs is ended after half an hour', async (t) => {
	t.mock.method(Date, 'now', () => 5000);
	const { deadlines } = await culprit([ASKED, PROCESS], () => 'fail');
	assert.deepEqual(deadlines, [1805000, 1805000]);
});

test('the first test of its process can be red alone', async () => {
	const { code, out } = await culprit([ASKED, PROCESS], () => 'fail', { tests: [RED] });
	assert.deepEqual([code, out.at(-1)], [0, 'The test is red alone: no other test is at fault.']);
});
