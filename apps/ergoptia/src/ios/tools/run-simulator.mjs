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
 *
 * USAGE: node run-simulator.mjs [device type]...
 * ==============================================================================
 */

import { execFile, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { promisify } from 'node:util';
import repoPaths from '#paths';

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
/** The longest each step may last: a hosted Intel Mac took 75 s, then over 180 s, to install the app. */
const LIMITS = { command: 8 * MINUTE, boot: 15 * MINUTE, build: 10 * MINUTE, tests: 22 * MINUTE };
/** When the screen is pictured after the app asked for the keyboard, in seconds. */
const OPENING = [15, 45, 90];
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
			timeout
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
 * @param {string} app The built app.
 */
function prepare(device, app) {
	simctl('bootstatus', device, '-b');
	simctl('install', device, app);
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
				...['log', 'show', '--style', 'compact', '--last', '30m'],
				...['--predicate', `subsystem == "${APP_ID}.keyboard"`]
			),
			ask('log', 'show', '--style', 'compact', '--info', '--last', '30m', '--predicate', predicate)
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

const types = process.argv.length > 2 ? process.argv.slice(2) : DEVICES;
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
await xcodebuild(
	'build',
	[
		'build-for-testing',
		...project,
		...['-destination', 'generic/platform=iOS Simulator'],
		// Xcode then builds the other files and targets, and the compiler checks the other files of its batch.
		'-IDEBuildingContinueBuildingAfterErrors=YES',
		'OTHER_SWIFT_FLAGS=$(inherited) -continue-building-after-errors', // system-api: a build setting of Xcode
		'CODE_SIGN_IDENTITY=-',
		'ONLY_ACTIVE_ARCH=YES',
		`ARCHS=${process.arch === 'arm64' ? 'arm64' : 'x86_64'}`
	],
	LIMITS.build
);
const app = path.join(BUILD, 'Build', 'Products', 'Debug-iphonesimulator', 'App.app');
let failed = 0;
for (const type of types) {
	const name = type.split(' ')[0].toLowerCase();
	const result = path.join(RESULTS, `${name}.xcresult`);
	let device;
	try {
		device = create(type);
		prepare(device, app);
		await open(name, device);
		measure('opened');
		await xcodebuild(
			name,
			[
				'test-without-building',
				...project,
				...['-destination', `id=${device}`, '-resultBundlePath', result]
			],
			LIMITS.tests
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
		}
		if (fs.existsSync(result)) pictures(result);
		if (device) simctl('delete', device);
	}
}
process.exitCode = failed ? 1 : 0;
