// tools/test/lib/source-bound-gates.cjs

/**
 * ==============================================================================
 * MODULE: Source-bound Gates
 * DESCRIPTION:
 * The native Linux gates that qualify one exact commit, and the variable that
 * names it. CI sets it to the pushed SHA; without it these gates refused every
 * local host before running anything, and were read as red everywhere.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');

const SOURCE_BOUND_GATES = new Set([
	'linux-updater-temp-native',
	'linux-updater-archive-native',
	'linux-managed-http-native'
]);

/**
 * The environment a gate needs to know which commit it qualifies.
 * @param {string} gate Gate name.
 * @param {string} root Checkout the gate runs in.
 * @returns {Record<string, string>} Extra variables; none for another gate.
 */
function sourceBoundEnvironment(gate, root) {
	if (!SOURCE_BOUND_GATES.has(gate)) return {};
	const head = execFileSync('git', ['rev-parse', 'HEAD'], {
		cwd: root,
		encoding: 'utf8',
		env: isolatedGitEnv()
	});
	return { ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: head.trim() };
}

module.exports = { sourceBoundEnvironment };
