/**
 * ==============================================================================
 * MODULE: What A Simulator Run Leaves
 * DESCRIPTION:
 * Takes out of a run of run-simulator.mjs the pictures of its tests, and which lines
 * of the application and of its keyboard they ran when the build notes them.
 *
 * FEATURES & RATIONALE:
 * 1. A measure that is missing is told, and changes nothing in the answer of the tests.
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

/** The lines of every source are some megabytes, written in seconds. */
const MAX_OUTPUT = 1 << 28;
const LONGEST = 60_000;

/** The files of a folder and of those within it whose name is one of these; none when it does not exist. */
const found = (folder, name) =>
	fs.existsSync(folder)
		? fs
				.readdirSync(folder, { recursive: true })
				.filter((file) => name.test(path.basename(file)))
				.map((file) => path.join(folder, file))
		: [];

/**
 * Keeps which lines of the application and of the keyboard the tests of a part ran, for screens.cjs to add the parts
 * together. Xcode writes those of the application; it does not start the keyboard, which writes its own.
 * @param {{name: string, device: string, app: string, build: string, results: string, bundle?: string}} part What the
 *   measure is called, the simulator that ran the tests, the built app, where Xcode builds, where the measure goes, and
 *   the bundle that holds the code of the keyboard when the tests opened none.
 */
export function keepLines({ name, device, app, build, results, bundle }) {
	try {
		const devices = path.join(os.homedir(), 'Library', 'Developer', 'CoreSimulator', 'Devices');
		const data = path.join(devices, device, 'data', 'Containers', 'Data', 'PluginKitPlugin');
		const ofKeyboard = found(data, /^keyboard-\d+\.profraw$/);
		const ofApp = found(path.join(build, 'Build', 'ProfileData', device), /^Coverage\.profdata$/);
		if ((!bundle && ofKeyboard.length === 0) || ofApp.length === 0)
			throw new Error(`${ofKeyboard.length} of the keyboard, ${ofApp.length} of the application`);
		const merged = path.join(results, `${name}.profdata`);
		const run = (...args) =>
			execFileSync('xcrun', args, { encoding: 'utf8', maxBuffer: MAX_OUTPUT, timeout: LONGEST });
		run('llvm-profdata', 'merge', '-sparse', ...ofKeyboard, ...ofApp, '-o', merged);
		// A debug build holds its code in a library beside the program.
		const keyboard = bundle ? [`${bundle}.xctest`, bundle] : ['Keyboard.appex', 'Keyboard'];
		const [first, second] = ['App', path.join('PlugIns', ...keyboard)]
			.map((program) => path.join(app, program))
			.map((program) => [`${program}.debug.dylib`, program].find((file) => fs.existsSync(file)));
		const lines = run(
			...['llvm-cov', 'export', '-format=lcov', `-instr-profile=${merged}`],
			...[first, '-object', second]
		);
		fs.writeFileSync(path.join(results, `${name}.lcov`), lines);
	} catch (error) {
		// The job that adds the parts together then fails, and the tests keep their own answer.
		console.error(`${name}: the lines that ran are not known, ${error.message}`);
	}
}

/** Keeps the crash reports of the app and of its keyboard. */
export function keepCrashes(name, results) {
	const reports = path.join(os.homedir(), 'Library', 'Logs', 'DiagnosticReports');
	if (!fs.existsSync(reports)) return;
	for (const file of fs.readdirSync(reports).filter((report) => /^(Keyboard|App)-/.test(report)))
		fs.copyFileSync(path.join(reports, file), path.join(results, `${name}-${file}.log`));
}

/** Refuses a run that did not pass every test it was asked: Xcode calls a name it does not know a success. */
export function checkRan(name, results, tests) {
	const log = fs.readFileSync(path.join(results, `${name}.log`), 'utf8');
	const missing = tests.filter((test) => !log.includes(`${test}]' passed`));
	if (missing.length > 0) throw new Error(`${name}: not run: ${missing.join(', ')}`);
}

/** Takes the pictures of one result out to a folder, each under the name its test gave it. */
export function pictures(result, shots) {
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
		if (name) fs.copyFileSync(path.join(folder, exportedFileName), path.join(shots, `${name}.png`));
	}
}

/** Adds to what GitHub shows on the page of the run. */
export function summary(text) {
	if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, text);
}
