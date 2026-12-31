// tools/test/mutation/tools/build/android-run-tests.test.js

/**
 * ==============================================================================
 * MODULE: Android Suites Runner Tests
 * DESCRIPTION:
 * Runs run-tests.cjs ({ergoptia.android}/tools) with a scripted java: what is
 * compiled, which worker gets which suites, and each thing that makes the run red.
 *
 * ROOT CAUSE ENCODED:
 * This tool decides whether the application may ship. A suite nobody finished, a
 * coverage that fell or a build that reads an unknown file must stop it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import gate from '../../../../coverage/phones/gate.cjs';
import jacocoReport from '../../../../coverage/phones/jacoco.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const APP = 'ergoptia.android';
const HEAD = 'GROUP,PACKAGE,CLASS,BRANCH_MISSED,BRANCH_COVERED,LINE_MISSED,LINE_COVERED';
const COVERED = `${HEAD}\ng,keyboard,Page,10,30,10,90\ng,keyboard,Row,0,0,0,100\n`;
/** One line of Page.java no test runs, and one branch of another. */
const LINES = [
	'<sourcefile name="Page.java"><line nr="1" mi="0" ci="3" mb="0" cb="0"/>',
	'<line nr="2" mi="4" ci="0" mb="0" cb="0"/><line nr="3" mi="0" ci="4" mb="1" cb="1"/></sourcefile>'
].join('');
const PAGE = 'class Page {\n\tint gone = 1;\n\tif (x) y();\n}\n';
const FLOOR = { why: 'x', files: { 'Page.java': { lines: 1, branches: 2 } } };
const READS = Array.from({ length: 10 }, (_, i) => `known/${i}.json`);
const GOOD = '2 0 0 1500';
/** The questions the word engine answers, in as many parts as there are cores. */
const WORD_LINES = {
	CATALOG: 'catalog',
	wordLines: () => [],
	languageNames: () => ['fr=french'],
	inParts: (_, parts) => Array.from({ length: parts }, (_part, i) => `part ${i + 1} of ${parts}`)
};

/** The programs of the run, which leave what the real ones do. */
function programs(box, { reads = READS, ends = {}, queue = {}, csv = COVERED, jacoco = 0 }) {
	const asked = [];
	const calls = [];
	const run = (program, args, folder) => {
		calls.push([program, ...args]);
		if (program === 'jar') fs.writeFileSync(path.join(folder, 'classes.jar'), '');
		if (!args[0].endsWith('build-apk.cjs')) return;
		const { ERGOPTI_READ_WATCH: watched, NODE_OPTIONS: options } = world.process.env;
		// Nothing of what the application reads changes when it only reads the files of a release.
		if (world.process.argv.includes('--published')) return;
		assert.match(options, /--require ".*read-watch\.cjs"$/, 'the build itself is watched');
		fs.writeFileSync(path.join(watched, 'one.json'), JSON.stringify(reads));
	};
	const spawn = (program, args, options) => {
		calls.push([program, ...args]);
		assert.equal(options.env.MALLOC_ARENA_MAX, '2');
		const child = Object.assign(new EventEmitter(), {
			stdout: Object.assign(new EventEmitter(), { resume: () => {} }),
			stderr: new EventEmitter(),
			stdin: { end: (input) => input !== undefined && asked.push(input) }
		});
		const suites = args.indexOf('keyboard.Suites');
		const words = args.includes('ergopti.dictionary.ReplayContextCases');
		const name = words ? 'Words' : suites < 0 ? 'EngineCheck' : 'Worker';
		for (const suite of suites < 0 ? [] : args.slice(suites + 2)) {
			const text = queue[suite] ?? GOOD;
			if (text) fs.writeFileSync(path.join(args[suites + 1], suite), text);
		}
		setImmediate(() => {
			child.stdout.emit('data', Buffer.from(`${name} says\n`));
			child.stderr.emit('data', Buffer.from('a warning\n'));
			const end = ends[name] ?? [0, null];
			if (end instanceof Error) child.emit('error', end);
			else child.emit('close', ...end);
		});
		return child;
	};
	const spawnSync = (program, args) => {
		calls.push([program, ...args]);
		box.plant('out/coverage.csv', csv);
		box.plant('out/coverage.xml', LINES);
		return { status: jacoco, stderr: 'no class' };
	};
	const world = { calls, asked, run, child_process: { spawn, spawnSync } };
	return world;
}

/** The whole run in a sandbox; `args` are its options. */
function suites(t, { args = [], env = {}, floor = FLOOR, ...answers } = {}) {
	const box = sandbox(t);
	box.plant(`${APP}/tests/coverage.json`, floor);
	box.plant(`${APP}/tests/coverage-reasons.json`, { reasons: {}, files: {} });
	box.plant(`${APP}/src/keyboard/Page.java`, PAGE);
	for (const id of ['dictionary', 'tap_hold'])
		box.plant(`${id}.package/src/android/engine/notes.txt`, 'no source');
	const java = {
		ShortTest: 'public class ShortTest {}',
		// As long as the one above: the name then tells, so that two runs share them alike.
		EqualTest: 'public class EqualTest {}',
		LongTest: `public class LongTest {${' '.repeat(90)}}`,
		// It is short, and runs all that the class it extends holds.
		HeirTest: 'public class HeirTest extends Shared {}',
		Shared: `public abstract class Shared {${' '.repeat(200)}}`
	};
	for (const [name, text] of Object.entries(java))
		box.plant(`${APP}/tests/unit/${name}.java`, text);
	box.plant(`${APP}/tests/pictures/Scenes.java`, 'class Scenes {}');
	for (const name of ['sdk-1.jar', 'sdk-2.jar']) box.plant(`kept/${name}`);
	fs.mkdirSync(box.at('out'));
	const files = {
		...{ api: ['api.jar'], coverage: ['agent.jar', 'reporter.jar'], test: ['t.jar', 'x/a-1.aar'] },
		sdk: ['sdk-1.jar', 'sdk-2.jar'].map((name) => box.at('kept', name))
	};
	const world = programs(box, answers);
	world.process = fakeProcess({ argv: ['node', 'run-tests', ...args], env: { ...env } });
	const linted = [];
	const judged = t.mock.method(console, 'log', () => {});
	let ended;
	const { exports, console: said } = load(toolOf('android', 'run-tests.cjs'), {
		main: true,
		process: world.process,
		fakes: {
			...{ fs, child_process: world.child_process, '#paths': box.paths },
			os: { tmpdir: () => box.at(), availableParallelism: () => 2 },
			[box.at('tools', 'coverage', 'phones', 'jacoco.cjs')]: jacocoReport,
			[box.at('tools', 'coverage', 'phones', 'gate.cjs')]: gate,
			[box.at('tools.test', 'lib', 'word-lines.cjs')]: WORD_LINES,
			[box.at('tools.lib', 'android-app.cjs')]: { reaches: (file) => file.startsWith('known/') },
			'./libraries.cjs': { files: (use) => files[use], runTool: (main) => (ended = main()) },
			'./run-tool.cjs': { ANDROID: box.at(APP), OUT: box.at('out'), run: world.run },
			'./lint-app.cjs': { lint: () => linted.push(world.calls.length) },
			'./carried-files.cjs': {
				FOLDER: 'language-files',
				refuse: () => world.calls.push(['refuse'])
			}
		}
	});
	const places = () => judged.mock.calls.map(({ arguments: [line] }) => line);
	return { ...world, box, exports, said, linted, ended, places };
}

test('the suites run over the build, the longest first, one worker for each core', async (t) => {
	const { ended, calls, linted, box, said, process, asked } = suites(t);
	await ended;
	assert.deepEqual(
		calls.map(([program, first]) => [program, path.basename(first ?? '')]).slice(0, 4),
		[
			['refuse', ''],
			['node', 'build-apk.cjs'],
			['jar', '--extract'],
			['javac', '-nowarn']
		]
	);
	assert.equal(calls[1][2], '--test-key', 'the key of the owner signs no test');
	assert.deepEqual(linted, [2], 'the sources are linted once they are built');
	const archive = box.at('out', 'archives', 'a-1', 'classes.jar');
	const compiled = calls[3];
	assert.equal(
		compiled[compiled.indexOf('-classpath') + 1],
		['t.jar', archive, 'api.jar', box.at('out', 'classes')].join(path.delimiter)
	);
	assert.ok(compiled.includes(path.join('tests', 'unit', 'Shared.java')));
	assert.deepEqual(
		compiled.slice(-3).map((file) => path.basename(file)),
		['ReplayLearnedCases.java', 'ReplayContextCases.java', 'Measure.java']
	);
	const workers = calls.filter((call) => call.includes('keyboard.Suites'));
	assert.equal(workers.length, 2);
	for (const [i, worker] of workers.entries()) {
		assert.deepEqual(worker.slice(-4), ['HeirTest', 'LongTest', 'EqualTest', 'ShortTest']);
		assert.ok(worker[1].includes(`destfile=${box.at('out', `coverage-suites-${i + 1}.exec`)},`));
		assert.ok(worker.includes('-Drobolectric.offline=true'));
	}
	const report = calls.find((call) => call.includes('reporter.jar'));
	assert.deepEqual(
		report.filter((argument) => argument.endsWith('.exec')).map((file) => path.basename(file)),
		[
			...['coverage-suites-1.exec', 'coverage-suites-2.exec', 'coverage-engine.exec'],
			...['coverage-words-1.exec', 'coverage-words-2.exec']
		]
	);
	assert.deepEqual(
		asked,
		['part 1 of 2', 'part 2 of 2'],
		'the word engine answers what every system does'
	);
	assert.equal(path.basename(calls.at(-1)[1]), 'bench.cjs');
	assert.deepEqual(calls.at(-1).slice(2), ['--no-build', '--check']);
	assert.ok(said.out[0].includes('HeirTest: 2 tests in 1.5 s'));
	assert.equal(said.out[1], 'Coverage: 95 % of the lines, 75 % of the branches.');
	assert.ok(process.written.some((part) => String(part) === 'Worker says\na warning\n'));
	assert.deepEqual(box.json(`${APP}/tests/coverage.json`), FLOOR, 'a run alone raises nothing');
});

test('Robolectric finds the Android it runs and what it reads of the application', async (t) => {
	const { ended, box } = suites(t);
	await ended;
	assert.deepEqual(fs.readdirSync(box.at('out', 'sdk')).sort(), ['sdk-1.jar', 'sdk-2.jar']);
	const config = box.read('out/test-classes/com/android/tools/test_config.properties').split('\n');
	assert.ok(config.includes(`android_resource_apk=${box.at('out', 'raw.apk')}`));
	assert.ok(config.includes(`android_merged_manifest=${box.at('out', 'AndroidManifest.xml')}`));
});

test('--raise raises the floor and lowers the budgets', async (t) => {
	const { ended, box, calls } = suites(t, { args: ['--raise'] });
	await ended;
	assert.deepEqual(box.json(`${APP}/tests/coverage.json`), {
		why: 'x',
		files: { 'Page.java': { lines: 1, branches: 1 } }
	});
	assert.equal(calls.at(-1).at(-1), '--tighten');
});

test('--classes tells what is left in each class, the least tested first', async (t) => {
	const { ended, said } = suites(t, {
		args: ['--classes'],
		csv: `${COVERED}g,keyboard,Act,0,0,0,7\n`
	});
	await ended;
	const table = said.out.slice(2, 6).map((line) => line.split(/ {2,}/));
	assert.deepEqual(table, [
		['Class', 'Lines', 'Branches'],
		['Page', '90 % (90/100)', '75 % (30/40)'],
		['Act', '100 % (7/7)', '100 % (0/0)'],
		['Row', '100 % (100/100)', '100 % (0/0)']
	]);
});

test('--places tells each line no test runs', async (t) => {
	const { ended, places } = suites(t, { args: ['--places'] });
	await ended;
	assert.deepEqual(places().slice(0, 2), [
		'Page.java:2: int gone = 1;',
		'Page.java:3: (1) if (x) y();'
	]);
});

test('an option it does not know starts nothing', async (t) => {
	for (const args of [['--fast'], ['--raise', '--classes']]) {
		const { ended, calls } = suites(t, { args });
		await assert.rejects(ended, {
			message: 'usage: run-tests.cjs [--raise | --classes | --places | --published]'
		});
		assert.deepEqual(calls, []);
	}
});

test('a build that reads a file no gate knows is red, and so is a watch that saw nothing', async (t) => {
	const foreign = [...READS, 'node_modules/x/a.js', 'some/package.json', 'other/secret.json'];
	const kept = suites(t, { reads: foreign, env: { NODE_OPTIONS: '--no-warnings' } });
	await assert.rejects(kept.ended, {
		message: 'The build reads files android-app.cjs does not name: other/secret.json'
	});
	assert.deepEqual(kept.process.env, { NODE_OPTIONS: '--no-warnings' });
	assert.deepEqual(kept.linted, []);
	const blind = suites(t, { reads: READS.slice(1) });
	await assert.rejects(blind.ended, /The watch saw no read of the build/);
	assert.deepEqual(blind.process.env, {}, 'what follows is not watched');
	assert.deepEqual(
		fs.readdirSync(blind.box.at()).filter((name) => name.startsWith('ergopti-')),
		[]
	);
});

test('a worker or an engine that fails, and a suite nobody finished, are red', async (t) => {
	const { ended, calls } = suites(t, {
		ends: { Worker: [null, 'SIGKILL'], EngineCheck: [3, null] },
		queue: { LongTest: '', ShortTest: '2 1 0 9' }
	});
	await assert.rejects(ended, ({ message }) => {
		const lines = message.split('\n');
		assert.deepEqual(lines.slice(0, 2), ['LongTest did not finish', 'ShortTest: 1 of 2 failed']);
		assert.equal(lines.at(-1), 'EngineCheck failed (3)');
		assert.match(lines[2], /^Worker 1 was killed by the system/);
		return true;
	});
	assert.ok(!calls.some((call) => call.includes('reporter.jar')), 'nothing is measured of it');
	const alone = suites(t, { ends: { EngineCheck: [3, null] } });
	await assert.rejects(alone.ended, { message: 'EngineCheck failed (3)' });
	const silent = suites(t, { ends: { Words: [4, null] } });
	await assert.rejects(silent.ended, { message: 'Words 1 failed (4)\nWords 2 failed (4)' });
	const absent = suites(t, { ends: { EngineCheck: new Error('no java') } });
	await assert.rejects(absent.ended, { message: 'no java' });
});

test('a program stopped by another signal is named by it', (t) => {
	const { ended, exports } = suites(t, { args: ['?'] });
	ended.catch(() => {});
	assert.equal(exports.ending('Bench', null, 'SIGTERM'), 'Bench failed (SIGTERM)');
});

test('a coverage that fell or that JaCoCo did not give is red, and lowers no floor', async (t) => {
	const floor = { ...FLOOR, files: { 'Page.java': { lines: 0, branches: 2 } } };
	const fell = suites(t, { floor, args: ['--raise'] });
	await assert.rejects(fell.ended, {
		message:
			'Code no test runs: add the test, or say why none can in coverage-reasons.json\n' +
			'Page.java: no test runs 1 lines and 1 branches, 0 and 2 admitted\n' +
			'  2: int gone = 1;\n  3: if (x) y(); (1)'
	});
	assert.deepEqual(fell.box.json(`${APP}/tests/coverage.json`), floor);
	const silent = suites(t, { jacoco: 1 });
	await assert.rejects(silent.ended, { message: 'JaCoCo failed: no class' });
});

test('--published reads the files of a release, and nothing else', async (t) => {
	const env = { PHONE_FILES_FOLDER: '/files' };
	const { ended, calls, linted } = suites(t, { args: ['--published'], env });
	await ended;
	const workers = calls.filter((call) => call.includes('keyboard.Suites'));
	assert.deepEqual([...new Set(workers.map((call) => call.at(-1)))], ['PublishedFilesTest']);
	assert.ok(!calls.some((call) => call.includes('keyboard.EngineCheck')));
	assert.ok(!calls.some((call) => call.includes('reporter.jar')), 'no coverage is asked of it');
	assert.deepEqual(linted, []);
	const blind = suites(t, { args: ['--published'] });
	await assert.rejects(blind.ended, /PHONE_FILES_FOLDER is not set/);
	assert.deepEqual(blind.calls, []);
});
