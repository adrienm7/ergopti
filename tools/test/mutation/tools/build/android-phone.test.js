// tools/test/mutation/tools/build/android-phone.test.js

/**
 * ==============================================================================
 * MODULE: Running Android Tests
 * DESCRIPTION:
 * Runs phone.cjs, measure-frames.cjs, measure-opening.cjs and lint-app.cjs
 * ({ergoptia.android}/tools) against a scripted adb and a scripted lint: what is
 * asked of the phone on each version of Android, and what makes a run red.
 *
 * ROOT CAUSE ENCODED:
 * These judge the application on a real Android. Each version answers in its own
 * way, and a tool that reads nothing of an answer passes every keyboard.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { adbLink } from './lib/phone-tools.js';

const script = (name) => repoPaths.rel('ergoptia.android', 'tools', name);
/** A wait that ends at once, and says how long it was asked. */
const waits = (slept) => ({ wait: (_, __, ___, ms) => slept.push(ms) });

/** A folder of this test alone. */
function scratch(t) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'phone-'));
	t.after(() => fs.rmSync(folder, { recursive: true }));
	return folder;
}

/**
 * phone.cjs with a phone that answers by the start of a command.
 * @param {Record<string, string|object|Function>} answers What it says, by command.
 */
function phone(answers = {}) {
	const asked = [];
	const slept = [];
	const spawnSync = (program, args, options) => {
		assert.equal(program, 'adb');
		assert.ok(options.timeout > 0, 'a frozen phone must not hold the run');
		const line = args.join(' ');
		asked.push(line);
		if (line === 'get-state') return { status: 0, stdout: Buffer.from('device\n') };
		if (line.endsWith('get global boot_count')) return { status: 0, stdout: Buffer.from('1\n') };
		const key = Object.keys(answers).find((start) => line.startsWith(start));
		if (line === 'get-state') return { status: 0, stdout: 'device\n' };
		if (line.endsWith('get global boot_count')) return { status: 0, stdout: '1\n' };
		const answer = typeof answers[key] === 'function' ? answers[key](line) : (answers[key] ?? '');
		return typeof answer === 'string'
			? { status: 0, stdout: Buffer.from(answer), stderr: '' }
			: { status: 1, stdout: '', stderr: '', ...answer };
	};
	const { exports } = load(script('phone.cjs'), {
		fakes: { fs, ...adbLink(spawnSync, repoPaths) },
		globals: { Atomics: waits(slept) }
	});
	return { ...exports, asked, slept };
}

test('a phone that refuses or is not there is an error that says why', () => {
	const { adb, tap, shell, asked } = phone({
		'shell bad': { stderr: 'not ', stdout: 'allowed' },
		'shell gone': { error: new Error('no adb') }
	});
	assert.throws(() => shell('bad', 'x'), { message: 'adb shell bad x failed (1): not allowed' });
	assert.throws(() => adb(['shell', 'gone']), { message: 'no adb' });
	tap({ x: 3, y: 4 });
	assert.equal(asked.at(-1), 'shell input tap 3 4');
});

test('what never comes is asked again, then named', () => {
	const { until, slept, WAIT_MS } = phone();
	let left = 3;
	assert.equal(
		until('It', () => --left === 0 && 'here'),
		'here'
	);
	assert.deepEqual(slept, [WAIT_MS, WAIT_MS]);
	assert.throws(() => until('The page', () => null), { message: 'The page never came' });
	assert.equal(slept.length, 22);
});

test('each version of Android turns and opens a page by its own command', () => {
	const of = (api) => phone({ 'shell getprop ro.build.version.sdk': `${api}\n` });
	const [old, recent] = [of(28), of(29)];
	old.turnTo(30, { rotation: '1' });
	recent.turnTo(31, { rotation: '1' });
	assert.equal(old.asked[0], 'shell settings put system user_rotation 1');
	assert.equal(recent.asked[0], 'shell wm user-rotation lock 1');
	old.openPage('Page');
	recent.openPage('Page');
	const page = `-n ${old.APP}.probe/probe.Page`;
	assert.equal(old.asked.at(-1), `shell am start ${page}`);
	assert.deepEqual(old.slept, [1500], 'it does not say when the page is there');
	assert.equal(recent.asked.at(-1), `shell am start -W ${page}`);
	assert.deepEqual(recent.slept, []);
});

test('the keyboard is chosen once Android lists it', () => {
	let asks = 0;
	const answers = {};
	const { SERVICE, OUT, choose, install, asked } = phone(answers);
	answers['shell ime list'] = () =>
		++asks < 3 ? 'other/.Keyboard\n' : `other/.Keyboard\n${SERVICE}\n`;
	install('app.apk');
	choose();
	assert.equal(asked[0], `install -r ${path.join(OUT, 'app.apk')}`);
	assert.deepEqual(asked.slice(-3), [
		'shell ime list -a -s',
		`shell ime enable ${SERVICE}`,
		`shell ime set ${SERVICE}`
	]);
	assert.equal(asks, 3);
});

test('what tells why a run is red is kept, also when one question is refused', (t) => {
	const folder = scratch(t);
	const read = (name) => fs.readFileSync(path.join(folder, name), 'utf8');
	const answers = {
		'shell date': '12-30 10:00:00.000\n',
		'logcat -d -T 12-30 10:00:00.000': 'the log',
		'exec-out screencap -p': 'picture',
		'shell dumpsys input_method': 'keyboards',
		'shell pidof': ' 42 \n',
		'shell debuggerd -b 42': 'stack',
		'shell cat': { stderr: 'no such file' }
	};
	const { keepStacks, keepWhy, listen, asked } = phone(answers);
	keepWhy(folder, listen());
	assert.deepEqual(['red.png', 'red-input_method.txt', 'logcat.txt'].map(read), [
		'picture',
		'keyboards',
		'the log'
	]);
	keepStacks(folder);
	assert.ok(asked.includes('shell kill -3 42'));
	assert.match(read('stacks.txt'), /\$ debuggerd -b 42\nstack\n\n/);
	assert.match(read('stacks.txt'), /\$ cat .*\nadb shell cat .* failed \(1\): no such file/);
	assert.match(read('stacks.txt'), /\$ dumpsys activity services /, 'the next ones are asked');
});

test('only a crash or a freeze of the keyboard counts', () => {
	const { APP, crashes } = phone();
	const red = ['E FATAL EXCEPTION: main', `F DEBUG: pid 1 >>> ${APP} <<<`, `E ANR in ${APP}`];
	const log = [
		...[red[0], `E Process: ${APP}, PID: 3`],
		...['E FATAL EXCEPTION: other', 'E Process: com.other, PID: 4'],
		...[red[1], 'F DEBUG: pid 2 >>> com.other <<<', red[2], 'E ANR in com.other'],
		'E FATAL EXCEPTION: last'
	].join('\n');
	assert.deepEqual(crashes(log), red);
});

const FRAMES = [
	'---PROFILEDATA---',
	'Flags,HandleInputStart,SyncQueued,',
	'0,1000000,3000000,',
	'1,1000000,90000000,',
	'0,1000000,9000000,',
	'---PROFILEDATA---',
	'Another table',
	'0,1000000,70000000,'
].join('\n');

/** measure-frames.cjs on a phone that answers, its folder of results in a scratch. */
function frames(t, { text = FRAMES, ticks = [100, 110], trim = '' } = {}) {
	const out = scratch(t);
	const typed = [];
	const stats = ticks.map((tick) => `42 (the keyboard) S ${'0 '.repeat(10)}${tick} 5 0`);
	const Phone = phone({
		'shell dumpsys gfxinfo': (line) => (line.endsWith('framestats') ? text : ''),
		'shell dumpsys meminfo': 'x\n   TOTAL PSS:   2048  TOTAL RSS: 9\n',
		'shell pidof': '42 43\n',
		'shell cat /proc/42/stat': () => stats.shift(),
		'shell am send-trim-memory': trim,
		'shell getprop': '34\n'
	});
	const loaded = () =>
		load(script('measure-frames.cjs'), {
			main: true,
			fakes: {
				fs,
				'./phone.cjs': { ...Phone, OUT: out },
				'./type-on-systems.cjs': {
					start: (prepare) => prepare() && 'state',
					type: (state, letters) => typed.push([state, letters.join('')])
				}
			}
		});
	const result = () => JSON.parse(fs.readFileSync(path.join(out, 'frames', 'result.json'), 'utf8'));
	return { loaded, result, typed, asked: Phone.asked };
}

test('the frames, the memory and the hidden keyboard are read of the phone', (t) => {
	const { loaded, result, typed, asked } = frames(t);
	loaded();
	assert.deepEqual(typed, Array(6).fill(['state', 'bonjour la ']));
	assert.ok(asked[0].startsWith('install -r ') && asked[0].endsWith('test.apk'));
	assert.deepEqual(result(), {
		api: 34,
		framesPerKey: 10 / 55,
		mainThreadMs: { median: 2, high: 8, most: 8 },
		memoryKiB: { shown: 2048, hidden: 2048, afterTrim: 2048 },
		processorWhileHiddenMs: 100
	});
});

test('no frame, or a hidden keyboard that works, is red; a refused trim is not', (t) => {
	assert.throws(frames(t, { text: 'nothing' }).loaded, {
		message: 'Android counted no frame of the keyboard'
	});
	const busy = frames(t, { ticks: [100, 121], trim: { stderr: 'refused' } });
	assert.throws(busy.loaded, { message: 'hidden for 20000 ms, it worked for 210 ms' });
	assert.equal(busy.result().memoryKiB.afterTrim, 'refused by this Android');
});

test('an answer without a memory is an error, on old and new Androids', (t) => {
	const { memoryOf } = frames(t).loaded().exports;
	assert.equal(memoryOf('a\n  TOTAL  512  1\n'), 512);
	assert.throws(() => memoryOf('No process found'), /dumpsys meminfo said: No process found/);
});

/** measure-opening.cjs, the keyboard noting these steps. */
function opening(t, told, carried) {
	const out = scratch(t);
	const Phone = phone();
	const loaded = load(script('measure-opening.cjs'), {
		main: true,
		process: fakeProcess(),
		console: { ...console, log: () => {}, table: () => {} },
		fakes: {
			fs,
			'./phone.cjs': { ...Phone, OUT: out },
			'./carried-files.cjs': {
				COMPLETE: 'complete',
				variant: () => (carried ? 'complete' : 'light')
			},
			'./measure-frames.cjs': {
				spread: (values) => ({ median: Math.min(...values), most: Math.max(...values) })
			},
			'./type-on-systems.cjs': { start: (prepare) => prepare(), ask: told }
		}
	});
	const file = path.join(out, 'opening', 'result.json');
	return { ...loaded, asked: Phone.asked, result: JSON.parse(fs.readFileSync(file, 'utf8')) };
}
const STEPS = 'created 0 1000;view 1000 3000;shown 3000 4000;drawn 4000 8000;';
const BESIDE = 'hotstrings 0 500;learned 0 600;';

test('an opening is measured once every step has ended', (t) => {
	// The keyboard answers nothing, then half of the steps, then all of them.
	const answers = [null, STEPS];
	const { result, asked } = opening(t, () => answers.shift() ?? STEPS + BESIDE);
	assert.deepEqual(result.afterInstall.mainThread, { median: 8, worst: 8 });
	assert.deepEqual(result.afterRestart.view, { median: 2, worst: 2 });
	assert.ok(!('wordsReadyAt' in result.afterInstall));
	assert.equal(asked.length, 2, 'the application is installed and emptied once');
	assert.match(asked[1], /^shell pm clear /);
	const words = opening(t, () => `${STEPS}${BESIDE}words 0 7000;`, true);
	assert.deepEqual(words.result.afterInstall.wordsReadyAt, { median: 7, worst: 7 });
	assert.throws(() => opening(t, () => STEPS + BESIDE, true), /step of the opening never came/);
});

const issue = (id, severity, file) =>
	`<issue\n id="${id}"\n severity="${severity}"\n message="Why ${id}"><location file="${file}"/></issue>`;

/** lint-app.cjs on a report, with the warnings each rule may keep. */
function lint(t, issues, left, args = []) {
	const root = scratch(t);
	const out = path.join(root, 'out');
	const sources = path.join('src', 'keyboard');
	for (const folder of [sources, 'out/gen/keyboard', 'tests'])
		fs.mkdirSync(path.join(root, folder), { recursive: true });
	fs.writeFileSync(path.join(root, sources, 'Key.java'), '');
	fs.writeFileSync(path.join(root, 'out/gen/keyboard/R.java'), '');
	const kept = path.join(root, 'tests', 'lint.json');
	fs.writeFileSync(kept, JSON.stringify({ why: 'x', warnings: left }));
	const ran = [];
	const run = (program, argv) => {
		ran.push([program, ...argv]);
		fs.writeFileSync(argv.at(-1), `<issues>${issues.join('')}</issues>`);
	};
	const go = () =>
		load(script('lint-app.cjs'), {
			main: true,
			process: fakeProcess({ argv: ['node', 'lint', ...args] }),
			fakes: {
				fs,
				'#paths': { abs: () => root },
				'./libraries.cjs': { files: (use) => [`${use}.jar`], runTool: (main) => main() },
				'./build-apk.cjs': { UBUNTU_SDK: '/sdk' },
				'./run-tool.cjs': { ANDROID: root, OUT: out, run }
			}
		}).console.out;
	const project = () => fs.readFileSync(path.join(out, 'lint-project.xml'), 'utf8');
	return { go, ran, project, kept: () => JSON.parse(fs.readFileSync(kept, 'utf8')) };
}

test('the lint reads every source, and keeps no more warnings than were left', (t) => {
	const warnings = [issue('Old', 'Warning', 'a/Key.java'), issue('Old', 'Warning', 'a/Key.java')];
	const held = lint(t, warnings, { Old: 2 });
	assert.deepEqual(held.go(), ['Android lint: no error, 2 known warning(s) left.']);
	assert.match(held.project(), /keyboard\/Key\.java"[^]*out\/gen\/keyboard\/R\.java"/);
	assert.ok(held.ran[0].includes('com.android.tools.lint.Main'));
	assert.throws(lint(t, warnings, { Old: 1 }).go, {
		message: 'Android lint refuses:\n  Key.java: Why Old [Old]\n  Key.java: Why Old [Old]'
	});
	assert.throws(lint(t, [issue('Bad', 'Fatal', 'a/Key.java')], { Bad: 9 }).go, /Why Bad \[Bad\]/);
	assert.throws(lint(t, [issue('Old', 'Warning', 'res/a.xml')], { Old: 1 }).go, {
		message: 'The lint named no Java file: it did not read the sources'
	});
});

test('--shrink writes what is left, never more', (t) => {
	const one = [issue('Old', 'Warning', 'a/Key.java'), issue('More', 'Warning', 'a/Key.java')];
	const many = lint(t, [...one, one[1]], { Old: 3, More: 1, Gone: 2 }, ['--shrink']);
	assert.throws(many.go, /Why More \[More\]/);
	assert.deepEqual(many.kept(), { why: 'x', warnings: { Old: 1, More: 1 } });
});
