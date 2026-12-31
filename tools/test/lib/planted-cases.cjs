// tools/test/lib/planted-cases.cjs

/**
 * ==============================================================================
 * MODULE: Planted Cases
 * DESCRIPTION:
 * The frame of a test that runs a script on planted files: one temporary folder
 * for the whole run, cases that all run even after a failure, and one report.
 * ERGOPTI_PLANTED_FAIL_FAST=1 ends the run at the first failure instead: a
 * mutation run asks only whether one case fails.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { reportNotExecuted } = require('./host-capabilities.cjs');

/**
 * Ends a test, saying why, on a host that cannot plant POSIX files.
 * @param {string} label What the report calls the test.
 * @param {string} reason What its cases need.
 */
function posixOnly(label, reason) {
	if (process.platform !== 'win32') return;
	reportNotExecuted(label, reason);
	process.exit(0);
}

/**
 * Opens the cases of one test file.
 * @param {string} label What the report calls the test.
 * @returns {{check: Function, folder: Function, plant: Function, finish: Function}}
 */
function openCases(label) {
	const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'planted-')));
	const failures = [];
	let planted = 0;
	const cases = {
		/**
		 * Records one failed case without stopping the others.
		 * @param {string} name What a developer sees when it fails.
		 * @param {Function} fn The assertions.
		 */
		check(name, fn) {
			try {
				fn();
			} catch (error) {
				failures.push(`${name}: ${error.message}`);
				if (process.env.ERGOPTI_PLANTED_FAIL_FAST === '1') {
					cases.finish();
					process.exit(1);
				}
			}
		},
		/**
		 * Makes one empty folder of its own for a case.
		 * @param {string} [name] Name of the folder, when the case reads it.
		 * @returns {string} Its absolute path.
		 */
		folder(name = 'case') {
			const made = path.join(scratch, String(planted++), name);
			fs.mkdirSync(made, { recursive: true });
			return made;
		},
		/**
		 * Writes one planted file with its folders.
		 * @param {string} file Absolute path.
		 * @param {string} [body] Content; the file's name when none matters.
		 * @param {number} [mode] File mode.
		 */
		plant(file, body = `${path.basename(file)}\n`, mode = 0o644) {
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, body, { mode });
		},
		/** Removes the planted files, prints the report and sets the exit status. */
		finish() {
			fs.rmSync(scratch, { recursive: true, force: true });
			if (!failures.length) return console.log(`${label}: ok`);
			console.error(`${label}: ${failures.length} failure(s)`);
			for (const failure of failures) console.error(`  - ${failure}`);
			process.exitCode = 1;
		}
	};
	return cases;
}

module.exports = { openCases, posixOnly };
