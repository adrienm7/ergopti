// tools/test/test-renumber-suite-ordinals.cjs

/**
 * ==============================================================================
 * MODULE: Suite Ordinal Renumbering Gate
 * DESCRIPTION:
 * The suite renumbering tool (renumber-suite-ordinals.cjs) closes the gaps an
 * integration leaves. It used to find a check's ordinal only right after its
 * id, so a check with a field between them ("always") stopped the run halfway,
 * after it had already rewritten some suites. This gate runs it on scratch
 * suites: a field between the id and the ordinal is renumbered, and a check it
 * cannot find leaves every suite as it was.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const TOOL = repoPaths.abs('tools', 'dev', 'coordinator', 'renumber-suite-ordinals.cjs');

/**
 * Writes one suite.json the way the repository formats them.
 * @param {string} root Features folder.
 * @param {string} feature Feature folder name.
 * @param {Object[]} checks Suite checks.
 */
function writeSuite(root, feature, checks) {
	fs.mkdirSync(path.join(root, feature), { recursive: true });
	const suite = { schema_version: 1, feature, checks };
	fs.writeFileSync(
		path.join(root, feature, 'suite.json'),
		JSON.stringify(suite, null, '\t') + '\n'
	);
}

/**
 * Reads the ordinals of a scratch suite, in file order.
 * @param {string} root Features folder.
 * @param {string} feature Feature folder name.
 * @returns {number[]}
 */
function ordinals(root, feature) {
	const suite = JSON.parse(fs.readFileSync(path.join(root, feature, 'suite.json'), 'utf8'));
	return suite.checks.map((check) => check.ordinal);
}

const check = (id, ordinal, extra = {}) => ({ id, ...extra, ordinal, name: id, cmd: 'node' });

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'renumber-suite-'));
try {
	// A gap (2 is gone) and a field between an id and its ordinal.
	writeSuite(scratch, 'alpha', [check('a-1', 1), check('a-3', 3, { always: true })]);
	writeSuite(scratch, 'beta', [check('b-4', 4)]);
	const run = spawnSync(process.execPath, [TOOL, scratch], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(ordinals(scratch, 'alpha'), [1, 2], 'the check with "always" is renumbered');
	assert.deepEqual(ordinals(scratch, 'beta'), [3]);

	// A check whose ordinal the tool cannot find: nothing is written at all.
	writeSuite(scratch, 'alpha', [check('a-1', 1), check('a-5', 5)]);
	const beta = path.join(scratch, 'beta', 'suite.json');
	fs.writeFileSync(beta, fs.readFileSync(beta, 'utf8').replace('"ordinal": 3', '"ordinal": 7'));
	const gamma = { schema_version: 1, feature: 'gamma', checks: [check('g-9', 9)] };
	fs.mkdirSync(path.join(scratch, 'gamma'));
	// One line holds the whole check, which the tool's pattern does not read.
	fs.writeFileSync(path.join(scratch, 'gamma', 'suite.json'), JSON.stringify(gamma) + '\n');
	const before = ['alpha', 'beta', 'gamma'].map((feature) =>
		fs.readFileSync(path.join(scratch, feature, 'suite.json'), 'utf8')
	);
	const refused = spawnSync(process.execPath, [TOOL, scratch], { encoding: 'utf8' });
	assert.notEqual(refused.status, 0, 'an unmatched check fails the run');
	const after = ['alpha', 'beta', 'gamma'].map((feature) =>
		fs.readFileSync(path.join(scratch, feature, 'suite.json'), 'utf8')
	);
	assert.deepEqual(after, before, 'a failed run leaves every suite as it was');
	console.log('[OK] suite renumbering: fields between id and ordinal, and no partial write.');
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
