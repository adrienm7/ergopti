// tools/test/mutation/tools/build/phone_simulator.test.js

/**
 * ==============================================================================
 * MODULE: iOS Simulators Commands Tests
 * DESCRIPTION:
 * Runs run-simulator.mjs ({ergoptia.ios}/tools) with scripted programs: every command
 * one device gets, in its order and with its limit, and the counts that make a run red.
 *
 * ROOT CAUSE ENCODED:
 * The only Mac that runs this is a hosted one, twenty minutes at a time. A wrong word
 * leaves the keyboard of Apple on the screen, and the tests then judge that one.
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
const MINUTE = 60_000;
const FIGURES_TOOL = JSON.stringify(repoPaths.abs('tools.lib', 'ios-figures.cjs'));
/** The Mac: one of Intel takes three times as long. */
const MAC = process.arch === 'arm64' ? { arch: 'arm64', slower: 1 } : { arch: 'x86_64', slower: 3 };
const HEAP = ' 1  48  48  WordService  Swift  Keyboard\n';

/** The run on one device; `lasts` says how long a command takes, `answer` replaces what it says. */
async function simulated(
	t,
	{ answer = () => undefined, lasts = () => 0, argv = ['iPad Air'] } = {}
) {
	const box = sandbox(t);
	box.plant(`${OUT}/app-id.txt`, `${APP}\n`);
	box.plant('tools.lib/ios-figures.cjs', `module.exports = require(${FIGURES_TOOL});`);
	const [calls, waits] = [[], []];
	const clock = { now: 5000 };
	t.mock.method(Date, 'now', () => clock.now);
	const usual = (line, args) => {
		if (line.startsWith('xcrun simctl create')) return 'ID\n';
		if (line.endsWith('launchctl list')) return `12 0 UIKitApplication:${APP}[ab]\n`;
		if (line.startsWith('pgrep')) return '42\n';
		if (line.startsWith('sudo footprint')) return '  phys_footprint: 30 MB\n';
		if (line.startsWith('sudo heap')) return HEAP;
		if (line.startsWith('xcrun xcresulttool')) {
			fs.mkdirSync(args.at(-1));
			fs.writeFileSync(path.join(args.at(-1), 'manifest.json'), '[]');
		}
		if (line.includes('-resultBundlePath')) fs.mkdirSync(args.at(-1));
		return line.startsWith('xcodebuild') ? 'built\n' : '';
	};
	const asked = (program, args, options = {}) => {
		const line = [program, ...args].join(' ');
		calls.push({ line, options });
		clock.now += lasts(line);
		const said = answer(line) ?? usual(line, args);
		if (said instanceof Error) throw said;
		return options.encoding === 'buffer' ? Buffer.from(said) : said;
	};
	const execFile = () => assert.fail('the output of Xcode is awaited');
	execFile[promisify.custom] = async (...call) => ({ stdout: asked(...call), stderr: '' });
	const said = await runModule(t, toolOf('ios', 'run-simulator.mjs'), {
		argv,
		fakes: {
			'node:child_process': {
				...{ execFile, execFileSync: asked },
				spawnSync: () => assert.fail('only the device of the figures ends a program')
			},
			'node:os': { default: { homedir: () => box.at(), loadavg: () => [0.5], cpus: () => [{}] } },
			'node:timers/promises': {
				setTimeout: async (ms) => {
					waits.push(ms);
					clock.now += ms;
				}
			},
			'#paths': { default: box.paths }
		}
	});
	const read = (name) => box.read(`${OUT}/results/${name}`);
	return { ...said, box, calls, waits, read, lines: calls.map(({ line }) => line) };
}

test('a device goes through the same commands each time, from its making to its end', async (t) => {
	const { error, code, lines, box, out } = await simulated(t);
	assert.equal(error, undefined);
	assert.equal(code, 0);
	const at = (...parts) => box.at(OUT, ...parts);
	const inside = (words) => `xcrun simctl spawn ID ${words}`;
	const write = (words) => inside(`defaults write ${words}`);
	const project = `-project ${at('Keyboard.xcodeproj')} -scheme App -derivedDataPath ${at('build')} -skipPackagePluginValidation`;
	const goesOn =
		'-IDEBuildingContinueBuildingAfterErrors=YES OTHER_SWIFT_FLAGS=$(inherited) -continue-building-after-errors';
	const typing = '-skip-testing:KeyboardUITests/KeyboardUITests/testTypesForTheMeasures';
	const shots = (seconds) =>
		`xcrun simctl io ID screenshot ${at('shots', `ipad-opening-${seconds}.png`)}`;
	const measure = [
		'pgrep -n -f Keyboard.appex/Keyboard',
		'sudo footprint -p 42',
		'sudo heap -s 42'
	];
	const result = at('results', 'ipad.xcresult');
	const recent = 'log show --style compact';
	const ours = `${APP}.keyboard`;
	assert.deepEqual(lines, [
		'defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool NO',
		`xcodebuild build-for-testing ${project} -configuration Debug -destination generic/platform=iOS Simulator ${goesOn} CODE_SIGN_IDENTITY=- ONLY_ACTIVE_ARCH=YES ARCHS=${MAC.arch}`,
		...['xcrun simctl create Keyboard iPad Air iPad Air', 'xcrun simctl bootstatus ID -b'],
		`xcrun simctl install ID ${at('build', 'Build', 'Products', 'Debug-iphonesimulator', 'App.app')}`,
		write(`-g AppleKeyboards -array ${ours} fr_FR@sw=AZERTY-French;hw=Automatic`),
		...[write('-g AppleKeyboardsExpanded -int 1'), write('-g AppleLanguages -array fr-FR')],
		write('-g AppleLocale -string fr_FR'),
		write(`com.apple.keyboard.preferences KeyboardLastUsed -string ${ours}`),
		write('com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO'),
		write('com.apple.Preferences AutomaticMinimizationEnabled -bool NO'),
		`xcrun simctl launch ID ${APP} -tries`,
		...[shots(15), shots(45), shots(90), inside('launchctl list'), ...measure],
		`xcodebuild test-without-building ${project} -destination id=ID ${typing} -resultBundlePath ${result}`,
		...measure,
		inside('pluginkit -m -v -p com.apple.keyboard-service'),
		...[inside('defaults read -g AppleKeyboards')],
		inside('defaults read com.apple.keyboard.preferences'),
		inside(`${recent} --last ${30 * MAC.slower}m --predicate subsystem == "${ours}"`),
		inside(
			`${recent} --info --last ${30 * MAC.slower}m --predicate process == "Keyboard" OR eventMessage CONTAINS "${ours}"`
		),
		`xcrun xcresulttool export attachments --path ${result} --output-path ${result}-pictures`,
		'xcrun simctl delete ID'
	]);
	assert.ok(out.includes('iPad Air: ID'), 'the log names the device');
});

test('each step has its limit, and room for all it says', async (t) => {
	const { calls } = await simulated(t);
	const of = (words) => calls.find(({ line }) => line.includes(words)).options;
	const command = { encoding: 'utf8', maxBuffer: 2 ** 28, killSignal: 'SIGKILL' };
	const env = { ...process.env, TEST_RUNNER_SLOWER: String(MAC.slower) };
	assert.deepEqual(of('simctl install'), { ...command, timeout: 8 * MINUTE });
	assert.deepEqual(of('simctl bootstatus'), { ...command, timeout: 15 * MINUTE });
	assert.deepEqual(of('build-for-testing'), {
		maxBuffer: 2 ** 28,
		timeout: 10 * MINUTE * MAC.slower,
		env
	});
	assert.deepEqual(of('test-without-building'), {
		maxBuffer: 2 ** 28,
		timeout: 22 * MINUTE * MAC.slower,
		env
	});
	assert.deepEqual(of('sudo heap'), { encoding: 'utf8', timeout: MINUTE });
});

test('the screen is pictured at its time, however long the picture before took', async (t) => {
	const { waits } = await simulated(t, {
		lasts: (line) => (line.includes('opening-15') ? 35_000 : 0)
	});
	assert.deepEqual(waits, [15_000, 0, 40_000]);
});

test('a step tells its time from five seconds, in whole seconds', async (t) => {
	const times = { install: 1_500_000, launch: 5000, create: 4000 };
	const { out } = await simulated(t, {
		lasts: (line) => {
			if (line.startsWith('xcodebuild build')) return 1_500_000;
			return times[/^xcrun simctl (\w+)/.exec(line)?.[1]] ?? 0;
		}
	});
	const told = out.filter((line) => /^(?:simctl \w+|build): \d+ s$/.test(line));
	assert.deepEqual(told, ['build: 1500 s', 'simctl install: 1500 s', 'simctl launch: 5 s']);
});

test('what Xcode and the memory said is kept', async (t) => {
	const { read } = await simulated(t);
	assert.equal(read('build.log'), 'built\n');
	assert.equal(read('memory-opened.log'), '  phys_footprint: 30 MB\n');
	assert.equal(read('heap-tested.log'), HEAP);
});

test('every error of a build is shown, and sixty of the steps that failed because of them', async (t) => {
	const steps = Array.from({ length: 70 }, (_, i) => `step ${i} failed`);
	const errors = Array.from({ length: 70 }, (_, i) => `${i}: error: x`);
	const stdout = [...steps, ...errors].join('\n');
	const { err } = await simulated(t, {
		answer: (line) =>
			line.startsWith('xcodebuild build')
				? Object.assign(new Error('failed'), { stdout, stderr: '' })
				: undefined
	});
	assert.deepEqual(err[0].split('\n'), [...errors, ...steps.slice(0, 60)]);
});

test('two keyboards still in memory are one too many, and add to another red', async (t) => {
	const two = (line) =>
		line.startsWith('sudo heap') ? HEAP.replace(' 1  48', ' 2  48') : undefined;
	const { code, err } = await simulated(t, { answer: two });
	assert.equal(code, 1);
	assert.deepEqual(err, ['2 closed keyboards are still in memory']);
	const both = await simulated(t, {
		answer: (line) => (line.endsWith('launchctl list') ? 'nothing\n' : two(line))
	});
	assert.equal(both.code, 1, 'one red does not take the other away');
	assert.equal(both.err.length, 2);
});
