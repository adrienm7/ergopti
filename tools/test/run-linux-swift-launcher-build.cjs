// tools/test/run-linux-swift-launcher-build.cjs

/**
 * ==============================================================================
 * MODULE: Linux Build of the macOS Launcher
 * DESCRIPTION:
 * Compiles the launcher and its tests on Linux, over the shims the mutation lane uses.
 *
 * FEATURES & RATIONALE:
 * 1. A build and no run: it says in under two minutes that two branches do not fit
 *    together. The tests themselves run on a Mac, in CI.
 * 2. A scratch package: the launcher is only read, and nothing stays behind.
 * 3. Only the compiler's errors are told: a build prints hundreds of other lines.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { expand } = require('../lib/repo-paths.cjs');

const ERRORS_TOLD = 20;
const ERROR_LINE = /^\S.*\berror: /;

// Loaded at the first call: they read the launcher's package, and verify-change loads this file for each change.
const prepare = (target) => require('../mutation/swift/prepare-package.cjs').prepare(target);
const compile = (...build) => require('../mutation/swift/woven-build.cjs').compile(...build);
const toolchain = () => require('../mutation/swift/woven-build.cjs').toolchain();

/** Why this host cannot compile the launcher, or nothing. */
function unavailable(find = toolchain) {
	return find()
		? ''
		: 'the Linux build of the launcher was not run here: this host has no Swift toolchain';
}

const inLauncher = (file) => file.startsWith(expand('{ergoptia.macos}/launcher/'));
/** When verify-change asks for a build of the launcher: the real one on a Mac, and this one. */
const RULES = [
	{
		gate: 'swift-launcher',
		why: 'native launcher code must compile and its process-level XCTest must run on macOS; other hosts report the CI deferral explicitly',
		match: inLauncher
	},
	{
		gate: 'swift-launcher-linux',
		why: 'the launcher and its tests must compile together: two branches that each compile may not once joined, and only a Mac runs them',
		match: (file) => inLauncher(file) || file.startsWith(expand('{tools}/mutation/swift/'))
	}
];
/** How verify-change runs it: a Mac compiles the real launcher instead. */
const COMMAND = { npm: 'test:linux:swift-launcher-build', platform: 'linux', unavailable };

/** The compiler's errors, each once, or the end of what it said when it names none. */
function errorsOf(output) {
	const lines = output.split('\n');
	const errors = [...new Set(lines.filter((line) => ERROR_LINE.test(line)))];
	return errors.length > 0 ? errors.slice(0, ERRORS_TOLD) : lines.slice(-ERRORS_TOLD);
}

/** Builds the launcher's tests in a scratch package and returns the exit code. */
function run({
	build = compile,
	copy = prepare,
	find = toolchain,
	jobs = os.availableParallelism(),
	log = console.log,
	error = console.error
} = {}) {
	const lacking = unavailable(find);
	if (lacking) {
		error(`[FAIL] ${lacking}`);
		return 1;
	}
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'launcher-linux-build-'));
	try {
		const { ok, output } = build(copy(scratch), jobs);
		if (ok) {
			log('[OK] the launcher and its tests compile on Linux; no test was run.');
			return 0;
		}
		error('[FAIL] the launcher or its tests do not compile on Linux:');
		for (const line of errorsOf(output)) error(line);
		return 1;
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

if (require.main === module) process.exitCode = run();

module.exports = { COMMAND, RULES, errorsOf, run, unavailable };
