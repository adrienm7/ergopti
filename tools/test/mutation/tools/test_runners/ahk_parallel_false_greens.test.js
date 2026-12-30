// tools/test/mutation/tools/test_runners/ahk_parallel_false_greens.test.js

/**
 * ==============================================================================
 * MODULE: What The Parallel Windows Runner May Not Call Green
 * DESCRIPTION:
 * A run that selected nothing, that had nothing to rerun, whose plan or processes
 * failed, or that lost one of two tests of one name, is no green run.
 *
 * ROOT CAUSE ENCODED:
 * The runner counted the tests that had no green result among the names it knew:
 * no name at all was « 0/0 green », the exit status of a process was printed and
 * never read, and one result was enough for every test of a name.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { SHARED_FILE, parallelSuite } from './lib/parallel_suite.js';

const named = (name, does) => ({ name, file: SHARED_FILE, does });

test('a suite whose tests all pass is green', (t) => {
	const { status, stdout, stderr } = parallelSuite(t, {
		tests: [named('one'), named('two')]
	}).run();
	assert.equal(status, 0, stderr);
	assert.match(stdout, /^2\/2 green/m);
});

test('a filter no test matches is refused', (t) => {
	const { status, stderr } = parallelSuite(t, { tests: [named('one')] }).run('--only=typo');
	assert.equal(status, 2);
	assert.match(stderr, /No test of the suite matches --only="typo"/);
});

test('a suite that registers no test is refused', (t) => {
	const { status, stderr } = parallelSuite(t, { tests: [] }).run();
	assert.equal(status, 2);
	assert.match(stderr, /The suite registers no test/);
});

test('failures cannot be rerun before a run found any', (t) => {
	const { status, stderr } = parallelSuite(t, { tests: [named('one')] }).run('--rerun-failures');
	assert.equal(status, 2);
	assert.match(stderr, /No ledger at .*run the suite first/);
});

test('a plan whose process failed is refused, even written', (t) => {
	const { status, stderr } = parallelSuite(t, { tests: [named('one')], planStatus: 3 }).run();
	assert.equal(status, 2);
	assert.match(stderr, /The suite produced no plan \(exit 3\)/);
});

test('a process that fails after its last green test is red', (t) => {
	const suite = parallelSuite(t, { tests: [named('one'), named('two')], endStatus: 5 });
	const { status, stdout } = suite.run('--workers=1');
	assert.equal(status, 1, stdout);
	assert.match(stdout, /^not ok - two the process ended with status 5 after its last test$/m);
});

test('a process that died in the second of two tests of one name leaves it red', (t) => {
	const suite = parallelSuite(t, { tests: [named('twin'), named('twin', 'die'), named('last')] });
	const { status, stdout } = suite.run('--workers=1');
	assert.equal(status, 1, stdout);
	assert.match(stdout, /^not ok - twin no result: the process ended with status 7$/m);
	assert.equal(suite.ledger().entries.last.status, 'ok', 'the test after it still runs');
});

test('the test a process died in is blamed, not the first of the list', (t) => {
	const suite = parallelSuite(t, { tests: [named('one'), named('two', 'die'), named('three')] });
	const { status, stdout } = suite.run('--workers=1');
	assert.equal(status, 1);
	assert.match(stdout, /^not ok - two /m);
	assert.deepEqual(
		Object.entries(suite.ledger().entries).map(([name, { status: is }]) => [name, is]),
		[
			['one', 'ok'],
			['two', 'not ok'],
			['three', 'ok']
		]
	);
});
