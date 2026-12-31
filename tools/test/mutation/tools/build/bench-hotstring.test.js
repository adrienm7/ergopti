// tools/test/mutation/tools/build/bench-hotstring.test.js

/**
 * ==============================================================================
 * MODULE: Hotstring Benchmark Mutation Suite
 * DESCRIPTION:
 * Runs bench-hotstring.cjs ({tools.build}) with a scripted clock, random source and
 * in-memory baseline: the fixture registry, the scan, the statistics, both
 * gates and the baseline rules.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './lib/load-module.js';

const BASELINE = repoPaths.abs('tools.build', 'generators/bench-baseline.json');

/**
 * A clock under which iteration i lasts duration(i) nanoseconds.
 * @param {(i: number) => number} duration Latency of one measured scan.
 * @returns {object} A process.hrtime replacement.
 */
function clock(duration) {
	let calls = 0;
	let now = 0n;
	return {
		bigint() {
			if (calls % 2 === 1) now += BigInt(duration((calls - 1) / 2));
			calls++;
			return now;
		}
	};
}

/**
 * Runs the benchmark.
 * @param {object} [options] duration, baseline text, random source.
 * @returns {object} The loaded tool with its filesystem.
 */
function bench({ duration = () => 1000, baseline, random = () => 0 } = {}) {
	const fs = memoryFs(baseline === undefined ? {} : { [BASELINE]: baseline });
	const math = Object.create(Math);
	math.random = random;
	const tool = load('generators/bench-hotstring.cjs', {
		modules: { fs },
		math,
		hrtime: clock(duration),
		expose: [
			'tailCodepoint',
			'buildFixtureRegistry',
			'simulateScan',
			'percentile',
			'runBenchmark',
			'readBaseline',
			'writeBaseline'
		]
	});
	return { ...tool, fs };
}

const tool = bench();
const { tailCodepoint, simulateScan, percentile } = tool.internals;

test('the tail is the last code point', () => {
	assert.equal(tailCodepoint('abc'), 'c');
	assert.equal(tailCodepoint('a😀'), '😀');
	assert.equal(tailCodepoint(''), '');
	assert.equal(tailCodepoint(undefined), '');
});

test('the fixture holds 3300 triggers in a fixed order', () => {
	const { mappings } = tool.internals.buildFixtureRegistry();
	assert.equal(mappings.length, 3300);
	assert.deepEqual(mappings[0], {
		trigger: 'qd',
		triggerBytes: 2,
		tlen: 2,
		tail: 'd',
		seq: 1,
		auto: false,
		isWord: false
	});
	const at = (i) => mappings[i].trigger;
	assert.deepEqual(
		[at(43), at(44), at(45), at(70), at(719), at(720), at(3299)],
		['nb', 'aa', 'ab', 'ba', 'zz', 'aaa', 'vvvvvf']
	);
	const digest = crypto
		.createHash('sha256')
		.update(mappings.map((m) => m.trigger).join(' '))
		.digest('hex');
	assert.equal(digest.slice(0, 16), 'e0033e5eb4042880');
});

test('every bucket holds its tail, longest trigger first then insertion order', () => {
	const { byTail, mappings } = tool.internals.buildFixtureRegistry();
	assert.equal(byTail.size, 26);
	let total = 0;
	for (const [tail, bucket] of byTail) {
		total += bucket.length;
		for (const [i, entry] of bucket.entries()) {
			assert.equal(entry.tail, tail);
			assert.equal(entry.trigger.at(-1), tail);
			const next = bucket[i + 1];
			if (next)
				assert.ok(entry.tlen > next.tlen || (entry.tlen === next.tlen && entry.seq < next.seq));
		}
	}
	assert.equal(total, mappings.length);
});

test('a scan matches a trigger ending the buffer plus the keystroke', () => {
	const registry = {
		byTail: new Map([
			[
				'c',
				[
					{ trigger: 'zzzzc', triggerBytes: 5 },
					{ trigger: 'abc', triggerBytes: 3 }
				]
			]
		])
	};
	assert.equal(simulateScan(registry, 'ab', 'c'), true);
	assert.equal(simulateScan(registry, 'xxab', 'c'), true);
	assert.equal(simulateScan(registry, 'a', 'bc'), true);
	assert.equal(simulateScan(registry, 'b', 'c'), false);
	assert.equal(simulateScan(registry, 'abc', 'd'), false);
});

test('percentiles interpolate between neighbours', () => {
	assert.equal(percentile([], 50), 0);
	assert.equal(percentile([7], 99), 7);
	assert.equal(percentile([10, 20, 40], 0), 10);
	assert.equal(percentile([10, 20, 40], 50), 20);
	assert.equal(percentile([10, 20, 40], 75), 30);
	assert.equal(percentile([10, 20, 40], 25), 15);
	assert.equal(percentile([10, 20, 40], 100), 40);
});

/**
 * Runs the measurement on a spy registry, recording every scanned text.
 * @param {() => number} random Random source.
 * @returns {{tails: string[], texts: string[], results: object}} What was scanned.
 */
function measure(random) {
	const source = bench({ random });
	const tails = [];
	const texts = [];
	const registry = {
		byTail: {
			get(tail) {
				tails.push(tail);
				return [{ trigger: 'never-matching', triggerBytes: 0 }];
			}
		}
	};
	const real = String.prototype.endsWith;
	String.prototype.endsWith = function (search, ...rest) {
		if (search === 'never-matching') texts.push(String(this));
		return real.call(this, search, ...rest);
	};
	let results;
	try {
		results = source.internals.runBenchmark(registry);
	} finally {
		String.prototype.endsWith = real;
	}
	return { tails, texts, results };
}

test('the measurement warms up 200 scans then times 10000 random inputs', () => {
	const low = measure(() => 0);
	assert.equal(low.tails.length, 10200);
	assert.deepEqual([...new Set(low.tails)], ['a']);
	assert.deepEqual([...new Set(low.texts)], ['aa']);
	assert.equal(low.results.iterations, 10000);
	const high = measure(() => 0.9999999);
	assert.deepEqual([...new Set(high.texts)], [' '.repeat(21)]);
	const middle = measure(() => 0.5);
	// 1 + floor(0.5 × 20) characters and the keystroke, at the middle letter.
	assert.equal(middle.texts[0].length, 12);
	assert.equal(new Set(middle.texts[0]).size, 1);
});

// Latencies 100 ns to 1 ms, measured in reverse order.
const spread = (i) => (10000 - i) * 100;

test('a first run reports the statistics and writes the baseline', () => {
	const run = bench({ duration: spread });
	assert.deepEqual(run.out, [
		'=== Hotstring scan benchmark ===',
		'Building fixture registry (3300 triggers)…',
		'Registry built: 3300 mappings, 26 tail-char buckets.',
		`Running ${(10000).toLocaleString()} iterations…`,
		'\nResults:',
		'  min  : 0.0001 ms',
		`  p50  : ${(0.50005).toFixed(4)} ms`,
		'  p95  : 0.9500 ms',
		'  p99  : 0.9900 ms',
		'  max  : 1.0000 ms',
		'\nAbsolute gate: p95 0.9500 ms ≤ 5 ms  OK',
		'\nNo baseline found — writing new baseline.',
		`Baseline written to ${BASELINE}`
	]);
	assert.equal(run.exit, 0);
	assert.equal(run.fs.calls.writes.length, 1);
	const [{ file, data, encoding }] = run.fs.calls.writes;
	assert.equal(file, BASELINE);
	assert.equal(encoding, 'utf8');
	const stored = JSON.parse(data);
	assert.equal(data, `${JSON.stringify(stored, null, 2)}\n`);
	assert.deepEqual(Object.keys(stored), ['p50', 'p95', 'p99', 'min', 'max', 'iterations']);
	assert.equal(stored.min, 0.0001);
	assert.equal(stored.max, 1);
	assert.ok(Math.abs(stored.p50 - 0.50005) < 1e-9);
	assert.ok(Math.abs(stored.p95 - 0.950005) < 1e-9);
	assert.ok(Math.abs(stored.p99 - 0.990001) < 1e-9);
});

test('an unreadable baseline is replaced', () => {
	const run = bench({ baseline: '{' });
	assert.equal(run.fs.calls.writes.length, 1);
	assert.equal(run.exit, 0);
});

test('p95 may reach 5 ms and no more, whatever the baseline', () => {
	const at = bench({ duration: () => 5_000_000 });
	assert.equal(at.exit, 0);
	assert.ok(at.out.includes('\nAbsolute gate: p95 5.0000 ms ≤ 5 ms  OK'));
	const over = bench({ duration: () => 5_000_200, baseline: '{"p95":100}' });
	assert.equal(over.exit, 1);
	assert.deepEqual(over.err, ['\nFAIL: p95 5.0002 ms exceeds absolute limit of 5 ms.']);
	assert.deepEqual(over.fs.calls.writes, []);
});

const against = (p95) => bench({ duration: () => 3_000_000, baseline: `{"p95":${p95}}` });

test('p95 may regress 20 percent against the baseline and no more', () => {
	const limit = against(2.5);
	assert.equal(limit.exit, 0);
	assert.deepEqual(limit.out.slice(-2), [
		'\nRegression check: p95 +20.0% vs baseline (limit: 20%)  OK',
		'\nAll checks passed.'
	]);
	assert.deepEqual(limit.fs.calls.writes, []);
	const over = against(2);
	assert.equal(over.exit, 1);
	assert.deepEqual(over.err, [
		'\nFAIL: p95 regressed 50.0% vs baseline (2.0000 ms → 3.0000 ms). Threshold: 20%.'
	]);
	assert.deepEqual(over.fs.calls.writes, []);
});

test('an unchanged p95 keeps the baseline, a better one replaces it', () => {
	const same = against(3);
	assert.deepEqual(same.fs.calls.writes, []);
	assert.equal(same.out.at(-2), '\nRegression check: p95 +0.0% vs baseline (limit: 20%)  OK');
	const better = against(4);
	assert.equal(better.exit, 0);
	assert.deepEqual(better.out.slice(-2), [
		'\nImprovement: p95 improved 25.0% vs baseline — updating baseline.',
		'\nAll checks passed.'
	]);
	assert.equal(JSON.parse(better.fs.store.get(BASELINE)).p95, 3);
});

// triggerBytes is a UTF-8 length: « é » is two bytes and one string unit
test('a scan matches a trigger with characters beyond ASCII', () => {
	const registry = { byTail: new Map([['é', [{ trigger: 'é', triggerBytes: 2 }]]]) };
	assert.equal(simulateScan(registry, '', 'é'), true);
});

test('exactly the announced number of scans is timed', () => {
	const run = bench({ duration: (i) => (i < 10000 ? 1000 : 9_000_000_000) });
	const stored = JSON.parse(run.fs.store.get(BASELINE));
	assert.equal(stored.max, 0.001);
});

test('a missing or broken baseline reads as none', () => {
	const { fs, internals } = bench();
	fs.store.delete(BASELINE);
	assert.equal(internals.readBaseline(), null);
	fs.store.set(BASELINE, '{');
	assert.equal(internals.readBaseline(), null);
});
