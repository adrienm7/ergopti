// tools/test/mutation/tools/build/phone_bench.test.js

/**
 * ==============================================================================
 * MODULE: Budgets Of The Android Keyboard Tests
 * DESCRIPTION:
 * Runs bench.cjs ({ergoptia.android}/tools) with scripted programs: what both benchmarks
 * are compiled from and started with, how its table is laid out, and where a budget
 * begins to be passed.
 *
 * ROOT CAUSE ENCODED:
 * The budgets hold a key to the time a finger leaves. Counted over the classes of the
 * day before, or with a limit read one unit too high, a slower keyboard is published.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const ANDROID = 'ergoptia.android';
const BUDGETS = `${ANDROID}/tests/budgets.json`;
const LISTED = ` 9  Defl:N  2048  50% 2026-01-01 00:00 0a1b2c3d  classes.dex\n`;
const PRINTED = { Bench: 'a key\tB\t102400\t2\t3\t9\n', Pages: 'questions\t\t3\t3\t3\t1\n' };
const HELD = { java: 21, slack: 10, most: { 'a key': 102400, questions: 3 } };
/** What makes a count the same from one run to the next. */
const COUNTED = [
	...['-XX:-DoEscapeAnalysis', '-XX:+UseSerialGC'],
	'-XX:MarkSweepAlwaysCompactCount=1'
];

/** The tool over these answers; nothing stands in out/ but the package. */
function bench(t, args = [], options = {}) {
	const { budgets = HELD, main = true, said = 'openjdk version "21.0.1"', stale = false } = options;
	const box = sandbox(t);
	box.plant(BUDGETS, budgets);
	box.plant('out/test.apk', 'x'.repeat(1024));
	if (stale) box.plant('out/bench-classes/Old.class', 'old');
	const calls = [];
	const beside = async (part, argv) => {
		calls.push([part, ...argv]);
		const out = argv.find((one) => one.startsWith('-Dbench.out=')).split('=')[1];
		fs.writeFileSync(out, PRINTED[part]);
		return '';
	};
	const spawnSync = (program, argv, { encoding } = {}) => {
		calls.push([program, ...argv]);
		assert.equal(encoding, 'utf8', 'what it says is a text');
		return program === 'java' ? { stderr: said } : { status: 0, stdout: LISTED };
	};
	let ended;
	const loaded = load(toolOf('android', 'bench.cjs'), {
		main,
		process: fakeProcess({ argv: ['node', 'bench.cjs', ...args] }),
		fakes: {
			...{ fs, child_process: { spawnSync }, '#paths': box.paths },
			'./libraries.cjs': { files: (use) => [`${use}.jar`], runTool: (start) => (ended = start()) },
			'./build-apk.cjs': { TEST_APK: 'test.apk' },
			'./run-tool.cjs': {
				OUT: box.at('out'),
				run: (program, argv) => calls.push([program, ...argv])
			},
			'./word-files.cjs': { refuse: () => {} },
			'./run-tests.cjs': {
				...{ CLASSES: 'classes', WORDS: '-Dwords', asJar: (file) => file, beside },
				classpath: (...entries) => entries.flat().join(':'),
				describeApp: (folder) => {
					assert.ok(!fs.existsSync(folder), 'no class of an earlier run');
				},
				sdkFolder: () => {}
			}
		}
	});
	return { ...loaded, box, calls, ended };
}

test('both benchmarks are compiled over this build, then run without the network', async (t) => {
	for (const stale of [true, false]) {
		const { ended, calls, box } = bench(t, [], { stale });
		await ended;
		const here = box.at('out', 'bench-classes');
		const java = (part) => [
			...[part, ...COUNTED, '-Drobolectric.offline=true'],
			...[`-Drobolectric.dependency.dir=${box.at('out', 'sdk')}`, '-Dwords'],
			...[`-Dbench.out=${box.at('out', `bench-${part}.tsv`)}`, '-cp'],
			...[`${here}:classes:test.jar:api.jar`, 'org.junit.runner.JUnitCore', `keyboard.${part}`]
		];
		assert.deepEqual(calls, [
			['node', repoPaths.abs(ANDROID, 'tools', 'build-apk.cjs'), '--test-key'],
			[
				...['javac', '-nowarn', '-encoding', 'UTF-8', '-d', here],
				...['-classpath', 'test.jar:api.jar:classes'],
				...['Bench', 'Pages', 'Where'].map((name) => path.join('tests', 'bench', `${name}.java`))
			],
			...[java('Bench'), java('Pages'), ['unzip', '-v', box.at('out', 'test.apk')]]
		]);
	}
});

test('--where asks for whole stacks', async (t) => {
	const { ended, calls } = bench(t, ['--no-build', '--where']);
	await ended;
	const [, first] = calls;
	assert.equal(first[1 + COUNTED.length], '-XX:FlightRecorderOptions=stackdepth=96');
});

test('the columns of the table stand under each other', async (t) => {
	const { ended, console: said, box } = bench(t, ['--no-build']);
	await ended;
	const name = (text) => text.padEnd(46);
	assert.deepEqual(said.out.slice(1, 3), [
		`${name('a key')}    100.0 KiB      0.0 KiB      0.0 KiB`,
		`${name('questions')}            3            3            3`
	]);
	box.plant('earlier.json', [{ name: 'a key', unit: 'B', median: 1024 }]);
	const compared = bench(t, ['--no-build', `--against=${box.at('earlier.json')}`]);
	await compared.ended;
	assert.deepEqual(compared.console.out.slice(1, 3), [
		`${name('a key')}      1.0 KiB    100.0 KiB      0.0 KiB      0.0 KiB`,
		`${name('questions')}            -            3            3            3`
	]);
});

test('what is saved holds each part of the package, counted once', async (t) => {
	const folder = sandbox(t);
	const { ended } = bench(t, ['--no-build', `--save=${folder.at('rows.json')}`]);
	await ended;
	const text = folder.read('rows.json');
	const rows = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(rows, null, '\t')}\n`);
	assert.deepEqual(rows.slice(2), [
		{ name: 'APK: code', unit: 'B', median: 2048, high: 2048, most: 2048, count: 1 },
		{ name: 'APK: whole file', unit: 'B', median: 1024, high: 1024, most: 1024, count: 1 }
	]);
});

test('a budget is held up to its slack, and a count up to itself', (t) => {
	const { over } = bench(t, [], { main: false }).exports;
	const row = (unit, median) => [{ name: 'it', unit, median }];
	const wrong = (rows, limit) => over(rows, { slack: 10, most: { it: limit } });
	assert.deepEqual(wrong(row('B', 1100), 1000), [], 'ten percent of slack');
	assert.deepEqual(wrong(row('B', 1101), 1000), ['it: 1.1 KiB, for 1.1 KiB at most']);
	assert.deepEqual(wrong(row('', 3), 3), []);
	assert.deepEqual(wrong(row('', 4), 3.9), ['it: 4, for 3.9 at most'], 'a question has none');
});

test('one thing over its budget is enough, and a lowered one is written as the others', async (t) => {
	const { ended } = bench(t, ['--no-build', '--check'], {
		budgets: { ...HELD, most: { questions: 2 } }
	});
	await assert.rejects(ended, {
		message: 'The keyboard costs more than its budget:\n  questions: 3, for 2 at most'
	});
	const lowered = bench(t, ['--no-build', '--tighten'], {
		budgets: { ...HELD, most: { questions: 9 } }
	});
	await lowered.ended;
	assert.equal(
		lowered.box.read(BUDGETS),
		`${JSON.stringify({ ...HELD, most: { questions: 3 } }, null, '\t')}\n`
	);
});

test('a Java that does not tell its version counts nothing', async (t) => {
	const { ended, calls } = bench(t, ['--check'], { said: 'command not found' });
	await assert.rejects(ended, { message: 'no version of Java in: command not found' });
	assert.deepEqual(calls, [['java', '-version']]);
	const { calls: none } = bench(t, [], { main: false });
	assert.deepEqual(none, [], 'read by another tool, it measures nothing');
});
