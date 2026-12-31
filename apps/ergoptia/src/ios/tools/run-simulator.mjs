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
 * 8. Several Macs may share the tests: each part (ios-parts.cjs) builds
 *    the app, makes its simulator and needs nothing of the others.
 * 9. Each opening our keyboard was not shown for is told with how far it went
 *    (ios-openings.cjs), and what the system said then is kept.
 * 10. On Apple silicon the debug build notes which lines of the screens the tests run,
 *    which nothing else can: Linux has no UIKit. An Intel Mac would open even later.
 *
 * USAGE: node run-simulator.mjs [part]...    every part of an Apple Mac without one
 *        node run-simulator.mjs build        whether the app and its tests compile, and no more
 * ==============================================================================
 */

import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import repoPaths from '#paths';
import { keepLines, pictures, summary } from './keep-results.mjs';
import { xcode } from './xcode.mjs';

const lib = (file) => createRequire(import.meta.url)(repoPaths.abs('tools.lib', file));
const { figuresOf, tableOf } = lib('ios-figures.cjs');
const { memoryOf } = lib('ios-memory.cjs');
const { beganAt, earlyOf, lostOf, openingsOf, verdictOf } = lib('ios-openings.cjs');
const { BUNDLES, DEVICES, SCREENS, readRun, screenTestsOf, shareOf, testsOf } =
	lib('ios-parts.cjs');
const { busiestOf, idleOf, quiet, quietOf } = lib('quiet-mac.cjs');
const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const BUILD = path.join(OUT, 'build');
const RESULTS = path.join(OUT, 'results');
const SHOTS = path.join(OUT, 'shots');
/** Where Xcode builds, and where the measures go. */
const PLACES = { build: BUILD, results: RESULTS };
const MAX_OUTPUT = 1 << 28;
/** How many are shown: the busiest programs, and the openings that were lost. */
const SHOWN = { programs: 8, lost: 4 };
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
const CALM = { longest: 12 * MINUTE, every: 10_000 };
/** What is kept of the system's log around an opening that was lost, in milliseconds: all of it takes minutes to read. */
const AROUND = { before: 2_000, after: 12_000 * MAC.slower };
/** What makes Xcode note the lines that run, and the keyboard keep its own (RunLines.swift). */
const NOTED = MAC.slower === 1 ? ['-enableCodeCoverage', 'YES'] : [];
const KEEPS = 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) COVERED'; // system-api: a build setting of Xcode
/** When the screen is pictured after the app asked for the keyboard, in seconds. */
const OPENING = [15, 45, 90];
/** The simulator that gives the figures, how often its keyboard is opened with no process yet, then with the
 * process kept, and for how long. */
const MEASURED = { type: DEVICES.iphone, openings: 3, again: 6, seconds: 12 * MAC.slower };
/** How often the keyboard is opened before the tests until it is shown, and how long each opening is given. */
const WARMED = { tries: 3, seconds: 12 * MAC.slower };
/** The test that types for the figures: it has nothing to add to a debug build. */
const TYPING = 'testTypesForTheMeasures';
/** The other tests, as their source has them. */
const TESTS = testsOf(
	fs.readFileSync(repoPaths.abs('ergoptia.ios', 'tests', 'ui', 'KeyboardUITests.swift'), 'utf8')
).filter((test) => test !== TYPING);
const only = (test) => `-only-testing:KeyboardUITests/KeyboardUITests/${test}`;
const said = (test) => `KeyboardUITests ${test}`;
/** The identifier of the app, as make-project.mjs gave it to the project. */
const APP_ID = fs.readFileSync(path.join(OUT, 'app-id.txt'), 'utf8').trim();

const { xcodebuild, runTests } = xcode(RESULTS, {
	SLOWER: String(MAC.slower),
	KEYBOARD: `${APP_ID}.keyboard`
});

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
 * Waits until the Mac has a core to spare, and says on the page of the run when it never had one.
 * @param {string} device The simulator that is on, whose services that no test needs are stopped first.
 */
async function calm(device) {
	for (const service of idleOf(simctl('spawn', device, 'launchctl', 'list'))) {
		try {
			simctl('spawn', device, 'launchctl', 'remove', service);
			console.log(`${service} is stopped in the simulator`);
		} catch (error) {
			// The tests are only slower with it.
			console.error(`${service} goes on in the simulator: ${error.message}`);
		}
	}
	const loads = await quiet({
		...CALM,
		cores: os.cpus().length,
		load: () => os.loadavg()[0],
		wait
	});
	const told = quietOf(loads, CALM.every, os.cpus().length);
	console.log(told);
	if (loads.at(-1) > os.cpus().length) summary(`**${told}: what follows is slower than it is.**\n`);
	// A Mac that stays busy makes our keyboard late, and iOS then shows its own: this says who takes the time.
	const busiest = spawnSync('ps', ['-Aro', 'pcpu,rss,comm'], {
		encoding: 'utf8',
		timeout: MINUTE
	});
	// The tests do without it.
	if (busiest.error || busiest.status !== 0) console.error('the busiest programs are not known');
	else console.log(busiestOf(busiest.stdout, SHOWN.programs));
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

/** What a program of the simulator says, or why it said nothing. */
function ask(device, ...args) {
	try {
		return simctl('spawn', device, ...args);
	} catch (error) {
		return `${args[0]}: ${error.message}`;
	}
}

/** Keeps which keyboards the simulator knows and how it was told to treat them. */
function keepState(name, device) {
	const told = [
		ask(device, 'pluginkit', '-m', '-v', '-p', 'com.apple.keyboard-service'),
		ask(device, 'defaults', 'read', '-g', 'AppleKeyboards'),
		ask(device, 'defaults', 'read', 'com.apple.keyboard.preferences')
	];
	fs.writeFileSync(path.join(RESULTS, `${name}-state.log`), told.join('\n\n'));
}

/**
 * Keeps what the simulator says of our keyboard: whether it knows it, its log and its crash reports. Says each opening
 * it was not shown for, and keeps what the whole system said during the first of them, which differ in their cause.
 * @param {string} name What the logs are called.
 * @param {string} device A simulator that is on.
 * @param {number} since When the tests began, in milliseconds.
 */
function diagnose(name, device, since) {
	keepState(name, device);
	crashes(name);
	const openings = openingsOf(keyboardLog(`${name}-keyboard`, device, since));
	const lost = lostOf(openings);
	const count = `${name}: ${openings.length} openings, ${lost.length} lost`;
	// Those that came too: how long iOS waits is between the two.
	console.log([count, ...openings.map(verdictOf)].join('\n'));
	if (lost.length === 0) return;
	// Seen even when the tests passed: an Intel Mac opens the field again.
	summary(`- ${[count, ...lost.map(verdictOf)].join('\n  - ')}\n`);
	// The log writes the hour of the Mac, and takes it back the same way.
	const at = (time) => new Date(time).toISOString().slice(0, 19).replace('T', ' ');
	const ours = `process IN {"Keyboard", "App"} OR eventMessage CONTAINS "${APP_ID}.keyboard"`;
	// The tests themselves write two lines out of three.
	const predicate = `(${ours}) AND NOT subsystem BEGINSWITH "com.apple.dt.xctest"`;
	for (const [i, opening] of lost.slice(0, SHOWN.lost).entries())
		fs.writeFileSync(
			path.join(RESULTS, `${name}-lost-${i + 1}.log`),
			ask(
				device,
				...['log', 'show', '--style', 'compact', '--info', '--predicate', predicate],
				...['--start', at(beganAt(opening) - AROUND.before)],
				...['--end', at(beganAt(opening) + AROUND.after)]
			)
		);
}

/** Keeps the crash reports of the app and of its keyboard. */
function crashes(name) {
	const reports = path.join(os.homedir(), 'Library', 'Logs', 'DiagnosticReports');
	if (!fs.existsSync(reports)) return;
	for (const file of fs.readdirSync(reports).filter((report) => /^(Keyboard|App)-/.test(report)))
		fs.copyFileSync(path.join(reports, file), path.join(RESULTS, `${name}-${file}.log`));
}

/**
 * Says what our keyboard holds in memory (ios-memory.cjs).
 * @param {string} moment What had just happened.
 * @returns {number} How many word services are alive: one for the keyboard open now, or none.
 */
function measure(moment) {
	const options = { encoding: 'utf8', timeout: MINUTE * MAC.slower, maxBuffer: MAX_OUTPUT };
	try {
		return memoryOf(moment, {
			run: (program, ...args) => execFileSync(program, args, options),
			keep: (name, text) => fs.writeFileSync(path.join(RESULTS, `${name}.log`), text),
			say: console.log
		});
	} catch (error) {
		console.error(`memory ${moment}: not measured, ${error.message}`);
		return 0;
	}
}

const { parts, builds } = readRun(process.argv.slice(2));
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

/**
 * Opens and types with a release build, and keeps the figures its keyboard says. It is built before the simulator is
 * made: beside one, a hosted Intel Mac had not finished after 30 minutes. The first opening needs the process of
 * the keyboard gone, which only its end does: the app is ended first, so that iOS sees no keyboard that crashed.
 * The app alone is ended for the later openings, which show what the process keeps from one to the next.
 */
async function runFigures() {
	await build('build-release', 'Release', [
		'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) MEASURED' // system-api: a build setting of Xcode
	]);
	await onSimulator(MEASURED.type, measureRelease);
}

/** @param {string} device A simulator that is on, with nothing installed. */
async function measureRelease(device) {
	prepare(device, built('Release'));
	// A simulator that just started leaves the Mac busy, and a figure would tell that.
	await calm(device);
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
	keepState('figures-opened', device);
	const typing = Date.now();
	const result = path.join(RESULTS, 'figures-typing.xcresult');
	const fault = await runTests(
		'figures-typing',
		[
			'test-without-building',
			...project,
			...['-configuration', 'Release', '-destination', `id=${device}`, only(TYPING)]
		],
		{ result, timeout: LIMITS.tests }
	).then(
		() => null,
		(error) => error
	);
	// Kept before the fault is told: a keyboard that did not come leaves nothing else.
	const typed = keyboardLog('figures-typed', device, typing);
	diagnose('figures', device, typing);
	if (fs.existsSync(result)) pictures(result, SHOTS);
	const figures = figuresOf(opened, fault ? null : typed, MAC.name);
	fs.writeFileSync(path.join(RESULTS, 'figures.json'), `${JSON.stringify(figures, null, '\t')}\n`);
	const table = tableOf(figures);
	console.log(table);
	summary(table);
	if (fault) throw fault;
	const early = earlyOf(opened);
	if (early.length > 0) throw new Error(`read before the keys were drawn: ${early.join('; ')}`);
}

/** Keeps and gives what the app and its keyboard wrote in their log since a moment, in milliseconds. */
function keyboardLog(name, device, since) {
	const log = simctl(
		...['spawn', device, 'log', 'show', '--style', 'compact'],
		...['--start', `@${Math.floor(since / 1000)}`],
		...['--predicate', `subsystem IN {"${APP_ID}", "${APP_ID}.keyboard"}`]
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

/** Makes a simulator for some work, and removes it whatever happens. */
async function onSimulator(type, work) {
	const device = create(type);
	try {
		await work(device);
	} finally {
		simctl('delete', device);
	}
}

/** Refuses a run that did not pass every test it was asked: Xcode calls a name it does not know a success. */
function checkRan(name, tests) {
	const log = fs.readFileSync(path.join(RESULTS, `${name}.log`), 'utf8');
	const missing = tests.filter((test) => !log.includes(`${test}]' passed`));
	if (missing.length > 0) throw new Error(`${name}: not run: ${missing.join(', ')}`);
}

/**
 * Has iOS start the process of the keyboard again just before the tests: it ended it while the Mac became calm, and the
 * first field then waited 4.7 s for a line of ours (run 52904877795). Nothing is excused: a keyboard that is lost here is
 * told with the others, and ended with its process, since iOS keeps in memory the one it never showed.
 */
async function warm(name, device) {
	for (let i = 0; i < WARMED.tries; i += 1) {
		const since = Date.now();
		endApp(device);
		simctl('launch', device, APP_ID, '-tries');
		await wait(WARMED.seconds * 1000);
		const last = openingsOf(keyboardLog(`${name}-warmed`, device, since)).at(-1);
		console.log(`${name}, before the tests: ${last ? verdictOf(last) : 'no field was touched'}`);
		if (last?.shown !== undefined) return;
		endApp(device);
		endKeyboard();
	}
}

/**
 * Types with the keyboard as the tests of a part do, on its simulator.
 * @param {object} part What readPart() gave.
 * @param {string} app The built app.
 */
async function runPart(part, app) {
	const { name, type } = part;
	const tests = shareOf(TESTS, part);
	const result = path.join(RESULTS, `${name}.xcresult`);
	await onSimulator(type, async (device) => {
		const since = Date.now();
		try {
			prepare(device, app);
			await open(name, device);
			measure(`${name}-opened`);
			await calm(device);
			await warm(name, device);
			await runTests(
				name,
				[
					...['test-without-building', ...project, '-destination', `id=${device}`, ...NOTED],
					...tests.map(only)
				],
				{ result, timeout: LIMITS.tests }
			);
			checkRan(name, tests.map(said));
		} finally {
			const engines = measure(`${name}-tested`);
			diagnose(name, device, since);
			if (NOTED.length > 0) keepLines({ ...PLACES, name, device, app });
			if (fs.existsSync(result)) pictures(result, SHOTS);
			if (engines > 1) {
				process.exitCode = 1;
				console.error(`${name}: ${engines} closed keyboards are still in memory`);
			}
		}
	});
}

/** Runs the tests that show one screen at a time: they open no keyboard. */
async function runScreens({ name }, app) {
	await onSimulator(DEVICES.iphone, async (device) => {
		try {
			simctl('bootstatus', device, '-b');
			await runTests(
				name,
				[
					...['test-without-building', ...project, '-destination', `id=${device}`, ...NOTED],
					...Object.keys(BUNDLES).map((bundle) => `-only-testing:${bundle}`)
				],
				{ result: path.join(RESULTS, `${name}.xcresult`), timeout: LIMITS.tests }
			);
			checkRan(name, screenTestsOf(repoPaths.abs('ergoptia.ios', 'tests', 'screens')));
		} finally {
			crashes(name);
			if (NOTED.length > 0) keepLines({ ...PLACES, name, device, app, bundle: 'KeyboardTests' });
		}
	});
}

if (builds) await build('build', 'Debug', NOTED.length > 0 ? [...NOTED, KEEPS] : []);
for (const part of parts) {
	try {
		if (part.name === SCREENS) await runScreens(part, built('Debug'));
		else if (part.device) await runPart(part, built('Debug'));
		else await runFigures();
	} catch (error) {
		process.exitCode = 1;
		console.error(`${part.name}: ${error.message}`);
	}
}
