// tools/test/test-ci-stage-status.cjs

/**
 * ==============================================================================
 * TEST MODULE: Every Job Of A Lane Counts
 * DESCRIPTION:
 * Holds the verdict of the Windows and the Linux lane to every job of its lane:
 * they run side by side, so a job the verdict does not read could be red, or never
 * run, in a green lane.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const YAML = require('yaml');
const { abs } = require('../lib/repo-paths.cjs');
const { COMPLETE_ONLY_JOBS, complete } = require('../ci/verdicts/ci-stage-status.cjs');

// The jobs of each lane, written here apart from the module under test.
const LANES = {
	windows: ['test-ahk', 'integration-ahk', 'e2e-ahk', 'package-windows', 'launch-windows'],
	linux: [
		'test-linux',
		'integration-linux',
		'integration-linux-distros',
		'e2e-linux',
		'package-linux',
		'install-linux'
	]
};
const DISTROS = 'integration-linux-distros';
const needsOf = (lane, results = {}) =>
	Object.fromEntries(
		LANES[lane].map((name) => [name, { result: results[name] ?? 'success', outputs: {} }])
	);
const judge = (lane, results, level = 'true') =>
	complete(lane, JSON.stringify(needsOf(lane, results)), level);

for (const [lane, names] of Object.entries(LANES)) {
	assert.deepEqual(
		judge(lane),
		Object.fromEntries(names.map((name) => [name, { result: 'success' }])),
		'what the evidence of the lane is read with'
	);
	for (const name of names)
		for (const result of ['failure', 'cancelled', 'skipped'])
			assert.throws(
				() => judge(lane, { [name]: result }),
				new RegExp(`${name} ended as ${result}`)
			);
	// Each red is named, not the first alone.
	const [one, , other] = names;
	assert.throws(
		() => judge(lane, { [one]: 'failure', [other]: 'cancelled' }),
		new RegExp(`${one} ended as failure[^]*${other} ended as cancelled`)
	);
	// A job the verdict does not need, or a foreign one, would gate nothing.
	const { [one]: _, ...lacking } = needsOf(lane);
	for (const needs of [lacking, { ...needsOf(lane), foreign: { result: 'success' } }, {}])
		assert.throws(() => complete(lane, JSON.stringify(needs), 'true'), /every job of its lane/);
}

// What only a complete run makes is skipped in the others, and nothing else may be.
assert.deepEqual(COMPLETE_ONLY_JOBS, [DISTROS]);
assert.equal(judge('linux', { [DISTROS]: 'skipped' }, 'false')[DISTROS].result, 'skipped');
assert.throws(() => judge('linux', {}, 'false'), /integration-linux-distros ended as success/);
assert.throws(() => judge('linux', { [DISTROS]: 'skipped' }, 'true'), /ended as skipped/);
assert.throws(
	() => judge('linux', { [DISTROS]: 'skipped', 'e2e-linux': 'skipped' }, 'false'),
	/e2e-linux ended as skipped/
);
for (const level of [undefined, '', 'yes'])
	assert.throws(() => complete('linux', JSON.stringify(needsOf('linux')), level), /level/);
assert.throws(() => complete('macos', '{}', 'true'), /Unknown OS/);

/** The workflow runs the check on its real results, before it reads any evidence. */
for (const [lane, names] of Object.entries(LANES)) {
	const { jobs } = YAML.parse(fs.readFileSync(abs('github.workflows', `ci-${lane}.yml`), 'utf8'));
	const verdict = jobs[`${lane}-ok`];
	assert.deepEqual(verdict.needs, names);
	assert.equal(verdict.if, 'always() && inputs.tail');
	const step = verdict.steps.find(({ run }) => run?.includes('ci-stage-status.cjs'));
	assert.match(
		step.run,
		new RegExp(`^set -euo pipefail\\nNEEDS="\\$\\(node .*complete ${lane}\\)"`)
	);
	assert.equal(step.env.NEEDS, '${{ toJSON(needs) }}');
	assert.equal(step.env.COMPLETE, '${{ inputs.complete }}');
	assert.equal(step['continue-on-error'], undefined);
	// Every other job of the file is the verdict of a run without the later stages.
	const others = Object.keys(jobs).filter((id) => !names.includes(id));
	assert.deepEqual(others, [`${lane}-ok`, `${lane}-rows-ok`]);
	assert.equal(jobs[`${lane}-rows-ok`].if, 'always() && !inputs.tail');
	assert.deepEqual(jobs[`${lane}-rows-ok`].needs, [names[0]]);
	assert.equal(jobs[DISTROS]?.if, lane === 'linux' ? 'inputs.tail && inputs.complete' : undefined);
}

const command = (needs) =>
	spawnSync(
		process.execPath,
		[abs('tools.ci', 'verdicts/ci-stage-status.cjs'), 'complete', 'windows'],
		{
			encoding: 'utf8',
			env: { ...process.env, NEEDS: JSON.stringify(needs), COMPLETE: 'false' }
		}
	);
assert.equal(command(needsOf('windows')).status, 0);
const red = command(needsOf('windows', { 'e2e-ahk': 'failure' }));
assert.equal(red.status, 1);
assert.equal(red.stdout, '', 'a refused lane hands nothing to the next reader');
assert.match(red.stderr, /::error::e2e-ahk ended as failure/);
for (const args of [[], ['complete'], ['complete', 'windows', 'extra'], ['finish', 'windows']]) {
	const refused = spawnSync(
		process.execPath,
		[abs('tools.ci', 'verdicts/ci-stage-status.cjs'), ...args],
		{
			encoding: 'utf8',
			env: { ...process.env, NEEDS: JSON.stringify(needsOf('windows')), COMPLETE: 'true' }
		}
	);
	assert.equal(refused.status, 1, args.join(' '));
	assert.match(refused.stderr, /::error::Use complete and one OS/);
	assert.equal(refused.stdout, '');
}
console.log('[OK] the Windows and Linux verdicts read every job of their lane.');
