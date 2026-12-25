// tools/test/test-dev-site-publication.cjs

/**
 * ==============================================================================
 * TEST MODULE: Publication of the Site a dev Run Tested
 * DESCRIPTION:
 * Holds ergopti.fr/dev to a site that passed: the run sends it once Common is
 * green, without waiting for the other lanes, and Deploy site admits a run that
 * has not ended for that reason alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const YAML = require('yaml');
const { abs, rel } = require('../lib/repo-paths.cjs');
const { admitProducer } = require('../ci/release/site-deploy-admission.cjs');
const { fixture, reader, producerPlan } = require('./fixtures/site-deploy-admission-controls.cjs');

const VERDICT = 'Common / Verdict (All mandatory results)';
const read = (name) => YAML.parse(fs.readFileSync(abs('github.workflows', name), 'utf8'));

/** Admits a run of a branch that is still going, with the Common verdicts listed. */
function admit(verdicts, { target = 'dev', change = () => {} } = {}) {
	const model = fixture(target);
	Object.assign(model.run, { status: 'in_progress', conclusion: null });
	verdicts.forEach((conclusion, at) =>
		model.jobs.push({
			...model.jobs.at(-1),
			id: 900 + at,
			name: VERDICT,
			status: conclusion === null ? 'in_progress' : 'completed',
			conclusion
		})
	);
	change(model);
	return admitProducer(
		model.selection,
		reader(model).readApi,
		() => {},
		producerPlan(model.selection)
	);
}

async function admission() {
	const going = await admit(['success']);
	assert.equal(going.target, 'dev');
	// A red of another lane, or the end of the run meanwhile, changes nothing of the site.
	await admit(['success'], {
		change: (model) => {
			model.jobs.push({
				...model.jobs.at(-1),
				id: 950,
				name: 'Windows / Unit tests (core)',
				conclusion: 'failure'
			});
			model.finalRun = { ...model.run, status: 'completed', conclusion: 'failure' };
		}
	});
	for (const [why, verdicts, options] of [
		['Common has not ended', [null]],
		['Common is red', ['failure']],
		['Common has no verdict', []],
		['two jobs claim to be the verdict', ['success', 'success']],
		['main publishes from a whole green run', ['success'], { target: 'main' }]
	])
		await assert.rejects(admit(verdicts, options), /producer must be a completed/, why);
	// The run may not change under the admission.
	await assert.rejects(
		admit(['success'], {
			change: (model) => {
				model.finalRun = { ...model.run, run_attempt: 3 };
			}
		}),
		/changed during metadata/
	);
}

/** The run sends the site itself, with the workflow of dev. */
function wiring() {
	const job = read('ci.yml').jobs['dev-site'];
	assert.deepEqual(job.needs, ['validate', 'core'], 'no other lane holds the site back');
	assert.equal(
		job.if,
		"github.event_name == 'push' && github.ref == 'refs/heads/dev'",
		'without a status function, a red Common sends nothing'
	);
	assert.deepEqual(job.permissions, { actions: 'write' });
	assert.equal(job.steps.length, 1, 'the job runs no code of the commit with that token');
	assert.match(job.steps[0].run, /workflows\/deploy-site\.yml\/dispatches"/);
	assert.match(
		job.steps[0].run,
		/-f ref="\$GITHUB_REF_NAME" -f "inputs\[run_id\]=\$GITHUB_RUN_ID"/
	);

	// What a complete run adds: it is called with no secret, and the watch of the Macs
	// GitHub did not have runs no code of the commit with its token either.
	const { complete, follow } = read('ci.yml').jobs;
	assert.equal(complete.uses, `./${rel('github.workflows', 'ci-complete.yml')}`);
	assert.deepEqual(complete.with, {
		release: "${{ needs.validate.outputs.release == 'true' }}"
	});
	assert.equal(complete.secrets, undefined);
	assert.deepEqual(follow.permissions, { actions: 'write' });
	assert.equal(follow.steps.length, 1);

	const deploy = read('deploy-site.yml');
	assert.deepEqual(deploy.on.workflow_run.branches, ['main']);
	assert.equal(deploy.on.workflow_dispatch.inputs.run_id.required, true);
}

wiring();
admission().then(
	() => console.log('[OK] a dev run publishes the site it tested as soon as Common is green.'),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
