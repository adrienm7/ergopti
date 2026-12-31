// tools/test/mutation/tools/build/phone_runner.test.js

/**
 * ==============================================================================
 * MODULE: Android Suites Runner Tests
 * DESCRIPTION:
 * Runs run-tests.cjs ({ergoptia.android}/tools) with scripted programs: what Java, its
 * compiler and JaCoCo are given, what an earlier run left, and which results are red.
 *
 * ROOT CAUSE ENCODED:
 * This run decides whether a keyboard is published. A suite that gets another folder
 * finds no case and passes, and a record of the day before covers for a test of today.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const APP = 'ergoptia.android';
const FLOOR_FILE = `${APP}/tests/coverage.json`;
const HEAD = 'GROUP,PACKAGE,CLASS,BRANCH_MISSED,BRANCH_COVERED,LINE_MISSED,LINE_COVERED';
/** The packages whose coverage counts. */
const OURS = [
	...['keyboard', 'ergopti.dictionary', 'ergopti.taphold', 'ergopti.shortcuts'],
	'ergopti.workflows'
]
	.map((name) => `${name}.*`)
	.join(':');
/** One row of JaCoCo: a class, then its branches and its lines, missed and covered. */
const row = (name, ...counts) => `g,keyboard,${name},${counts.join(',')}`;
const table = (...rows) => `${[HEAD, ...rows].join('\n')}\n`;
const COVERED = table(row('Page', 10, 30, 10, 90), row('Row', 0, 0, 0, 100));
const FLOOR = { lines: 90, branches: 70, classes: {} };

/** A Java program that ends at once; what it writes is what the real one would. */
function child(end) {
	const made = new EventEmitter();
	made.stdout = new EventEmitter();
	made.stderr = new EventEmitter();
	setImmediate(() => made.emit('close', ...end));
	return made;
}

/** The programs of a run: each call, and the files the next step reads. */
function programs(box, { csv = COVERED, results = {}, ends = {} }) {
	const calls = [];
	const about = {};
	const run = (program, args, folder) => {
		calls.push([program, ...args]);
		if (program === 'jar') fs.writeFileSync(path.join(folder, 'classes.jar'), '');
		if (program !== 'node' || !args[0].endsWith('build-apk.cjs')) return;
		const { env } = about.process;
		about.watch = { options: env.NODE_OPTIONS, folder: env.ERGOPTI_READ_WATCH };
		const reads = Array.from({ length: 10 }, (_, i) => `known/${i}`);
		fs.writeFileSync(path.join(env.ERGOPTI_READ_WATCH, 'one.json'), JSON.stringify(reads));
	};
	const spawn = (program, args) => {
		calls.push([program, ...args]);
		const at = args.indexOf('keyboard.Suites');
		for (const suite of at < 0 ? [] : args.slice(at + 2))
			fs.writeFileSync(path.join(args[at + 1], suite), results[suite] ?? '1 0 0 1500');
		return child(ends[at < 0 ? 'engine' : 'worker'] ?? [0, null]);
	};
	const spawnSync = (program, args, options) => {
		calls.push([program, ...args]);
		about.report = options;
		box.plant('out/coverage.csv', csv);
		return { status: 0 };
	};
	return { calls, about, run, child_process: { spawn, spawnSync } };
}

/** The tool over a small application, whose earlier run left what `plant` puts there. */
function tool(t, options = {}) {
	const { args = [], main = true, plant = () => {}, floor = FLOOR, tests } = options;
	const box = sandbox(t);
	box.plant(FLOOR_FILE, floor);
	for (const [name, text] of Object.entries(tests ?? { OneTest: 'public class OneTest {}' }))
		box.plant(`${APP}/tests/unit/${name}.java`, text);
	box.plant(`${APP}/tests/pictures/Scenes.java`, 'class Scenes {}');
	box.plant('kept/sdk-1.jar');
	if (main) fs.mkdirSync(box.at('out'));
	plant(box);
	const world = programs(box, options);
	const process = fakeProcess({ argv: ['node', 'run-tests.cjs', ...args], env: {} });
	world.about.process = process;
	const files = {
		...{ api: ['api.jar'], coverage: ['agent.jar', 'reporter.jar'], test: ['t.jar', 'a-1.aar'] },
		sdk: [box.at('kept', 'sdk-1.jar')]
	};
	let ended;
	const { exports, console: said } = load(toolOf('android', 'run-tests.cjs'), {
		...{ main, process },
		fakes: {
			...{ fs, child_process: world.child_process, '#paths': box.paths },
			os: { tmpdir: () => box.at(), availableParallelism: () => 1 },
			[box.at('tools.lib', 'android-app.cjs')]: { reaches: () => true },
			'./libraries.cjs': { files: (use) => files[use], runTool: (start) => (ended = start()) },
			'./run-tool.cjs': { ANDROID: box.at(APP), OUT: box.at('out'), run: world.run },
			'./lint-app.cjs': { lint: () => {} },
			'./word-files.cjs': { refuse: () => {} }
		}
	});
	return { ...world, box, exports, said, ended };
}

const joined = (...parts) => parts.join(path.delimiter);

test('each suite gets the folders of the cases every system replays, and little memory', async (t) => {
	const { ended, box, calls } = tool(t);
	await ended;
	const out = (...parts) => box.at('out', ...parts);
	const jar = out('archives', 'a-1', 'classes.jar');
	const [tests, classes] = [out('test-classes'), out('classes')];
	const features = (...parts) => box.at('packages', 'features', ...parts);
	const agent = (name) =>
		`-javaagent:agent.jar=destfile=${out(`coverage-${name}.exec`)},includes=${OURS},inclnolocationclasses=true`;
	const java = calls.filter(([program]) => program === 'java');
	assert.deepEqual(java[0], [
		...['java', agent('suites-1'), '-XX:TieredStopAtLevel=1', '-XX:ReservedCodeCacheSize=240m'],
		...['--add-opens=java.base/java.io=ALL-UNNAMED', '-Xmx1g', '-XX:+UseSerialGC'],
		...['-Drobolectric.offline=true', `-Drobolectric.dependency.dir=${out('sdk')}`],
		...['-cp', joined(tests, classes, 't.jar', jar, 'api.jar')],
		`-Dergopti.dictionary=${box.at('dictionary.package')}`,
		`-Dergopti.words=${out('languages')}`,
		`-Dergopti.typing=${features('hotstrings', 'tests', 'common', 'unit')}`,
		`-Dergopti.touch=${features('touch-keyboard', 'tests', 'android', 'unit')}`,
		`-Dergopti.packages=${box.at('packages')}`,
		`-Dergopti.corpus=${box.at('ergoptia.shared', 'tests', 'corpus')}`,
		...['keyboard.Suites', out('queue'), 'OneTest']
	]);
	assert.deepEqual(java[1], [
		...['java', agent('engine'), '-cp', joined('api.jar', classes, tests), 'keyboard.EngineCheck'],
		box.at('layouts.registry')
	]);
	assert.deepEqual(java[2], [
		...['java', '-jar', 'reporter.jar', 'report', out('coverage-suites-1.exec')],
		...[out('coverage-engine.exec'), '--classfiles', classes, '--csv', out('coverage.csv')],
		...['--sourcefiles', box.at(APP, 'src'), '--html'],
		box.at('node_modules', '.cache', 'android-coverage')
	]);
});

test('the tests are compiled against this build, and its budgets checked last', async (t) => {
	const { ended, box, calls, about } = tool(t);
	await ended;
	const archive = box.at('out', 'archives', 'a-1', 'classes.jar');
	const by = (program) => calls.filter(([name]) => name === program).map((call) => call.slice(1));
	assert.deepEqual(by('jar'), [['--extract', '--file', 'a-1.aar', 'classes.jar']]);
	assert.deepEqual(by('javac'), [
		[
			...['-nowarn', '-encoding', 'UTF-8', '-d', box.at('out', 'test-classes')],
			...['-classpath', joined('t.jar', archive, 'api.jar', box.at('out', 'classes'))],
			path.join('tests', 'unit', 'OneTest.java'),
			path.join('tests', 'pictures', 'Scenes.java'),
			box.at('dictionary.package', 'tests', 'android', 'unit', 'ReplayLearnedCases.java')
		]
	]);
	assert.deepEqual(calls.at(-1)[0], 'node');
	assert.equal(about.report.encoding, 'utf8', 'what JaCoCo says of a failure is a text');
	const watcher = box.at('tools.test', 'lib', 'read-watch.cjs');
	assert.equal(about.watch.options, ` --require ${JSON.stringify(watcher)}`);
	assert.match(path.basename(about.watch.folder), /^ergopti-android-reads-/);
});

test('Robolectric reads the resources, the assets and the manifest of this build', async (t) => {
	const { ended, box } = tool(t);
	await ended;
	const out = (name) => box.at('out', name);
	assert.deepEqual(
		box.read('out/test-classes/com/android/tools/test_config.properties').split('\n'),
		[
			`android_merged_manifest=${out('AndroidManifest.xml')}`,
			`android_merged_assets=${out('assets')}`,
			`android_merged_resources=${out('res')}`,
			`android_resource_apk=${out('raw.apk')}`,
			...['android_custom_package=keyboard', '']
		]
	);
	assert.ok(fs.statSync(box.at('out', 'shots')).isDirectory(), 'the pictures have their folder');
});

test('nothing of an earlier run counts for this one', async (t) => {
	const stale = [
		...['queue/GoneTest', 'sdk/old.jar', 'test-classes/Gone.class'],
		...['coverage-suites-9.exec', 'coverage-engine.exec']
	];
	const { ended, box } = tool(t, {
		plant: (at) => {
			for (const name of [...stale, 'coverage-notes.exec', 'coverage-suites-9.exec.txt'])
				at.plant(`out/${name}`, 'old');
			at.plant('out/shots/kept.png', 'old');
		}
	});
	await ended;
	for (const name of stale) assert.ok(!fs.existsSync(box.at('out', name)), name);
	for (const name of ['coverage-notes.exec', 'coverage-suites-9.exec.txt', 'shots/kept.png'])
		assert.ok(fs.existsSync(box.at('out', name)), name);
});

test('read by another tool, it runs nothing, and gives a folder of the Android it runs', (t) => {
	const { exports, calls, box } = tool(t, { main: false });
	assert.deepEqual(calls, []);
	const folder = exports.sdkFolder();
	assert.equal(folder, box.at('out', 'sdk'));
	assert.equal(fs.readlinkSync(path.join(folder, 'sdk-1.jar')), box.at('kept', 'sdk-1.jar'));
});

test('a suite without a test, or that leaves one out, is no success', (t) => {
	const { exports, box } = tool(t, { main: false });
	const texts = { Good: '1 0 0 100000', None: '0 0 0 1', Left: '3 0 1 1', Two: '3 2 0 1' };
	for (const [name, text] of Object.entries(texts)) box.plant(`queue/${name}`, text);
	assert.deepEqual(exports.readQueue(box.at('queue'), [...Object.keys(texts), 'Gone']), {
		lines: [
			...['Good: 1 tests in 100.0 s', 'None: 0 tests in 0.0 s', 'Left: 3 tests in 0.0 s'],
			'Two: 3 tests in 0.0 s'
		],
		problems: [
			...['None has no test', 'Left leaves 1 out', 'Two: 2 of 3 failed', 'Gone did not finish']
		]
	});
});

test('a suite and a program that fail together are both told', async (t) => {
	const { ended } = tool(t, { results: { OneTest: '2 1 0 9' }, ends: { engine: [3, null] } });
	await assert.rejects(ended, { message: 'OneTest: 1 of 2 failed\nEngineCheck failed (3)' });
});

test('the longest suite starts first, counted in signs', async (t) => {
	const { ended, calls } = tool(t, {
		tests: { AccentTest: `// ${'é'.repeat(20)}`, PlainTest: `// ${'e'.repeat(25)}` }
	});
	await ended;
	const worker = calls.find((call) => call.includes('keyboard.Suites'));
	assert.deepEqual(worker.slice(-2), ['PlainTest', 'AccentTest']);
});

test('the classes of the resources are not ours, and a share keeps one decimal', (t) => {
	const { measured } = tool(t, { main: false }).exports;
	const csv = table(row('R', 9, 0, 9, 0), row('R.color', 9, 0, 9, 0), row('Rows', 1, 2, 1, 2));
	assert.deepEqual(measured(csv), { lines: 66.7, branches: 66.7 });
});

test('the class with most left comes first, its inner classes counted with it', async (t) => {
	const { exports } = tool(t, { main: false });
	const csv = table(
		...[row('Two', 0, 9, 2, 1), row('One', 1, 9, 0, 1), row('Four', 1, 0, 1, 0)],
		...[row('Four.Inner', 2, 0, 0, 5), row('Also', 1, 0, 0, 0)]
	);
	assert.deepEqual(
		exports.byClass(csv).map(({ name }) => name),
		['Four', 'Two', 'Also', 'One']
	);
	const { ended, said } = tool(t, { args: ['--classes'], csv: COVERED });
	await ended;
	assert.deepEqual(said.out.slice(1, 4), [
		'Class                          Lines            Branches',
		'Page                   90 % (90/100)        75 % (30/40)',
		'Row                  100 % (100/100)         100 % (0/0)'
	]);
});

test('a share may move a little with the time of day, and no more', (t) => {
	const { fallen } = tool(t, { main: false }).exports;
	const whole = (lines, branches = 75) => fallen(COVERED, { lines, branches, classes: {} });
	assert.deepEqual(whole(95.2), [], '95 % ran');
	assert.deepEqual(whole(95.3), ['lines: 95 %, at least 95.3 % before']);
	const page = (lines, branches) =>
		fallen(COVERED, { lines: 0, branches: 0, classes: { Page: { lines, branches } } });
	// Two of its hundred lines, and two of its forty branches, may run or not.
	assert.deepEqual(page(92, 80), []);
	assert.deepEqual(page(93, 81), [
		'Page lines: 90 %, at least 93 % before',
		'Page branches: 75 %, at least 81 % before'
	]);
});

test('a floor that is raised names each class in order, the untested one at nothing', async (t) => {
	const csv = table(row('Zed', 0, 0, 5, 0), row('Page', 0, 1, 0, 95));
	const { ended, box } = tool(t, { args: ['--raise'], csv });
	await ended;
	assert.equal(
		box.read(FLOOR_FILE),
		`${JSON.stringify(
			{
				...{ lines: 95, branches: 100 },
				classes: { Page: { lines: 100, branches: 100 }, Zed: { lines: 0, branches: 100 } }
			},
			null,
			'\t'
		)}\n`
	);
});
