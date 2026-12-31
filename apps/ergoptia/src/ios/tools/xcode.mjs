/**
 * ==============================================================================
 * MODULE: Xcode Of A Simulator Run
 * DESCRIPTION:
 * Runs xcodebuild for run-simulator.mjs: its log goes in the results of the run, and
 * what made it fail on the console.
 *
 * ROOT CAUSES:
 * 1. A simulator still busy with its start ends the runner before the first test. It
 *    is started once more then (ios-xcode.cjs), and never after a test began.
 * ==============================================================================
 */

import { execFile } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { promisify } from 'node:util';
import repoPaths from '#paths';

const lib = (file) => createRequire(import.meta.url)(repoPaths.abs('tools.lib', file));
const { faultsOf, hasNotBegun } = lib('ios-xcode.cjs');
const MAX_OUTPUT = 1 << 28;

/**
 * Prepares Xcode for one run.
 * @param {string} results Where its logs go.
 * @param {Record<string, string>} told What the UI tests read in their environment.
 * @returns {{xcodebuild: Function, runTests: Function}} How it is started.
 */
export function xcode(results, told) {
	const forTests = Object.entries(told).map(([name, value]) => [`TEST_RUNNER_${name}`, value]);
	const env = { ...process.env, ...Object.fromEntries(forTests) };

	/**
	 * Runs xcodebuild, its complete output in a file and its end on the console when it fails.
	 * @param {string} name What the log is called.
	 * @param {string[]} args Arguments.
	 * @param {number} timeout The longest it may last, in milliseconds.
	 */
	async function xcodebuild(name, args, timeout) {
		const started = Date.now();
		const log = path.join(results, `${name}.log`);
		try {
			const { stdout } = await promisify(execFile)('xcodebuild', args, {
				maxBuffer: MAX_OUTPUT,
				timeout,
				// xcodebuild hands them to the UI tests without their first words.
				env
			});
			fs.writeFileSync(log, stdout);
			console.log(`${name}: ${Math.round((Date.now() - started) / 1000)} s`);
		} catch (error) {
			fs.writeFileSync(log, `${error.stdout}\n${error.stderr}`);
			console.error(faultsOf(error));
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
	 * @param {{result: string, timeout: number}} options Where Xcode keeps the pictures of the tests, and the longest they
	 *   may last, in milliseconds.
	 */
	async function runTests(name, args, { result, timeout }) {
		const run = () => xcodebuild(name, [...args, '-resultBundlePath', result], timeout);
		try {
			await run();
		} catch (error) {
			const log = path.join(results, `${name}.log`);
			const said = fs.readFileSync(log, 'utf8');
			if (!hasNotBegun(said)) throw error;
			console.log(`${name}: no test began, once more`);
			fs.renameSync(log, path.join(results, `${name}-not-begun.log`));
			fs.rmSync(result, { recursive: true, force: true });
			await run();
		}
	}

	return { xcodebuild, runTests };
}
