/**
 * ==============================================================================
 * MODULE: iOS Keyboard On Simulators
 * DESCRIPTION:
 * Builds the app once, then on each simulator installs it, turns its keyboard on
 * as the system settings would, runs the UI tests and takes their pictures out
 * of the results. Needs a Mac with Xcode and the project of make-project.mjs.
 *
 * FEATURES & RATIONALE:
 * 1. The simulators run at the same time: the app is built once for all.
 * 2. No test walks through the system settings, whose screens change with every
 *    iOS: the list of keyboards is written where they write it.
 *
 * USAGE: node run-simulator.mjs [device type]...
 * ==============================================================================
 */

import { execFile, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { promisify } from 'node:util';
import repoPaths from '#paths';

const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const BUILD = path.join(OUT, 'build');
const RESULTS = path.join(OUT, 'results');
const SHOTS = path.join(OUT, 'shots');
const DEVICES = ['iPhone 17', 'iPad Air 11-inch (M3)'];
const MAX_OUTPUT = 1 << 28;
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
	const device = simctl('create', `Ergoptia ${type}`, type);
	simctl('bootstatus', device, '-b');
	simctl('install', device, app);
	const write = (...args) => simctl('spawn', device, 'defaults', 'write', '-g', ...args);
	write('AppleKeyboards', '-array', `${APP_ID}.keyboard`, 'fr_FR@sw=AZERTY-French;hw=Automatic');
	write('AppleKeyboardsExpanded', '-int', '1');
	write('AppleLanguages', '-array', 'fr-FR');
	write('AppleLocale', '-string', 'fr_FR');
	// The system reads the list of keyboards when it starts.
	simctl('shutdown', device);
	simctl('bootstatus', device, '-b');
	return device;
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
		const name = /^(?:iphone|ipad)-[a-z]+/.exec(suggestedHumanReadableName)?.[0];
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
	...['-project', path.join(OUT, 'Keyboard.xcodeproj'), '-scheme', 'Ergoptia'],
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
const app = path.join(BUILD, 'Build', 'Products', 'Debug-iphonesimulator', 'Ergoptia.app');
const runs = await Promise.allSettled(
	types.map(async (type) => {
		const device = prepare(type, app);
		const name = type.split(' ')[0].toLowerCase();
		const result = path.join(RESULTS, `${name}.xcresult`);
		try {
			await xcodebuild(name, [
				'test-without-building',
				...project,
				...['-destination', `id=${device}`, '-resultBundlePath', result]
			]);
		} finally {
			pictures(result);
			simctl('delete', device);
		}
	})
);
const failed = runs.filter(({ status }) => status === 'rejected');
for (const { reason } of failed) console.error(reason.message);
process.exitCode = failed.length ? 1 : 0;
