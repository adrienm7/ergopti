// tools/test/test-ci-manual-lanes.cjs

/**
 * ==============================================================================
 * MODULE: Manual CI Lane Tests
 * DESCRIPTION:
 * A manual run of the pipeline selects some operating systems. These hold which
 * lanes each choice runs, and that the verdict refuses a missing, failed or
 * unexpectedly skipped job, through the command the workflow runs.
 *
 * ROOT CAUSE ENCODED:
 * Only a slow wiring test reached this verdict, so a manual run could pass with
 * a selected lane never run while every quick check stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const Lanes = require('../ci/scope/manual-ci-lanes.cjs');

const SCRIPT = path.join(__dirname, '..', 'ci', 'scope/manual-ci-lanes.cjs');
const OSES = ['windows', 'macos', 'linux'];
const lanesOf = (...chosen) => Object.fromEntries(OSES.map((os) => [os, chosen.includes(os)]));
const DISPATCH = 'workflow_dispatch';

function eachChoiceSelectsItsLanes() {
	for (const choice of [...OSES, 'windows+macos', 'windows+linux', 'macos+linux'])
		assert.deepEqual(Lanes.selectLanes(DISPATCH, choice), lanesOf(...choice.split('+')), choice);
	assert.deepEqual(Lanes.selectLanes(DISPATCH, 'all'), lanesOf(...OSES));
	assert.deepEqual(Lanes.selectLanes(DISPATCH), lanesOf(...OSES));
	assert.deepEqual(Lanes.selectLanes('push', 'linux'), lanesOf(...OSES));
	for (const choice of ['', 'Linux', 'linux+windows', 'toString', null, ['linux']])
		assert.throws(
			() => Lanes.selectLanes(DISPATCH, choice),
			/^Error: Invalid manual CI OS selection$/,
			String(choice)
		);
}

/** The needs context of a green manual run that chose these systems. */
function needs(...chosen) {
	const selected = lanesOf(...chosen);
	const outputs = { other: 'x' };
	for (const os of OSES) outputs[`lane_${os}`] = String(selected[os]);
	const jobs = { validate: { result: 'success', outputs }, core: { result: 'success' } };
	for (const os of OSES) jobs[os] = { result: selected[os] ? 'success' : 'skipped' };
	return jobs;
}

function theVerdictNeedsEveryJob() {
	const verdict = (jobs, selection = 'linux', event = DISPATCH) =>
		Lanes.verifyManualJobs(event, selection, jobs);
	assert.equal(verdict(needs('linux')), true);
	assert.equal(verdict(needs(...OSES), 'all'), true);
	assert.throws(() => verdict(needs('linux'), 'linux', 'push'), /verdict requires dispatch$/);
	const good = needs('linux');
	const { core: _, ...lacking } = good;
	for (const jobs of [null, 'jobs', [], {}, lacking, { ...good, more: { result: 'success' } }])
		assert.throws(() => verdict(jobs), /requires every job result$/, JSON.stringify(jobs));
	const outputs = good.validate.outputs;
	const { lane_macos: __, ...short } = outputs;
	for (const validate of [
		null,
		{ result: 'success' },
		{ result: 'success', outputs: 'lanes' },
		{ result: 'success', outputs: [] },
		{ result: 'success', outputs: short },
		{ result: 'success', outputs: { ...outputs, lane_bsd: 'false' } }
	])
		assert.throws(
			() => verdict({ ...good, validate }),
			/requires the selected lane outputs$/,
			JSON.stringify(validate)
		);
	assert.throws(
		() =>
			verdict({
				...good,
				validate: { result: 'success', outputs: needs(...OSES).validate.outputs }
			}),
		/lane output does not match the requested choice$/
	);
	for (const [job, result] of [
		['validate', 'failure'],
		['core', 'skipped'],
		['linux', 'skipped'],
		['linux', 'cancelled'],
		['windows', 'success'],
		['macos', undefined]
	]) {
		const jobs = needs('linux');
		jobs[job] = result === undefined ? null : { ...jobs[job], result };
		assert.throws(
			() => verdict(jobs),
			new RegExp(`did not reach its required result: ${job}$`),
			`${job} ${result}`
		);
	}
}

/** Runs the command and returns what it printed. */
function command(args, env) {
	return spawnSync(process.execPath, [SCRIPT, ...args], {
		encoding: 'utf8',
		env: { ...process.env, ...env }
	});
}

function theCommandWritesAndRefuses() {
	const env = { CI_EVENT: DISPATCH, CI_OS_SELECTION: 'macos' };
	const selected = command(['select'], env);
	assert.equal(selected.status, 0, selected.stderr);
	assert.equal(selected.stdout, 'lane_windows=false\nlane_macos=true\nlane_linux=false\n');
	const results = (jobs) => ({ ...env, CI_JOB_RESULTS: JSON.stringify(jobs) });
	const passed = command(['verdict'], results(needs('macos')));
	assert.equal(passed.status, 0, passed.stderr);
	assert.equal(passed.stdout, '[OK] Shared checks and selected native OS lanes passed.\n');
	const refused = (args, more, message) => {
		const done = command(args, more);
		assert.equal(done.status, 1, args.join(' '));
		assert.equal(done.stdout, '');
		assert.equal(done.stderr, `${message}\n`);
	};
	const failed = 'Manual CI job did not reach its required result: macos';
	refused(
		['verdict'],
		results(needs('linux', 'macos')),
		'Manual CI lane output does not match the requested choice'
	);
	refused(['verdict'], results({ ...needs('macos'), macos: { result: 'failure' } }), failed);
	refused(['verdict'], { ...env, CI_JOB_RESULTS: '{' }, 'Manual CI job results are not valid JSON');
	refused(['other'], env, 'Invalid manual CI lane command');
	for (const args of [[], ['select', 'select']])
		refused(args, env, 'Manual CI lane command requires one mode');
	const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(SCRIPT)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', '']);
}

eachChoiceSelectsItsLanes();
theVerdictNeedsEveryJob();
theCommandWritesAndRefuses();
console.log('PASS manual CI lanes: each choice runs its systems and a gap fails the verdict');
