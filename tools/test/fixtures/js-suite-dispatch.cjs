// tools/test/fixtures/js-suite-dispatch.cjs

/** Runs the real JS suite entry point, and records what it asks of the check runner. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('#paths');

const ENTRY = repoPaths.abs('tools.test', 'run-js-suite.cjs');
const RUNNER = '../optitest/src/runner.cjs';
// Modules the entry point loads for real.
const REAL = [
	'node:path',
	'node:fs',
	'node:os',
	'./lib/js-feature-inventory.cjs',
	'./lib/host-capabilities.cjs',
	'./lib/bound-measurements.cjs',
	'./lib/job-slots.cjs',
	'./lib/unit-durations.cjs',
	'./lib/read-guard.cjs'
];

/**
 * Starts the entry point with these arguments. No check runs.
 * @param {string[]} arguments_ Command line.
 * @param {object} [host]
 * @param {string} [host.platform] System the run believes it is on.
 * @param {object} [host.env] Its environment.
 * @param {object} [host.modules] Modules given instead of the real ones, by request.
 * @param {boolean} [host.isGreen] Verdict of the check runner.
 * @param {Error} [host.failure] What the check runner is refused with.
 * @returns {{checks: object[]|null, options: object|null, output: string[], errors: any[], exitCode: number|undefined, error: Error|undefined, hostGuards: string[]}}
 */
function dispatch(arguments_, host = {}) {
	const { platform = 'linux', env = {}, modules = {}, isGreen = true, failure } = host;
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-js-dispatch-'));
	const seen = { checks: null, options: null, output: [], errors: [], hostGuards: [] };
	const stopped = {};
	const load = createRequire(ENTRY);
	const given = {
		[RUNNER]: {
			runChecks(checks, options) {
				Object.assign(seen, { checks, options });
				// Settled at once, so that the exit code is known when the script returns.
				return { then: (settled, refused) => (failure ? refused(failure) : settled({ isGreen })) };
			}
		},
		'./lib/host-toolchain.cjs': { requireCiEquivalentHost: (entry) => seen.hostGuards.push(entry) },
		// The entry point strips a hook's repository variables first; this process is
		// synthetic, so there is nothing to strip.
		'./lib/isolated-git-env.cjs': { isolateProcessGitEnv: () => [] },
		...modules
	};
	try {
		vm.runInNewContext(
			fs.readFileSync(ENTRY, 'utf8'),
			{
				__dirname: path.dirname(ENTRY),
				require(name) {
					if (Object.hasOwn(given, name)) return given[name];
					assert.ok(REAL.includes(name), `unexpected import ${name}`);
					return load(name);
				},
				console: {
					log: (value) => seen.output.push(String(value)),
					error: (value) => seen.errors.push(value)
				},
				process: {
					argv: ['node', ENTRY, ...arguments_],
					platform,
					env: { RUNNER_TEMP: temporary, ...env },
					exit(code) {
						seen.exitCode = code;
						throw stopped;
					}
				}
			},
			{ filename: ENTRY }
		);
	} catch (error) {
		if (error !== stopped) seen.error = error;
	} finally {
		fs.rmSync(temporary, { recursive: true });
	}
	return seen;
}

module.exports = { dispatch };
