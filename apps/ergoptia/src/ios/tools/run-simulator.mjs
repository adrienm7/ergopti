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
 *
 * 3. A red run keeps what the keyboard logged and its crash reports, since a
 *    keyboard that ends leaves nothing on the screen.
 *
 * USAGE: node run-simulator.mjs [device type]...
 * ==============================================================================
 */

import { execFile, execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import repoPaths from '#paths';

const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const BUILD = path.join(OUT, 'build');
const RESULTS = path.join(OUT, 'results');
const SHOTS = path.join(OUT, 'shots');
const DEVICES = ['iPhone 17', 'iPad Air 11-inch (M3)'];
const MAX_OUTPUT = 1 << 28;
/** The end of the keyboard's log is enough to see how it stopped. */
const LOG_LINES = 1500;
/** The identifier of the app, as make-project.mjs gave it to the project. */
const APP_ID = fs.readFileSync(path.join(OUT, 'app-id.txt'), 'utf8').trim();

const simctl = (...args) => execFileSync('xcrun', ['simctl', ...args], { encoding: 'utf8' }).trim();

/**
 * Runs xcodebuild, its complete output in a file and its end on the console when it fails.
 * @param {string} name What the log is called.
 * @param {string[]} args Arguments.
 */
async function xcodebuild(name, args) {
	const started = Date.now();
	const log = path.join(RESULTS, `${name}.log`);
	try {
		const { stdout } = await promisify(execFile)('xcodebuild', args, { maxBuffer: MAX_OUTPUT });
		fs.writeFileSync(log, stdout);
		console.log(`${name}: ${Math.round((Date.now() - started) / 1000)} s`);
	} catch (error) {
		fs.writeFileSync(log, `${error.stdout}\n${error.stderr}`);
		const lines = `${error.stdout}`.split('\n').filter((line) => /error:|failed/.test(line));
		console.error([...new Set(lines)].slice(0, 60).join('\n'));
		throw new Error(`${name} failed, see ${log}`, { cause: error.code });
	}
}

/**
 * Makes a simulator whose first keyboard is ours.
 * @param {string} type Its device type.
 * @param {string} app The built app.
 * @returns {string} Its identifier.
 */
function prepare(type, app) {
	const device = simctl('create', `Keyboard ${type}`, type);
	simctl('bootstatus', device, '-b');
	simctl('install', device, app);
	const write = (...args) => simctl('spawn', device, 'defaults', 'write', '-g', ...args);
	write('AppleKeyboards', '-array', `${APP_ID}.keyboard`, 'fr_FR@sw=AZERTY-French;hw=Automatic');
	write('AppleKeyboardsExpanded', '-int', '1');
	const lastUsed = (key) =>
		simctl(
			...['spawn', device, 'defaults', 'write', 'com.apple.keyboard.preferences'],
			...[key, '-string', `${APP_ID}.keyboard`]
		);
	lastUsed('KeyboardLastUsed');
	lastUsed('KeyboardsCurrentAndNext');
	write('AppleLanguages', '-array', 'fr-FR');
	write('AppleLocale', '-string', 'fr_FR');
	// The system reads the list of keyboards when it starts.
	simctl('shutdown', device);
	simctl('bootstatus', device, '-b');
	return device;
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
			ask('log', 'show', '--style', 'compact', '--last', '40m', '--predicate', predicate)
				.split('\n')
				.slice(-LOG_LINES)
				.join('\n')
		].join('\n\n')
	);
	const reports = path.join(os.homedir(), 'Library', 'Logs', 'DiagnosticReports');
	if (!fs.existsSync(reports)) return;
	for (const file of fs.readdirSync(reports).filter((report) => /^(Keyboard|App)-/.test(report)))
		fs.copyFileSync(path.join(reports, file), path.join(RESULTS, `${name}-${file}.log`));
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
await xcodebuild('build', [
	'build-for-testing',
	...project,
	...['-destination', 'generic/platform=iOS Simulator'],
	'CODE_SIGN_IDENTITY=-',
	'ONLY_ACTIVE_ARCH=YES',
	`ARCHS=${process.arch === 'arm64' ? 'arm64' : 'x86_64'}`
]);
const app = path.join(BUILD, 'Build', 'Products', 'Debug-iphonesimulator', 'App.app');
/** Starts what keeps the Mac's keyboard away; without it the run goes on and says so. */
function keepAway(device) {
	const source = path.join(repoPaths.abs('ergoptia.ios'), 'tools', 'software-keyboard.swift');
	const developer = execFileSync('xcode-select', ['-p'], { encoding: 'utf8' }).trim();
	const program = path.join(RESULTS, 'software-keyboard');
	try {
		if (!fs.existsSync(program)) execFileSync('xcrun', ['swiftc', '-o', program, source]);
	} catch (error) {
		console.error(`the Mac's keyboard may hide ours: ${error.message}`);
		return undefined;
	}
	return spawn(program, [device], {
		env: { ...process.env, DEVELOPER_DIR: developer },
		stdio: 'inherit'
	});
}

let failed = 0;
for (const type of types) {
	const name = type.split(' ')[0].toLowerCase();
	const result = path.join(RESULTS, `${name}.xcresult`);
	let device;
	let away;
	try {
		device = prepare(type, app);
		away = keepAway(device);
		await xcodebuild(name, [
			'test-without-building',
			...project,
			...['-destination', `id=${device}`, '-resultBundlePath', result]
		]);
	} catch (error) {
		failed += 1;
		console.error(error.message);
		if (device) diagnose(name, device);
	} finally {
		away?.kill();
		if (fs.existsSync(result)) pictures(result);
		if (device) simctl('delete', device);
	}
}
process.exitCode = failed ? 1 : 0;
