// tools/test/mutation/tools/build/android-bench.test.js

/**
 * ==============================================================================
 * MODULE: Android Benchmark Tests
 * DESCRIPTION:
 * Runs bench.cjs ({ergoptia.android}/tools) with scripted benchmarks and a scripted
 * unzip: what is measured, what the table says, and when a budget is refused.
 *
 * ROOT CAUSE ENCODED:
 * The budgets keep the keyboard light. A benchmark that failed, a package without
 * its code or a count made with another Java must never read as « held ».
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const APP = 'ergoptia.android';
const BUDGETS = `${APP}/tests/budgets.json`;
const entry = (size, name) =>
	` ${size * 2}  Defl:N  ${size}  50% 2026-01-01 00:00 0a1b2c3d  ${name}`;
const LISTED = [
	'Archive:  raw.apk',
	entry(2048, 'classes.dex'),
	entry(100, 'assets/layouts/a.txt'),
	entry(200, 'assets/layouts/b.txt'),
	entry(50, 'assets/index.json'),
	entry(30, 'res/raw/x.kcm'),
	'--------  -------  ---                            -------'
].join('\n');
const PRINTED = {
	Bench: 'a key\tB\t1024\t2048\t4096\t9\na look\tms\t1.23456\t2\t3\t5\n',
	Pages: 'questions\t\t3\t3\t3\t1\n'
};
const HELD = { java: 21, slack: 10, most: { 'a key': 1000, questions: 4, 'APK: code': 2048 } };

/** The key a build of the tests signs its files with, as the tools write and compare it. */
const PAIR = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const KEY = {
	privateKey: PAIR.privateKey.export({ type: 'pkcs8', format: 'pem' }),
	publicKey: PAIR.publicKey.export({ type: 'spki', format: 'der' }).toString('base64')
};

/** The tool in a sandbox where the benchmarks print `printed`. */
function bench(t, args, answers = {}) {
	const { printed = PRINTED, listed = { status: 0, stdout: LISTED }, budgets = HELD } = answers;
	const { java = 21, failure = {} } = answers;
	const box = sandbox(t);
	box.plant(BUDGETS, budgets);
	box.plant('out/raw.apk', 'x'.repeat(3072));
	box.plant('out/complete.apk', 'x'.repeat(5120));
	box.plant('out/trial-key.pem', KEY.privateKey);
	const calls = [];
	const beside = async (part, argv) => {
		calls.push([part, ...argv]);
		const out = argv.find((one) => one.startsWith('-Dbench.out=')).slice('-Dbench.out='.length);
		assert.ok(!fs.existsSync(out), 'the figures of an earlier run are gone');
		if (printed[part]) fs.writeFileSync(out, printed[part]);
		return failure[part] ?? '';
	};
	const spawnSync = (program, argv) => {
		calls.push([program, ...argv]);
		return program === 'java' ? { stderr: `openjdk version "${java}.0.1"` } : listed;
	};
	for (const part of ['Bench', 'Pages']) box.plant(`out/bench-${part}.tsv`, 'old\tB\t1\t1\t1\t1');
	let ended;
	const { console: said } = load(toolOf('android', 'bench.cjs'), {
		main: true,
		process: fakeProcess({ argv: ['node', 'bench', ...args(box)] }),
		fakes: {
			...{ fs, child_process: { spawnSync }, '#paths': box.paths },
			'./libraries.cjs': { files: (use) => [`${use}.jar`], runTool: (main) => (ended = main()) },
			'./build-apk.cjs': {
				RAW_APK: 'raw.apk',
				withFiles: async (key) => {
					assert.equal(key, KEY.publicKey, 'it accepts the files signed for the tests');
					return 'complete.apk';
				}
			},
			'./run-tool.cjs': { OUT: box.at('out'), run: (...call) => calls.push(call.flat()) },
			'./carried-files.cjs': { TRIAL_KEY: 'trial-key.pem', refuse: () => calls.push(['refuse']) },
			'./run-tests.cjs': {
				...{ CLASSES: 'classes', PLACES: ['-Dwords'], asJar: (file) => file, beside },
				classpath: (...entries) => entries.flat().join(':'),
				describeApp: (folder) => calls.push(['describe', path.basename(folder)]),
				sdkFolder: () => calls.push(['sdk'])
			}
		}
	});
	return { box, calls, said, ended };
}

test('the application is built, then both benchmarks and its package are measured', async (t) => {
	const { ended, calls, said, box } = bench(t, () => []);
	await ended;
	const [refused, built, described, sdk, compiled, first, second] = calls;
	assert.deepEqual([refused, described, sdk], [['refuse'], ['describe', 'bench-classes'], ['sdk']]);
	assert.deepEqual([path.basename(built[1]), built[2]], ['build-apk.cjs', '--test-key']);
	assert.ok(compiled.includes(path.join('tests', 'bench', 'Where.java')));
	assert.deepEqual(first.slice(-2), ['org.junit.runner.JUnitCore', 'keyboard.Bench']);
	assert.equal(second.at(-1), 'keyboard.Pages');
	assert.ok(first.includes('-XX:-DoEscapeAnalysis'), 'or the counts move with the machine');
	for (const one of ['-XX:+UseSerialGC', '-XX:MarkSweepAlwaysCompactCount=1'])
		assert.ok(first.includes(one), 'or dead objects weigh as well');
	assert.ok(first.includes(`${box.at('out', 'bench-classes')}:classes:test.jar:api.jar`));
	assert.ok(!calls.flat().some((one) => /FlightRecord/.test(one)), 'nothing records it');
	const rows = said.out.map((line) => line.split(/ {2,}/));
	assert.deepEqual(rows, [
		['Columns: median, 95th percentile, worst.'],
		['a key', '1.0 KiB', '2.0 KiB', '4.0 KiB'],
		['a look', '1.235 ms', '2 ms', '3 ms'],
		['questions', '3', '3', '3'],
		['APK: code', '2.0 KiB', '2.0 KiB', '2.0 KiB'],
		['APK: assets/layouts', '0.3 KiB', '0.3 KiB', '0.3 KiB'],
		['APK: assets/index.json', '0.0 KiB', '0.0 KiB', '0.0 KiB'],
		['APK: resources', '0.0 KiB', '0.0 KiB', '0.0 KiB'],
		['APK: light', '3.0 KiB', '3.0 KiB', '3.0 KiB'],
		['APK: complete (fontless)', '5.0 KiB', '5.0 KiB', '5.0 KiB']
	]);
});

test('two versions are compared from what the first one saved', async (t) => {
	const saved = bench(t, (box) => ['--no-build', `--save=${box.at('first.json')}`]);
	await saved.ended;
	assert.ok(!saved.calls.some((call) => call.includes('--test-key')));
	const [key] = saved.box.json('first.json');
	assert.deepEqual(key, {
		...{ name: 'a key', unit: 'B', median: 1024, high: 2048, most: 4096, count: 9 }
	});
	const earlier = [{ ...key, median: 512 }];
	const compared = bench(t, (box) => {
		box.plant('earlier.json', earlier);
		return ['--no-build', `--against=${box.at('earlier.json')}`];
	});
	await compared.ended;
	const rows = compared.said.out.slice(0, 3).map((line) => line.split(/ {2,}/));
	assert.deepEqual(rows, [
		['Columns: median before, median, 95th percentile, worst.'],
		['a key', '0.5 KiB', '1.0 KiB', '2.0 KiB', '4.0 KiB'],
		['a look', '-', '1.235 ms', '2 ms', '3 ms']
	]);
});

test('--where records both benchmarks and tells the lines that cost', async (t) => {
	const { ended, calls, box } = bench(t, () => ['--no-build', '--where']);
	await ended;
	const settings = box.at('out', 'bench.jfc');
	const recording = (part) => box.at('out', `bench-${part}.jfr`);
	for (const part of ['Bench', 'Pages']) {
		const ran = calls.find(([name]) => name === part);
		const asked = `-XX:StartFlightRecording=settings=${settings},filename=${recording(part)}`;
		assert.ok(ran.includes(asked));
		const told = ['java', '-cp', box.at('out', 'bench-classes'), 'keyboard.Where'];
		assert.ok(calls.some((call) => String(call) === String([...told, recording(part), '25'])));
	}
	assert.match(box.read('out/bench.jfc'), /jdk\.ObjectAllocationSample/);
});

test('--check holds the budgets and --tighten lowers them', async (t) => {
	const held = bench(t, () => ['--no-build', '--check']);
	await held.ended;
	assert.equal(held.said.out.at(-1), 'Budgets: 3 held.');
	assert.deepEqual(held.box.json(BUDGETS), HELD);
	const lowered = bench(t, () => ['--no-build', '--tighten']);
	await lowered.ended;
	assert.deepEqual(lowered.box.json(BUDGETS), { ...HELD, most: { ...HELD.most, questions: 3 } });
	const gone = { ...HELD, most: { 'a key': 800, gone: 1 } };
	const costly = bench(t, () => ['--no-build', '--check'], { budgets: gone });
	await assert.rejects(costly.ended, {
		message:
			'The keyboard costs more than its budget:\n  a key: 1.0 KiB, for 0.9 KiB at most\n  gone: nothing measured it'
	});
	const kept = bench(t, () => ['--no-build', '--tighten'], { budgets: gone });
	await assert.rejects(kept.ended, /gone: nothing measured it/);
	assert.deepEqual(kept.box.json(BUDGETS), gone, 'a budget never rises');
});

test('another Java than that of the budgets counts nothing', async (t) => {
	const { ended, calls } = bench(t, () => ['--check'], { java: 17 });
	await assert.rejects(ended, /counted with Java 21; this one is 17/);
	assert.deepEqual(calls, [['refuse'], ['java', '-version']]);
});

test('a benchmark that failed or a package without its code is red', async (t) => {
	const failed = bench(t, () => ['--no-build'], { failure: { Pages: 'Pages failed (1)' } });
	await assert.rejects(failed.ended, { message: 'Pages failed (1)' });
	const reject = async (listed, message) =>
		assert.rejects(bench(t, () => ['--no-build'], { listed }).ended, message);
	await reject({ status: 9, stderr: 'no such file' }, { message: 'unzip failed: no such file' });
	await reject({ status: null, error: 'ENOENT' }, { message: 'unzip failed: ENOENT' });
	await reject({ status: 0, stdout: entry(5, 'res/a') }, /raw\.apk: no code was found in it$/);
});

test('an option that is not whole measures nothing', async (t) => {
	for (const option of ['--fast', '--save', '--check=yes']) {
		const { ended, calls } = bench(t, () => [option]);
		await assert.rejects(ended, /^Error: usage: bench\.cjs/);
		assert.deepEqual(calls, []);
	}
});
