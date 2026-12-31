// tools/test/mutation/tools/build/ios-simulator.test.js

/**
 * ==============================================================================
 * MODULE: iOS Keyboard On Simulators Tests
 * DESCRIPTION:
 * Runs run-simulator.mjs ({ergoptia.ios}/tools) with scripted simulators and a
 * scripted Xcode: what each simulator is asked, what is kept of it, what makes the
 * run red, and that every simulator made is taken away.
 *
 * ROOT CAUSE ENCODED:
 * An app that ended or a keyboard that stayed in memory shows on no screen. The run
 * must be red for it, go on with the next device, and leave what tells why.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';
import { promisify } from 'node:util';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const IOS = 'ergoptia.ios';
const OUT = `${IOS}/out`;
const APP = 'org.example.clavier';
const HEAP =
	' 1  48  48  WordService  Swift  Keyboard\n 2  96  48  KeyboardView  Swift  Keyboard\nother\n';
/** What a keyboard says of one opening over a ground, then of the keys typed there. */
const figures = (ground) =>
	['first', 'again'].map(
		(when) => `built in 70 ms
opening ${when} over ${ground}: 80 ms
memory two seconds later: 20480 KB, at most 30720 KB
pace of key: 3.0 ms, at most 9.5 ms, 5 times
pace of drawing: 1.2 ms, at most 4.0 ms, 9 times`
	);
const FIGURES = [...figures('color'), ...figures('picture')].join('\n');
/** What the app and its keyboard say of their folders, with the backups of iOS then without. */
const BACKUPS = [
	...['own.true.true', 'group.true.true', 'apart.false.false'],
	...['own.false.false', 'group.false.false', 'again.false.false']
]
	.map((said) => `backup.${said}`)
	.join('\n');
const LOG = `${FIGURES}\n${BACKUPS}`;
/** The modules of the tool that need no Mac run as they are. */
const LIBRARIES = ['ios-backups', 'ios-figures', 'ios-openings', 'ios-parts'];
const TYPING = 'testTypesForTheMeasures';
const TESTS = ['testWrites', TYPING, 'testLeavesTheBackupsOfIOS', 'testErases'];
const SWIFT = TESTS.map((name) => `\tfunc ${name}() {\n\t}\n`).join('');
/** What Xcode says of the tests it was asked. */
const passed = (args) =>
	args
		.filter((arg) => arg.startsWith('-only-testing:'))
		.map(
			(arg) => `Test Case '-[KeyboardUITests.KeyboardUITests ${path.posix.basename(arg)}]' passed`
		)
		.join('\n');
const PICTURES = [
	{
		attachments: [
			{ exportedFileName: 'a.png', suggestedHumanReadableName: 'iphone-first-page_0_A1.png' },
			{ exportedFileName: 'b.png', suggestedHumanReadableName: 'Screenshot_1.png' }
		]
	}
];

/**
 * The run; `answer` is asked first, with a command line and the device it names: a text,
 * an error to throw, or nothing. The clock only moves when a command or a wait says so.
 */
async function simulated(t, { argv = [], answer = () => undefined, reports, arch } = {}) {
	const box = sandbox(t);
	box.plant(`${OUT}/app-id.txt`, `${APP}\n`);
	box.plant(`${OUT}/shots/old.png`, 'from the last run');
	box.plant(`${IOS}/tests/ui/KeyboardUITests.swift`, SWIFT);
	for (const name of LIBRARIES.map((library) => `${library}.cjs`))
		box.plant(
			`tools.lib/${name}`,
			`module.exports = require(${JSON.stringify(repoPaths.abs('tools.lib', name))});`
		);
	for (const name of reports ?? [])
		box.plant(`Library/Logs/DiagnosticReports/${name}`, `report ${name}`);
	const calls = [];
	const clock = { now: 1000 };
	t.mock.method(Date, 'now', () => clock.now);
	const asked = (program, args) => {
		const line = [program, ...args].join(' ');
		calls.push(line);
		const own = answer(line, clock);
		if (own instanceof Error) throw own;
		return own ?? usual(line, args);
	};
	const usual = (line, args) => {
		if (line.startsWith('xcrun simctl create')) return `ID-${args.at(-1).split(' ')[0]}\n`;
		if (line.endsWith('launchctl list')) return `12 0 UIKitApplication:${APP}[ab]\n`;
		if (line.includes('log show') && line.includes('--start')) return LOG;
		if (line.startsWith('pgrep')) return '42\n';
		if (line.startsWith('sudo footprint')) return 'x\n  phys_footprint: 30 MB\n';
		if (line.startsWith('sudo heap')) return HEAP;
		if (line.startsWith('xcrun xcresulttool')) {
			fs.mkdirSync(args.at(-1));
			for (const name of ['a.png', 'b.png']) fs.writeFileSync(path.join(args.at(-1), name), name);
			fs.writeFileSync(path.join(args.at(-1), 'manifest.json'), JSON.stringify(PICTURES));
		}
		if (line.includes('-resultBundlePath')) {
			fs.mkdirSync(args.at(-1));
			return passed(args);
		}
		return line.startsWith('xcodebuild') ? 'built\n' : '';
	};
	const execFile = () => assert.fail('the output of Xcode is awaited');
	execFile[promisify.custom] = async (program, args, { timeout }) => {
		assert.ok(timeout > 0, 'a step that hangs must leave its log');
		return { stdout: asked(program, args), stderr: '' };
	};
	const real = Object.getOwnPropertyDescriptor(process, 'arch');
	if (arch) Object.defineProperty(process, 'arch', { ...real, value: arch });
	const said = await runModule(t, toolOf('ios', 'run-simulator.mjs'), {
		...{ argv, env: { GITHUB_STEP_SUMMARY: '' } },
		fakes: {
			'node:child_process': {
				...{ execFile, execFileSync: asked },
				spawnSync: (program, args) => ({ status: 0, stdout: asked(program, args) })
			},
			'node:os': { default: { homedir: () => box.at(), loadavg: () => [0.5], cpus: () => [{}] } },
			'node:timers/promises': { setTimeout: async (ms) => (clock.now += ms) },
			'#paths': { default: box.paths }
		}
	});
	Object.defineProperty(process, 'arch', real);
	// The figures come from a test of their own, after those of the keyboard.
	const tests = () => about('test-without-building').filter((line) => !line.includes(TYPING));
	const about = (part) => calls.filter((line) => line.includes(part));
	const read = (name) => box.read(`${OUT}/results/${name}`);
	return { ...said, code: said.code ?? 0, box, calls, about, tests, read };
}

test('the keyboard is tried on both devices, one after the other, then measured', async (t) => {
	const { error, code, calls, about, tests, out, box, read } = await simulated(t);
	assert.equal(error, undefined);
	assert.equal(code, 0);
	assert.match(calls[0], /^defaults write .* ConnectHardwareKeyboard -bool NO$/);
	assert.match(calls[1], /^xcodebuild build-for-testing /);
	assert.deepEqual(
		about('build-for-testing').map((line) => /-configuration (\w+)/.exec(line)[1]),
		['Debug', 'Release'],
		'the app is built once to be tried, and once to be measured'
	);
	assert.equal(tests().length, 2);
	for (const line of tests())
		assert.deepEqual(
			line.match(/(?<=KeyboardUITests\/)test\w+/g),
			TESTS.filter((name) => name !== TYPING),
			'each test, but the one that types for the figures'
		);
	const { mac, grounds } = JSON.parse(read('figures.json'));
	assert.ok(['Intel', 'Apple silicon'].includes(mac));
	assert.deepEqual(grounds.picture.memory, { rest: 20, last: 20, most: 30 });
	const [first, second] = ['ID-iPhone', 'ID-iPad'].map((id) =>
		calls.indexOf(`xcrun simctl delete ${id}`)
	);
	assert.ok(
		first > 0 &&
			first <
				calls.indexOf('xcrun simctl create Keyboard iPad Air 11-inch (M3) iPad Air 11-inch (M3)')
	);
	assert.ok(
		second < calls.findIndex((line) => line.includes('-configuration Release')),
		'the release build has the Mac for itself'
	);
	assert.equal(calls.lastIndexOf('xcrun simctl delete ID-iPhone'), calls.length - 1);
	const phone = about('ID-iPhone');
	assert.match(phone[0], /simctl bootstatus ID-iPhone -b$/);
	assert.match(phone[1], /simctl install ID-iPhone .*App\.app$/);
	assert.ok(phone[2].includes(`write -g AppleKeyboards -array ${APP}.keyboard fr_FR@sw`));
	assert.equal(
		phone.filter((line) => line.endsWith('AutomaticMinimizationEnabled -bool NO')).length,
		4,
		'on the simulator of the tests and on the one of the figures'
	);
	assert.deepEqual(
		about('screenshot')
			.slice(0, 3)
			.map((line) => path.basename(line)),
		['iphone-opening-15.png', 'iphone-opening-45.png', 'iphone-opening-90.png']
	);
	assert.deepEqual(fs.readdirSync(box.at(OUT, 'shots')), ['iphone-first-page.png']);
	assert.ok(out.includes('memory iphone-opened: phys_footprint: 30 MB'));
	assert.ok(out.some((line) => /WordService.*\n.*KeyboardView /.test(line)));
});

test('the build asks for the processor of the Mac, and slow steps say their time', async (t) => {
	for (const [arch, wanted] of [
		['arm64', 'arm64'],
		['x64', 'x86_64']
	]) {
		const { about, out } = await simulated(t, {
			...{ arch, argv: ['iphone'] },
			answer: (line, clock) => {
				if (line.includes('simctl install')) clock.now += 75_000;
				if (line.startsWith('xcodebuild build')) clock.now += 9_000;
			}
		});
		assert.ok(about('build-for-testing')[0].endsWith(` ARCHS=${wanted}`));
		assert.deepEqual(about('simctl create'), ['xcrun simctl create Keyboard iPhone 17 iPhone 17']);
		assert.ok(out.includes('simctl install: 75 s'));
		assert.ok(out.includes('build: 9 s'));
		assert.ok(!out.some((line) => line.startsWith('simctl launch:')), 'a quick one says nothing');
	}
});

/** An error as a program gives it. */
const failure = (more) => Object.assign(new Error('Command failed'), more);

test('a build that fails makes no simulator, and shows the errors once', async (t) => {
	for (const [killed, word] of [
		[false, 'failed'],
		[true, 'was stopped']
	]) {
		const stdout = 'x\na.swift: error: no such type\na.swift: error: no such type\n';
		const { error, err, about, read, box } = await simulated(t, {
			answer: (line) =>
				line.startsWith('xcodebuild')
					? failure({ stdout, stderr: 'late', killed, code: 65 })
					: undefined
		});
		assert.equal(error.message, `build ${word}, see ${box.at(OUT, 'results', 'build.log')}`);
		assert.equal(error.cause, 65);
		assert.deepEqual(err, ['a.swift: error: no such type']);
		assert.equal(read('build.log'), `${stdout}\nlate`);
		assert.deepEqual(about('simctl'), []);
	}
});

test('an app that ended while the keyboard opened is red, and the next device is tried', async (t) => {
	const { error, code, err, tests, read, calls } = await simulated(t, {
		reports: ['Keyboard-1.ips', 'App-2.ips', 'Other-3.ips'],
		answer: (line) => (line.endsWith('ID-iPhone launchctl list') ? 'nothing\n' : undefined)
	});
	assert.equal(error, undefined);
	assert.equal(code, 1);
	assert.match(err[0], /^iphone: the app ended while the keyboard was opening/);
	assert.deepEqual(
		tests().map((line) => /id=(\S+)/.exec(line)[1]),
		['ID-iPad']
	);
	assert.equal(read('iphone-Keyboard-1.ips.log'), 'report Keyboard-1.ips');
	assert.equal(read('ipad-App-2.ips.log'), 'report App-2.ips');
	assert.throws(() => read('iphone-Other-3.ips.log'));
	assert.ok(calls.includes('xcrun simctl delete ID-iPhone'));
});

test('tests that fail are red, and their pictures and the log are kept', async (t) => {
	const { code, err, box, read } = await simulated(t, {
		argv: ['iphone'],
		answer: (line) => {
			if (line.endsWith('read -g AppleKeyboards')) return failure();
			if (!line.includes('test-without-building')) return undefined;
			fs.mkdirSync(line.split(' ').at(-1));
			return failure({ stdout: 'Test case first failed\n', stderr: '' });
		}
	});
	assert.equal(code, 1);
	assert.equal(err[0], 'Test case first failed');
	assert.match(err[1], /^iphone: iphone failed, see .*iphone\.log$/);
	assert.deepEqual(fs.readdirSync(box.at(OUT, 'shots')), ['iphone-first-page.png']);
	const state = read('iphone-state.log').split('\n\n');
	assert.equal(state[1], 'defaults: Command failed', 'what is refused is told in its place');
	assert.equal(read('iphone-keyboard.log'), LOG);
});

test('a runner that gave up before the first test is started once more, a failed test never', async (t) => {
	const NONE = 'KeyboardUITests-Runner failed to initialize for UI testing\n';
	for (const [said, runs, code] of [
		[NONE, 2, 0],
		[`${NONE}Test Case 'first' failed\n`, 1, 1]
	]) {
		let first = true;
		const {
			code: ended,
			tests,
			read
		} = await simulated(t, {
			argv: ['ipad'],
			answer: (line) => {
				if (!line.includes('test-without-building') || !first) return undefined;
				first = false;
				return failure({ stdout: said, stderr: '' });
			}
		});
		assert.deepEqual([tests().length, ended], [runs, code]);
		if (runs > 1) assert.ok(read('ipad-not-begun.log').startsWith(NONE), 'its log is kept');
	}
});

test('figures that are missing are red', async (t) => {
	const { code, err } = await simulated(t, {
		argv: ['figures'],
		answer: (line) => (line.includes('--start') ? 'built in 70 ms\n' : undefined)
	});
	assert.equal(code, 1);
	assert.match(err[0], /^figures: no figure over a color for: first, again/);
});

test('a closed keyboard that is still in memory is red', async (t) => {
	const { code, err } = await simulated(t, {
		argv: ['ipad'],
		answer: (line) => (line.startsWith('sudo heap') ? HEAP.replace(' 1  48', ' 3  48') : undefined)
	});
	assert.equal(code, 1);
	assert.deepEqual(err, ['ipad: 3 closed keyboards are still in memory']);
});

test('a memory that is not measured is told, and is no red', async (t) => {
	const none = await simulated(t, {
		argv: ['ipad'],
		answer: (line) => (line.startsWith('pgrep') ? failure() : undefined)
	});
	assert.equal(none.code, 0);
	assert.deepEqual(none.err, [
		'memory ipad-opened: not measured, Command failed',
		'memory ipad-tested: not measured, Command failed'
	]);
	const empty = await simulated(t, {
		argv: ['ipad'],
		answer: (line) => (line.startsWith('sudo heap') ? 'no object\n' : undefined)
	});
	assert.equal(empty.code, 0);
});

test('a simulator that is never made is red, and none is asked anything', async (t) => {
	const { code, err, about } = await simulated(t, {
		argv: ['iphone'],
		answer: (line) => (line.includes('simctl create') ? failure() : undefined)
	});
	assert.equal(code, 1);
	assert.deepEqual(err, ['iphone: Command failed']);
	assert.equal(about('simctl').length, 1);
	assert.deepEqual(about('xcresulttool'), []);
});

test('a part no list names starts nothing', async (t) => {
	const { error, calls } = await simulated(t, { argv: ['iPhone 99'] });
	assert.match(error.message, /^no part « iPhone 99 »/);
	assert.deepEqual(calls, []);
});

test('a test Xcode did not run is red: it calls a name it does not know a success', async (t) => {
	const { code, err } = await simulated(t, {
		argv: ['ipad-1-of-3'],
		answer: (line) => (line.includes('test-without-building') ? 'Executed 0 tests\n' : undefined)
	});
	assert.equal(code, 1);
	assert.deepEqual(err, ['ipad-1-of-3: ipad-1-of-3: not run: testWrites']);
});

test('a folder iOS backs up otherwise than asked is red, and only the test that chooses must see both', async (t) => {
	const said = (log) => (line) => (line.includes('--start') ? log : undefined);
	const wrong = await simulated(t, {
		argv: ['ipad-1-of-3'],
		answer: said('backup.apart.true.false')
	});
	assert.equal(wrong.code, 1);
	assert.deepEqual(wrong.err, ['ipad-1-of-3: backups of iOS:\napart: taken is true, asked false']);
	const other = await simulated(t, { argv: ['ipad-1-of-3'], answer: said('') });
	assert.deepEqual([other.code, other.err], [0, []]);
	const chooses = await simulated(t, { argv: ['ipad-2-of-3'], answer: said('') });
	assert.equal(chooses.code, 1);
	assert.match(chooses.err[0], /^ipad-2-of-3: backups of iOS:\nown: never asked true\n/);
});

test('an opening that was lost is told, and what the system said around it is kept', async (t) => {
	const lost = `2026-12-30 14:40:00.000 Df App[41:c2] [${APP}:keyboard] a field waits for a keyboard`;
	const { code, out, read, about } = await simulated(t, {
		argv: ['ipad-1-of-3'],
		answer: (line) => {
			if (line.includes('--end')) return 'the whole system\n';
			return line.includes('--start') ? lost : undefined;
		}
	});
	assert.equal(code, 0, 'the tests say whether it mattered');
	assert.ok(
		out.includes(
			'ipad-1-of-3: 1 openings, 1 lost\nopening at 2026-12-30 14:40:00.000, iOS never asked for ours'
		)
	);
	assert.equal(read('ipad-1-of-3-lost.log'), 'the whole system');
	assert.match(about('--end')[0], /--start 2026-12-30 14:39:58 --end 2026-12-30 14:40:\d\d$/);
});
