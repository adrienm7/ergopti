// tools/test/lib/host-prerequisites.cjs

/**
 * ==============================================================================
 * MODULE: Host Prerequisite Probes
 * DESCRIPTION:
 * Answers, for the prerequisites a JS check declares in its suite.json entry
 * ("requires"), whether this host has them. verify-change asks only about a
 * check that failed, and reports one whose prerequisite is missing as not run
 * here instead of as a regression of the change.
 *
 * FEATURES & RATIONALE:
 * 1. Each prerequisite has one explicit probe of the capability itself, never
 *    a reading of the failed check's error text.
 * 2. Only a local host may lack one. On GitHub Actions every probe reports
 *    present, so a red there always stays a red: the hosted runners must
 *    provide every prerequisite.
 * ==============================================================================
 */

'use strict';

const os = require('node:os');
const { spawnSync } = require('node:child_process');
const { HOST_PREREQUISITES } = require('./js-feature-inventory.cjs');
const { canCreateSymlinks } = require('./host-capabilities.cjs');

// A probe answers in well under this; a hung interpreter shim counts as absent.
const PROBE_TIMEOUT_MS = 20000;

/**
 * Whether a command runs and exits 0.
 * @param {string} command Executable.
 * @param {string[]} args Arguments.
 * @returns {boolean} Whether it ran successfully.
 */
function runs(command, args) {
	const result = spawnSync(command, args, {
		encoding: 'utf8',
		timeout: PROBE_TIMEOUT_MS,
		windowsHide: true,
		cwd: os.tmpdir()
	});
	return !result.error && result.status === 0;
}

/** The probes, each returning null when present or why it is missing. */
const PROBES = {
	// Windows ships a python3 alias that opens the Store instead of running.
	python3: () => (runs('python3', ['--version']) ? null : 'no working python3 on PATH'),
	pwsh: () => (runs('pwsh', ['-NoProfile', '-Command', 'exit 0']) ? null : 'no pwsh on PATH'),
	symlink: () =>
		canCreateSymlinks()
			? null
			: 'this account cannot create symlinks (EPERM); enable Developer Mode to run it here',
	'git-long-paths': () => {
		if (process.platform !== 'win32') return null;
		const result = spawnSync('git', ['config', '--get', 'core.longpaths'], {
			encoding: 'utf8',
			cwd: os.tmpdir(),
			windowsHide: true
		});
		return result.status === 0 && result.stdout.trim() === 'true'
			? null
			: 'git core.longpaths is not true, so git refuses paths over 260 characters';
	}
};

const cache = new Map();

/**
 * Names the declared prerequisites this host lacks.
 * @param {string[]} names Declared prerequisite names.
 * @param {{hostedCi?: boolean, probes?: object}} [options] Test seams.
 * @returns {{name: string, why: string}[]} Missing prerequisites.
 */
function missingPrerequisites(names, options = {}) {
	const hostedCi = options.hostedCi ?? process.env.GITHUB_ACTIONS === 'true';
	const probes = options.probes || PROBES;
	if (hostedCi) return [];
	const missing = [];
	for (const name of names) {
		if (!HOST_PREREQUISITES.includes(name)) throw new Error(`unknown host prerequisite ${name}`);
		const key = options.probes ? null : name;
		let why;
		if (key && cache.has(key)) why = cache.get(key);
		else {
			why = probes[name]();
			if (key) cache.set(key, why);
		}
		if (why) missing.push({ name, why });
	}
	return missing;
}

module.exports = { PROBES, missingPrerequisites };
