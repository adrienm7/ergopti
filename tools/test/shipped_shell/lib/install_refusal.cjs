// tools/test/shipped_shell/lib/install_refusal.cjs

/**
 * ==============================================================================
 * MODULE: Refused Installations
 * DESCRIPTION:
 * An installation that must stop before it changes anything: the same status, one
 * named reason, every file of the user as it was, and no right ever asked for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { plantInstaller } = require('./install_world.cjs');

/** The way a record spells a path. */
const spelled = (file) =>
	spawnSync('bash', ['-c', 'printf %q "$1"', 'x', file], { encoding: 'utf8' }).stdout;
/** One record of the installer. */
const record = (code, file) => `[install] code=${code} path=${spelled(file)}\n`;

/**
 * Makes the refusal cases of one test file.
 * @param {object} cases The open cases.
 * @returns {Function} `(name, arrange, said, options)`: arrange may return `args`, `env` and a `status`.
 */
function refusals(cases) {
	return (name, arrange, said, options = {}) =>
		cases.check(name, () => {
			const at = plantInstaller(cases, options);
			const { args = [], env, status = 1 } = arrange(at) || {};
			const before = at.files();
			const run = at.run(args, env);
			assert.equal(run.stderr, typeof said === 'function' ? said(at) : said);
			assert.equal(run.status, status);
			assert.deepEqual(at.files(), before, 'nothing changes');
			assert.deepEqual([at.calls('sudo'), at.calls('pkexec')], [[], []], 'no right is asked for');
		});
}

module.exports = { record, refusals, spelled };
