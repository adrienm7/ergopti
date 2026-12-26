// tools/test/mutation/tools/bench-ahk/bench-ahk-compare.test.js

/**
 * ==============================================================================
 * MODULE: Two-Checkout Benchmark Tests
 * DESCRIPTION:
 * dev/bench-ahk-compare.cjs with fake child processes: its command line,
 * the figures it reads, the order of its runs and the comparison it prints.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { load, fakeProcess, until } = loader;
const SCRIPT = 'dev/ahk/bench-ahk-compare.cjs';
const { parseArgs, median, readFigures, comparisonLines } = load(SCRIPT).exports;

test('the command line takes one baseline and a positive number of rounds', () => {
	assert.deepEqual(parseArgs(['base']), { baseline: path.resolve('base'), rounds: 6 });
	assert.deepEqual(parseArgs(['--rounds=1', 'base']), {
		baseline: path.resolve('base'),
		rounds: 1
	});
	const usage = { message: 'Usage: <baseline checkout> [--rounds=6]' };
	for (const args of [
		[],
		['a', 'b'],
		['--x'],
		['a', '--rounds=0'],
		['a', '--rounds=1.5'],
		['a', '--rounds=x'],
		['--rounds=2']
	])
		assert.throws(() => parseArgs(args), usage, JSON.stringify(args));
});

test('the median is the middle, or the mean of the two middles, of sorted figures', () => {
	const values = [10, 9, 100];
	assert.equal(median(values), 10);
	assert.deepEqual(values, [10, 9, 100], 'the list is not reordered');
	assert.equal(median([4, 1, 10, 2]), 3);
	assert.equal(median([7]), 7);
});

test('figures come from callback rows and from measured boots', () => {
	const timing = [
		'Pre-logger initialization took ~120 ms, then ~7 ms',
		'Prefix watcher started: +30 ms (total 45 ms)',
		'Boot complete in 900 ms',
		"Boot stage 'load' resources: wall=7.5 ms"
	];
	const output = [
		'plain text',
		' {"callback":"ignored"}',
		JSON.stringify({ callback: 'key', median_us: 3, p99_us: 9 }),
		JSON.stringify({ timing, warmup: true }),
		JSON.stringify({ timing, warmup: false }),
		JSON.stringify({ samples: 3 })
	].join('\r\n');
	assert.deepEqual(readFigures(output), [
		['key median us', 3],
		['key p99 us', 9],
		['boot to first key ms', 165],
		['boot to ready ms', 900],
		['load ms', 7.5]
	]);
});

test('a boot lacking a line gives only the figures it has', () => {
	const rows = [
		['Pre-logger initialization ~1 ms'],
		['Prefix watcher started: +3 ms (total 45 ms)'],
		['Pre-logger initialization', '~9 ms', 'Prefix watcher started: +3 ms (total 45 ms)']
	].map((timing) => JSON.stringify({ timing }));
	assert.deepEqual(readFigures(rows.join('\n')), []);
});

test('each figure is compared with the baseline, with its sign and count', () => {
	const before = new Map([
		['a', [10]],
		['b', [200]],
		['c', [5]]
	]);
	const after = new Map([
		['a', [12, 14, 13]],
		['b', [150]],
		['c', [5]],
		['d', [1.25]]
	]);
	assert.deepEqual(comparisonLines(before, after), [
		'a: 10.0 -> 13.0 (+30 %, n=3)',
		'b: 200.0 -> 150.0 (-25 %, n=1)',
		'c: 5.0 -> 5.0 (+0 %, n=1)',
		'd: 1.3 (not in the baseline)'
	]);
});

/**
 * Loads the script with fake runs and a fake configuration writer.
 * @param {string[]} args Its command line.
 * @param {(call: object) => object} [answer] What a child returns.
 */
function harness(args, answer) {
	const calls = [];
	const configs = [];
	const placed = [];
	const proc = fakeProcess({ argv: ['node', 'x', ...args] });
	const stubs = {
		'../lib/ahk-used-config.cjs': { writeUsedConfiguration: (...all) => configs.push(all) },
		'./place-baseline-scripts.cjs': { placeScripts: (checkout) => placed.push(checkout) },
		'node:child_process': {
			spawnSync: (command, argv, options) => {
				const call = { command, argv, options };
				calls.push(call);
				const figure = options.cwd === repoPaths.REPO_ROOT ? 20 : 10;
				return (
					answer?.(call) ?? {
						status: 0,
						stdout: argv[0].endsWith('keystroke.cjs')
							? JSON.stringify({ callback: 'k', median_us: figure, p99_us: figure })
							: JSON.stringify({ timing: [`Boot complete in ${figure * 10} ms`] })
					}
				);
			}
		}
	};
	return {
		calls,
		configs,
		placed,
		proc,
		loaded: (isMain) => load(SCRIPT, { stubs, process: proc, isMain })
	};
}

test('both sides run in turn, their order swapped, on one folder per side', () => {
	const run = harness(['base', '--rounds=3']);
	const { main, logs } = run.loaded(false);
	assert.equal(run.calls.length, 0, 'loading the module runs nothing');
	main();
	const base = path.resolve('base');
	const root = repoPaths.REPO_ROOT;
	const windows = repoPaths.rel('ergoptia.windows');
	const scratch = path.dirname(run.configs[0][0]);
	assert.ok(path.basename(scratch).startsWith('ergopti-compare-benchmark-'));
	assert.equal(path.dirname(scratch), os.tmpdir());
	assert.equal(fs.existsSync(scratch), false, 'the scratch folder is removed');
	assert.deepEqual(run.placed, [base], 'the baseline gets its bench scripts at their place');
	assert.deepEqual(run.configs, [
		[path.join(scratch, 'before'), path.join(base, windows)],
		[path.join(scratch, 'after'), path.join(root, windows)]
	]);
	assert.deepEqual(
		run.calls.map((call) => call.options.cwd),
		[base, base, root, root, root, root, base, base, base, base, root, root]
	);
	const tools = `${repoPaths.rel('tools', 'dev')}/ahk`;
	assert.equal(run.calls[0].command, '/fake/node');
	assert.deepEqual(run.calls[0].argv, [`${tools}/bench-ahk-keystroke.cjs`, '--rounds=2']);
	assert.deepEqual(run.calls[1].argv, [
		`${tools}/bench-ahk-startup.cjs`,
		`--config-dir=${path.join(scratch, 'before')}`,
		'--samples=3',
		'--menu-latency'
	]);
	assert.equal(run.calls[3].argv[1], `--config-dir=${path.join(scratch, 'after')}`);
	assert.deepEqual(run.calls[0].options, { cwd: base, encoding: 'utf8', maxBuffer: 67108864 });
	assert.deepEqual(logs, [
		[
			[
				'k median us: 10.0 -> 20.0 (+100 %, n=3)',
				'k p99 us: 10.0 -> 20.0 (+100 %, n=3)',
				'boot to ready ms: 100.0 -> 200.0 (+100 %, n=3)'
			].join('\n')
		]
	]);
});

test('a failed child is named with its reason, and the scratch folder is removed', () => {
	for (const [result, reason] of [
		[{ status: 1, stderr: 'boom' }, 'boom'],
		[{ status: null, error: new Error('ENOENT'), stderr: 'x' }, 'ENOENT']
	]) {
		const run = harness(['base'], () => result);
		const { main } = run.loaded(false);
		const tools = `${repoPaths.rel('tools', 'dev')}/ahk`;
		assert.throws(main, {
			message: `${tools}/bench-ahk-keystroke.cjs failed in ${path.resolve('base')}: ${reason}`
		});
		assert.equal(fs.existsSync(path.dirname(run.configs[0][0])), false);
	}
});

test('run as a script, an error is printed and fails the process', async () => {
	const run = harness([]);
	const { errors } = run.loaded(true);
	await until(() => errors.length === 1);
	assert.match(errors[0][0].message, /^Usage:/);
	assert.equal(run.proc.exitCode, 1);
	const ok = harness(['base', '--rounds=1']);
	const { logs } = ok.loaded(true);
	assert.equal(logs.length, 1);
	assert.equal(ok.proc.exitCode, undefined);
});
