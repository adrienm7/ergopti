/**
 * ==============================================================================
 * MODULE: iOS Keyboard On Simulators
 * DESCRIPTION:
 * Builds the app once, then on each simulator installs it, turns its keyboard on
 * as the system settings would, runs the UI tests and takes their pictures out
 * of the results. Needs a Mac with Xcode and the project of make-project.mjs.
 *
 * FEATURES & RATIONALE:
 * 1. The simulators run one after the other: two at once overload a hosted Mac,
 *    whose second one then fails to start.
 * 2. No test walks through the system settings, whose screens change with every
 *    iOS: the list of keyboards is written where they write it.
 * 3. The keyboard is first opened without the tests, which may change how the
 *    simulator behaves, and what it logged and its crash reports are kept: a
 *    keyboard that ends leaves nothing on the screen.
 * 4. Every step has a time of its own, so that one that hangs leaves a log and
 *    not a canceled job.
 * 5. The build goes on after an error and names every one: a hosted Mac may take
 *    an hour to come, too long to learn of one fault at a time.
 * 6. The figures come from a release build: a debug one is many times slower. It
 *    says them in its log (MEASURED), which no build that is given away does.
 * 7. An Intel Mac runs the same tests with more time for each wait. Its figures say
 *    so: they do not compare with those of Apple silicon.
 * 8. The figures alone (--figures) are the short run: the release build shows that Xcode
 *    takes every file, its openings how long the keyboard takes to come.
 *
 * USAGE: node run-simulator.mjs [device type]...
 *        node run-simulator.mjs --figures
 * ==============================================================================
 */

import { execFile, execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { promisify } from 'node:util';
import repoPaths from '#paths';

const load = createRequire(import.meta.url);
const { builtIn, figuresOf, tableOf } = load(repoPaths.abs('tools.lib', 'ios-figures.cjs'));
const { backupFaults } = load(repoPaths.abs('tools.lib', 'ios-backups.cjs'));
const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const BUILD = path.join(OUT, 'build');
const RESULTS = path.join(OUT, 'results');
const SHOTS = path.join(OUT, 'shots');
const DEVICES = ['iPhone 17', 'iPad Air 11-inch (M3)'];
const MAX_OUTPUT = 1 << 28;
/**
 * How many lines are shown: the end of the keyboard's log is enough to see how it stopped, and the steps named as
 * failed come after the errors that made them fail.
 */
const SHOWN = { log: 1500, failures: 60 };
const MINUTE = 60_000;
/** The Mac, as the figures name it, and how many times longer than Apple silicon it may take. */
const MAC =
	process.arch === 'arm64'
		? { name: 'Apple silicon', arch: 'arm64', slower: 1 }
		: { name: 'Intel', arch: 'x86_64', slower: 3 };
/** The longest each step may last: a hosted Intel Mac took 75 s, then over 180 s, to install the app. */
const LIMITS = {
	command: 8 * MINUTE,
	boot: 15 * MINUTE,
	build: 10 * MINUTE * MAC.slower,
	tests: 22 * MINUTE * MAC.slower
};
/** How long a simulator that just started may stay busy, and how often it is asked. */
const CALM = { longest: 6 * MINUTE, every: 10_000 };
/** How far back the log of the keyboard is kept: the whole time of the tests. */
const LAST = `${30 * MAC.slower}m`;
/** What Xcode says when its test runner gave up before the first test. */
const NOT_BEGUN = 'failed to initialize for UI testing'; // system-api: a message of Xcode
/** When the screen is pictured after the app asked for the keyboard, in seconds. */
const OPENING = [15, 45, 90];
/** The simulator that gives the figures, how often its keyboard is opened with no process yet, then with the
 * process kept, and for how long. */
const MEASURED = { type: DEVICES[0], openings: 3, again: 6, seconds: 12 * MAC.slower };
/** The test that types for the figures: it has nothing to add to a debug build. */
const TYPING = 'KeyboardUITests/KeyboardUITests/testTypesForTheMeasures';
/** The identifier of the app, as make-project.mjs gave it to the project. */
const APP_ID = fs.readFileSync(path.join(OUT, 'app-id.txt'), 'utf8').trim();

/** Runs a command of the simulators, and says how long it took when it was long. */
function simctl(...args) {
	const started = Date.now();
	const timeout = args[0] === 'bootstatus' ? LIMITS.boot : LIMITS.command;
	try {
		return execFileSync('xcrun', ['simctl', ...args], {
			...{ encoding: 'utf8', maxBuffer: MAX_OUTPUT, timeout, killSignal: 'SIGKILL' }
		}).trim();
	} finally {
		const seconds = Math.round((Date.now() - started) / 1000);
		if (seconds >= 5) console.log(`simctl ${args[0]}: ${seconds} s`);
	}
}

/**
 * Runs xcodebuild, its complete output in a file and its end on the console when it fails.
 * @param {string} name What the log is called.
 * @param {string[]} args Arguments.
 * @param {number} timeout The longest it may last, in milliseconds.
 */
async function xcodebuild(name, args, timeout) {
	const started = Date.now();
	const log = path.join(RESULTS, `${name}.log`);
	try {
		const { stdout } = await promisify(execFile)('xcodebuild', args, {
			maxBuffer: MAX_OUTPUT,
			timeout,
			// xcodebuild hands it to the UI tests without its first words.
			env: { ...process.env, TEST_RUNNER_SLOWER: String(MAC.slower) }
		});
		fs.writeFileSync(log, stdout);
		console.log(`${name}: ${Math.round((Date.now() - started) / 1000)} s`);
	} catch (error) {
		fs.writeFileSync(log, `${error.stdout}\n${error.stderr}`);
		const lines = [...new Set(`${error.stdout}`.split('\n'))];
		const errors = lines.filter((line) => line.includes('error:'));
		const failures = lines.filter((line) => !line.includes('error:') && line.includes('failed'));
		// Every error, in whichever file; what failed because of them is only the end of the story.
		console.error([...errors, ...failures.slice(0, SHOWN.failures)].join('\n'));
		throw new Error(`${name} ${error.killed ? 'was stopped' : 'failed'}, see ${log}`, {
			cause: error.code
		});
	}
}

/**
 * Runs UI tests. A runner that gave up before the first test is started once more: a simulator still busy with its start
 * makes it wait too long for the accessibility of iOS. A test that failed is never run again.
 * @param {string} name What the log is called.
 * @param {string[]} args Arguments.
 * @param {string} result Where Xcode keeps the pictures of the tests.
 */
async function runTests(name, args, result) {
	const run = () => xcodebuild(name, [...args, '-resultBundlePath', result], LIMITS.tests);
	try {
		await run();
	} catch (error) {
		const log = path.join(RESULTS, `${name}.log`);
		const said = fs.readFileSync(log, 'utf8');
		if (!said.includes(NOT_BEGUN) || said.includes('Test Case ')) throw error;
		console.log(`${name}: no test began, once more`);
		fs.renameSync(log, path.join(RESULTS, `${name}-not-begun.log`));
		fs.rmSync(result, { recursive: true, force: true });
		await run();
	}
}

/** Waits until the Mac has a core to spare: a simulator goes on for minutes after it says it has started. */
async function calm() {
	const started = Date.now();
	while (os.loadavg()[0] > os.cpus().length && Date.now() - started < CALM.longest)
		await wait(CALM.every);
	console.log(
		`calm after ${Math.round((Date.now() - started) / 1000)} s, load ${os.loadavg()[0].toFixed(1)}`
	);
}

/**
 * Makes a simulator whose first keyboard is ours.
 * @param {string} type Its device type.
 * @returns {string} Its identifier.
 */
function create(type) {
	const device = simctl('create', `Keyboard ${type}`, type);
	console.log(`${type}: ${device}`);
	return device;
}

/**
 * Starts a simulator with the app and its keyboard.
 * @param {string} device Its identifier.
 * @param {string} [app] The built app; without it, another step installs one.
 */
function prepare(device, app) {
	simctl('bootstatus', device, '-b');
	if (app) simctl('install', device, app);
	const keyboard = `${APP_ID}.keyboard`;
	const write = (domain, ...args) => simctl('spawn', device, 'defaults', 'write', domain, ...args);
	// Each app reads these when it starts, so that the simulator need not start again.
	write('-g', 'AppleKeyboards', '-array', keyboard, 'fr_FR@sw=AZERTY-French;hw=Automatic');
	write('-g', 'AppleKeyboardsExpanded', '-int', '1');
	write('-g', 'AppleLanguages', '-array', 'fr-FR');
	write('-g', 'AppleLocale', '-string', 'fr_FR');
	const preferences = 'com.apple.keyboard.preferences';
	write(preferences, 'KeyboardLastUsed', '-string', keyboard);
	// The keyboard of the Mac would otherwise fold away the one on the screen.
	for (const domain of [preferences, 'com.apple.Preferences'])
		write(domain, 'AutomaticMinimizationEnabled', '-bool', 'NO');
}

/**
 * Opens the keyboard without the tests, and pictures the screen while it comes.
 * An app that ends then would only make each test fail in minutes: it stops the run here.
 */
async function open(name, device) {
	simctl('launch', device, APP_ID, '-tries');
	const started = Date.now();
	for (const seconds of OPENING) {
		await wait(Math.max(0, seconds * 1000 - (Date.now() - started)));
		simctl('io', device, 'screenshot', path.join(SHOTS, `${name}-opening-${seconds}.png`));
	}
	if (!simctl('spawn', device, 'launchctl', 'list').includes(`UIKitApplication:${APP_ID}[`))
		throw new Error('the app ended while the keyboard was opening, see its crash report');
}

/** Keeps what the simulator says of our keyboard: whether it knows it, its log and its crash reports. */
function diagnose(name, device) {
	const ask = (...args) => {
		try {
			return simctl('spawn', device, ...args);
		} catch (error) {
			return `${args[0]}: ${error.message}`;
		}
	};
	const predicate = `process == "Keyboard" OR eventMessage CONTAINS "${APP_ID}.keyboard"`;
	fs.writeFileSync(
		path.join(RESULTS, `${name}-keyboard.log`),
		[
			ask('pluginkit', '-m', '-v', '-p', 'com.apple.keyboard-service'),
			ask('defaults', 'read', '-g', 'AppleKeyboards'),
			ask('defaults', 'read', 'com.apple.keyboard.preferences'),
			ask(
				...['log', 'show', '--style', 'compact', '--last', LAST],
				...['--predicate', `subsystem == "${APP_ID}.keyboard"`]
			),
			ask('log', 'show', '--style', 'compact', '--info', '--last', LAST, '--predicate', predicate)
				.split('\n')
				.slice(-SHOWN.log)
				.join('\n')
		].join('\n\n')
	);
	const reports = path.join(os.homedir(), 'Library', 'Logs', 'DiagnosticReports');
	if (!fs.existsSync(reports)) return;
	for (const file of fs.readdirSync(reports).filter((report) => /^(Keyboard|App)-/.test(report)))
		fs.copyFileSync(path.join(reports, file), path.join(RESULTS, `${name}-${file}.log`));
}

/**
 * Says what our keyboard holds in memory, as iOS counts it before it ends a keyboard that holds too much.
 * A simulator's programs are programs of the Mac, whose own tool measures them.
 * @param {string} moment What had just happened.
 * @returns {number} How many word services are alive: one for the keyboard open now, or none.
 */
function measure(moment) {
	try {
		const run = (...args) =>
			execFileSync(args[0], args.slice(1), { encoding: 'utf8', timeout: MINUTE });
		const pid = run('pgrep', '-n', '-f', 'Keyboard.appex/Keyboard').trim();
		const report = run('sudo', 'footprint', '-p', pid);
		fs.writeFileSync(path.join(RESULTS, `memory-${moment}.log`), report);
		const lines = report.split('\n').filter((line) => /phys_footprint/.test(line));
		console.log(`memory ${moment}: ${lines.map((line) => line.trim()).join(', ')}`);
		// Which objects are alive: a keyboard closed long ago should not be.
		const heap = run('sudo', 'heap', '-s', pid);
		fs.writeFileSync(path.join(RESULTS, `heap-${moment}.log`), heap);
		const ours = heap
			.split('\n')
			.filter((line) => /KeyboardViewController|KeyboardView|WordService/.test(line));
		console.log(ours.join('\n'));
		return Number(/^\s*(\d+)\s.*\sWordService\s/m.exec(heap)?.[1] ?? 0);
	} catch (error) {
		console.error(`memory ${moment}: not measured, ${error.message}`);
		return 0;
	}
}

/** Takes the pictures of one result out, each under the name its test gave it. */
function pictures(result) {
	const folder = `${result}-pictures`;
	execFileSync('xcrun', [
		...['xcresulttool', 'export', 'attachments'],
		...['--path', result, '--output-path', folder]
	]);
	const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'manifest.json'), 'utf8'));
	for (const { exportedFileName, suggestedHumanReadableName } of manifest.flatMap(
		(test) => test.attachments
	)) {
		const name = /^(?:iphone|ipad)-[a-z-]+/.exec(suggestedHumanReadableName)?.[0];
		if (name) fs.copyFileSync(path.join(folder, exportedFileName), path.join(SHOTS, `${name}.png`));
	}
}

/** Asks for the figures alone, without the tests of the debug build. */
const FIGURES = '--figures';
const asked = process.argv.slice(2);
const isShort = asked[0] === FIGURES;
if (isShort && asked.length > 1) throw new Error(`${FIGURES} takes no device`);
const types = asked.length > 0 ? asked : DEVICES;
for (const folder of [RESULTS, SHOTS]) {
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
}
// No hardware keyboard: the simulator would then hide the one on the screen.
execFileSync('defaults', [
	...['write', 'com.apple.iphonesimulator'],
	...['ConnectHardwareKeyboard', '-bool', 'NO']
]);
const project = [
	...['-project', path.join(OUT, 'Keyboard.xcodeproj'), '-scheme', 'App'],
	...['-derivedDataPath', BUILD, '-skipPackagePluginValidation']
];
/** Builds the app and its tests, in one configuration. */
const build = (name, configuration, conditions) =>
	xcodebuild(
		name,
		[
			'build-for-testing',
			...project,
			...['-configuration', configuration, ...conditions],
			...['-destination', 'generic/platform=iOS Simulator'],
			// Xcode then builds the other files and targets, and the compiler checks the other files of its batch.
			'-IDEBuildingContinueBuildingAfterErrors=YES',
			'OTHER_SWIFT_FLAGS=$(inherited) -continue-building-after-errors', // system-api: a build setting of Xcode
			'CODE_SIGN_IDENTITY=-',
			'ONLY_ACTIVE_ARCH=YES',
			`ARCHS=${MAC.arch}`
		],
		LIMITS.build
	);
const built = (configuration) =>
	path.join(BUILD, 'Build', 'Products', `${configuration}-iphonesimulator`, 'App.app');

/** Builds the app that says its figures. */
const buildRelease = () =>
	build('build-release', 'Release', [
		'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) MEASURED' // system-api: a build setting of Xcode
	]);

/**
 * Opens and types with a release build, and keeps the figures its keyboard says. The first opening needs the process of
 * the keyboard gone, which only its end does: the app is ended first, so that iOS sees no keyboard that crashed.
 * The app alone is ended for the later openings, which show what the process keeps from one to the next.
 * @param {string} device A simulator that is on.
 */
async function measureRelease(device) {
	simctl('install', device, built('Release'));
	const opening = Date.now();
	for (const ground of ['', 'image'])
		for (let i = 0; i < MEASURED.openings + MEASURED.again; i += 1) {
			endApp(device);
			if (i < MEASURED.openings) endKeyboard();
			const settings = { values: { back: ground }, families: {} };
			simctl('launch', device, APP_ID, '-tries', '-settings', JSON.stringify(settings));
			await wait(MEASURED.seconds * 1000);
		}
	const opened = keyboardLog('figures-opened', device, opening);
	console.log(`built in: ${JSON.stringify(builtIn(opened))} ms`);
	const typing = Date.now();
	await runTests(
		'figures-typing',
		[
			'test-without-building',
			...project,
			...['-configuration', 'Release', '-destination', `id=${device}`, `-only-testing:${TYPING}`]
		],
		path.join(RESULTS, 'figures-typing.xcresult')
	);
	const figures = figuresOf(opened, keyboardLog('figures-typed', device, typing), MAC.name);
	fs.writeFileSync(path.join(RESULTS, 'figures.json'), `${JSON.stringify(figures, null, '\t')}\n`);
	const table = tableOf(figures);
	console.log(table);
	if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, table);
}

/**
 * Keeps and gives what the keyboard wrote in its log since a moment, in milliseconds.
 * @param {string} [relation] How the names of the logs are compared; with BEGINSWITH and the app, those of both.
 */
function keyboardLog(name, device, since, relation = '==', writer = `${APP_ID}.keyboard`) {
	const log = simctl(
		...['spawn', device, 'log', 'show', '--style', 'compact'],
		...['--start', `@${Math.floor(since / 1000)}`],
		...['--predicate', `subsystem ${relation} "${writer}"`]
	);
	fs.writeFileSync(path.join(RESULTS, `${name}.log`), log);
	return log;
}

/** Ends a program that may not be there. */
function end(program, ...args) {
	const ended = spawnSync(program, args, { encoding: 'utf8', timeout: MINUTE });
	if (ended.error) throw ended.error;
}
const endApp = (device) => end('xcrun', 'simctl', 'terminate', device, APP_ID);
/** Ends the process of the keyboard, which iOS keeps after the app. */
const endKeyboard = () => end('pkill', '-f', 'Keyboard.appex/Keyboard');

/** Measures the release build on a simulator of its own. */
async function measureAlone() {
	// First: what Xcode refuses is then known before a simulator starts, which takes minutes.
	await buildRelease();
	const device = create(MEASURED.type);
	try {
		prepare(device);
		await calm();
		await measureRelease(device);
	} finally {
		diagnose('figures', device);
		simctl('delete', device);
	}
}

if (isShort) await measureAlone();
else await build('build', 'Debug', []);
const app = built('Debug');
let failed = 0;
for (const type of isShort ? [] : types) {
	const name = type.split(' ')[0].toLowerCase();
	const result = path.join(RESULTS, `${name}.xcresult`);
	const started = Date.now();
	let device;
	try {
		device = create(type);
		prepare(device, app);
		await open(name, device);
		measure('opened');
		await calm();
		await runTests(
			name,
			[
				'test-without-building',
				...project,
				'-destination',
				`id=${device}`,
				`-skip-testing:${TYPING}`
			],
			result
		);
	} catch (error) {
		failed += 1;
		console.error(error.message);
	} finally {
		if (device) {
			const engines = measure('tested');
			if (engines > 1) {
				failed += 1;
				console.error(`${engines} closed keyboards are still in memory`);
			}
			diagnose(name, device);
			const faults = backupFaults(
				keyboardLog(`${name}-backups`, device, started, 'BEGINSWITH', APP_ID)
			);
			if (faults.length > 0) {
				failed += 1;
				console.error(`backups of iOS:\n${faults.join('\n')}`);
			}
			if (type === MEASURED.type)
				await buildRelease()
					.then(() => measureRelease(device))
					.catch((error) => {
						failed += 1;
						console.error(`no figures: ${error.message}`);
					});
		}
		if (fs.existsSync(result)) pictures(result);
		if (device) simctl('delete', device);
	}
}
process.exitCode = failed ? 1 : 0;
