// tools/test/push_gates/gate_order.test.cjs

/**
 * ==============================================================================
 * MODULE: Order And End Of The Gates Units
 * DESCRIPTION:
 * What runs before the other gates, what a run holds until its end, how a gate
 * stopped from outside is told from a red one, and which commit a native gate is
 * told it qualifies.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { test } = require('node:test');
const { runStaticFirst, staticPart, thenRelease } = require('../lib/static-gates.cjs');
const { sourceBoundEnvironment } = require('../lib/source-bound-gates.cjs');
const { INTERRUPTED_EXIT, wasInterrupted } = require('../lib/gate-interruption.cjs');
const { HANG_BOUND_MS } = require('../lib/hang-bound.cjs');
const { MEASURED_PREFIX, reportMeasured } = require('../lib/bound-measurements.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

const META = 'apps/x/tests/meta/test_a.lua';
const UNIT = 'apps/x/tests/unit/test_b.lua';

test('the static part is the formats, the checks of every change and the meta tests', () => {
	const gates = new Map([
		['linux', { files: [META], why: 'linux' }],
		['hs', { files: [UNIT, META], unscoped: ['x'] }],
		['ahk-encoding', { why: 'encoding' }],
		['format', { changedOnly: true }],
		['ahk-suite', { files: [META] }],
		['js', { checks: ['a', 'b'], why: 'js' }],
		['go-route-plan', {}]
	]);
	assert.deepEqual(
		[...staticPart(gates, ['a'])],
		[
			['format', { changedOnly: true }],
			['ahk-encoding', { why: 'encoding' }],
			['js', { checks: ['a'], why: 'js' }],
			['hs', { files: [META], unscoped: ['x'] }],
			['linux', { files: [META], why: 'linux' }]
		]
	);
});

test('a gate without a static part is left to the full run', () => {
	const part = (...gates) => [...staticPart(new Map(gates), ['a'])];
	assert.deepEqual(part(['hs', { files: [UNIT] }], ['linux', {}]), []);
	assert.deepEqual(part(['js', { why: 'the whole suite' }]), []);
	assert.deepEqual(part(['cross-cutting', { why: 'x' }]), [
		['cross-cutting', { why: 'x', checks: ['a'] }]
	]);
	assert.deepEqual(part(['cross-cutting', {}], ['js', { checks: [] }]), [
		['js', { checks: ['a'] }]
	]);
});

/** Runs the gates with an answer for each run, and keeps what each run was given. */
function ran(gates, isKept, answers) {
	const runs = [];
	const run = (selected) => {
		runs.push([...selected.keys()]);
		return answers[runs.length - 1];
	};
	return { runs, outcome: runStaticFirst(new Map(gates), { isKept, always: ['a'], run }) };
}

test('a static red ends the run, and a pass lets everything run', async (t) => {
	const log = t.mock.method(console, 'log', () => {});
	const gates = [
		['format', {}],
		['android', {}]
	];
	const all = ['format', 'android'];
	let done = ran(gates, true, [1]);
	assert.deepEqual([done.outcome, done.runs], [1, [['format']]]);
	assert.equal(log.mock.callCount(), 1);
	done = ran(gates, true, [0, 3]);
	assert.deepEqual([done.outcome, done.runs], [3, [['format'], all]]);
	done = ran(gates, true, [Promise.resolve(1)]);
	assert.deepEqual([await done.outcome, done.runs], [1, [['format']]]);
	done = ran(gates, true, [Promise.resolve(0), 3]);
	assert.deepEqual([await done.outcome, done.runs], [3, [['format'], all]]);
});

test('one run is enough without kept evidence, or without a static gate', (t) => {
	const log = t.mock.method(console, 'log', () => {});
	assert.deepEqual(ran([['format', {}]], false, [5]), { runs: [['format']], outcome: 5 });
	assert.deepEqual(ran([['android', {}]], true, [6]), { runs: [['android']], outcome: 6 });
	assert.equal(log.mock.callCount(), 0);
});

test('what a run holds is released once, at its end', async () => {
	let released = 0;
	const release = () => (released += 1);
	assert.equal(
		thenRelease(() => released, release),
		0
	);
	assert.equal(released, 1);
	const later = thenRelease(async () => released, release);
	assert.equal(released, 1, 'not before a later answer');
	assert.equal(await later, 1);
	assert.equal(released, 2);
	await assert.rejects(
		thenRelease(() => Promise.reject(new Error('later')), release),
		/later/
	);
	assert.equal(released, 3);
	assert.throws(
		() =>
			thenRelease(() => {
				throw new Error('at once');
			}, release),
		/at once/
	);
	assert.equal(released, 4);
});

test('a gate stopped from outside is not a red', () => {
	assert.equal(INTERRUPTED_EXIT, 130);
	for (const result of [
		{ status: null, signal: 'SIGTERM' },
		{ status: 130 },
		{ status: 137 },
		{ status: 143 },
		{ status: 0xc000013a }
	])
		assert.equal(wasInterrupted(result), true, JSON.stringify(result));
	for (const status of [0, 1, 2, 129, null])
		assert.equal(wasInterrupted({ status, signal: null }), false, String(status));
});

test('a native gate is told the commit it qualifies, whatever repository the hook names', (t) => {
	const repo = privateRepository(t);
	const head = repo.commit({ 'a.txt': 'a' });
	const saved = process.env.GIT_DIR;
	process.env.GIT_DIR = `${repo.root}/absent`;
	t.after(() => {
		if (saved === undefined) delete process.env.GIT_DIR;
		else process.env.GIT_DIR = saved;
	});
	for (const gate of [
		'linux-updater-temp-native',
		'linux-updater-archive-native',
		'linux-managed-http-native'
	])
		assert.deepEqual(sourceBoundEnvironment(gate, repo.root), {
			ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: head
		});
	assert.deepEqual(sourceBoundEnvironment('linux-nix-native', repo.root), {});
	assert.throws(() =>
		execFileSync('git', ['rev-parse', 'HEAD'], { cwd: repo.root, stdio: 'pipe' })
	);
});

test('a hang ends after ten minutes', () => {
	assert.equal(HANG_BOUND_MS, 10 * 60 * 1000);
});

test('a measured value is printed beside its bound, and must be a number', (t) => {
	const log = t.mock.method(console, 'log', () => {});
	reportMeasured('ratio', 1.26, 2);
	assert.deepEqual(log.mock.calls[0].arguments, ['MEASURED (bound input): ratio: 1.3 (bound 2)']);
	assert.equal(MEASURED_PREFIX, 'MEASURED (bound input):');
	for (const [value, bound] of [
		[Number.NaN, 2],
		[1, Infinity]
	])
		assert.throws(() => reportMeasured('ratio', value, bound), {
			message: `bound-measurements: ratio measured ${value} against bound ${bound}`
		});
});
