// tools/test/lib/update-proof.cjs

/**
 * ==============================================================================
 * MODULE: Update Proof Checks
 * DESCRIPTION:
 * What the gates of the Linux and Windows update proofs share: the one
 * workflow step that runs a proof, and the Python tests of its decisions.
 *
 * FEATURES & RATIONALE:
 * 1. A step that may be skipped, may fail unseen or reads a secret does not
 *    prove anything, so both gates refuse it here.
 * 2. The Python tests run for real on Linux, where every pipeline has them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const { reportNotExecuted } = require('./host-capabilities.cjs');

const DIAGNOSTICS = repoPaths.abs('tools', 'diagnostics', 'updates');

/**
 * Reads a proof's script.
 * @param {string} name File name in the diagnostics folder.
 * @returns {string}
 */
function readProof(name) {
	return fs.readFileSync(path.join(DIAGNOSTICS, name), 'utf8');
}

/**
 * The one workflow step that runs a proof.
 * @param {string} workflow Workflow file name.
 * @param {string} script Proof file name.
 * @returns {string} The step's text.
 * @throws {Error} When no step or several run it, or its red would not count.
 */
function proofStep(workflow, script) {
	const steps = fs
		.readFileSync(repoPaths.abs('github.workflows', workflow), 'utf8')
		.split(/\n(?= {6}- )/)
		.filter((text) => text.includes(`${script} run`));
	assert.equal(steps.length, 1, `one step of ${workflow} runs ${script}`);
	assert.doesNotMatch(steps[0], /secrets\.|continue-on-error/);
	return steps[0];
}

/**
 * Runs the Python tests of a proof's decisions; another host says it did not.
 * @param {string} subject What the tests hold, for that notice.
 * @param {string[]} names Test file names in the diagnostics folder.
 * @throws {Error} When a test fails or none ran.
 */
function runDecisions(subject, names) {
	if (process.platform !== 'linux') {
		reportNotExecuted(subject, 'the decisions are checked on a Linux host');
		return;
	}
	for (const name of names) {
		const run = spawnSync('python3', ['-B', path.join(DIAGNOSTICS, name)], { encoding: 'utf8' });
		assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
		assert.match(run.stderr, /Ran \d+ tests/, `${name} ran`);
	}
}

module.exports = { proofStep, readProof, runDecisions };
