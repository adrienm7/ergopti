// tools/test/test-dev-site-publication.cjs

/**
 * ==============================================================================
 * TEST MODULE: Publication of the Site a dev Run Tested
 * DESCRIPTION:
 * Holds the automatic publication of ergopti.fr/dev to the runs whose site jobs
 * all passed, once each, with dev's own workflow and never the one of main.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const YAML = require('yaml');
const { abs } = require('../lib/repo-paths.cjs');
const { SITE_CHAIN_JOB_NAMES, SITE_TEST_JOBS } = require('../ci/site-deploy-admission.cjs');
const { DEPLOY, isPublishing, publishDevSite } = require('../ci/dev-site-publication.cjs');

const PREFIX = '/repos/o/r';
const RUN = { id: 7, head_branch: 'dev' };
const ENDED = '2026-12-24T12:29:30Z';
const job = (name, conclusion, completed_at = ENDED) => ({ name, conclusion, completed_at });
const BUILDS = ['Common / Build (Dev site)', 'Common / Install and launch (Dev site)'];
const green = [...SITE_TEST_JOBS, ...BUILDS].map((name) => job(name, 'success'));

/** Publishes one attempt; returns what it asked GitHub for and what it said. */
function publish(jobs, { sent = null, deployments = [], refuse = () => {} } = {}) {
	const posts = [];
	let text = '';
	const answer = publishDevSite(
		{ prefix: PREFIX, run: RUN, jobs, sent },
		{
			read: (endpoint) => {
				assert.ok(endpoint.startsWith(`${PREFIX}/actions/workflows/${DEPLOY}/runs?`), endpoint);
				return { workflow_runs: deployments };
			},
			post: (endpoint, fields) => {
				refuse(endpoint);
				posts.push([endpoint.slice(PREFIX.length), fields]);
			},
			summary: (line) => (text += line)
		}
	);
	return { answer, posts, text };
}

const dispatch = [`/actions/workflows/${DEPLOY}/dispatches`, { ref: 'dev', 'inputs[run_id]': '7' }];

// A red elsewhere holds nothing back.
const red = job('Windows / Unit tests (core)', 'failure', '2026-12-24T12:20:00Z');
const sent = publish([...green, red]);
assert.deepEqual(sent.posts, [dispatch]);
assert.equal(sent.answer, Date.parse(ENDED));

// A skipped chain publishes too: the plan names the green run whose site it keeps.
const skipped = SITE_CHAIN_JOB_NAMES.map((name) => job(name, 'skipped'));
assert.deepEqual(publish(skipped).posts, [dispatch]);

// Nothing else is a tested site.
for (const [why, jobs] of [
	['a site job failed', [...green.slice(1), job(green[0].name, 'failure')]],
	['a site job is missing', green.slice(1)],
	['some of them never ran', [...green.slice(1), job(green[0].name, 'skipped')]],
	['the run has no site job', [red]]
]) {
	const { posts, text } = publish(jobs);
	assert.deepEqual(posts, [], why);
	assert.match(text, /no site to publish/, why);
}

// The next attempt lists the same jobs as copies; a site tested again is new.
assert.deepEqual(publish(green, { sent: sent.answer }).posts, []);
const again = green.map((one) => ({ ...one, completed_at: '2026-12-24T13:00:00Z' }));
assert.deepEqual(publish(again, { sent: sent.answer }).posts, [dispatch]);

// The older workflow of main started for the same run: it is stopped, and nothing else is.
const started = (id, fields) => ({
	id,
	event: 'workflow_run',
	status: 'in_progress',
	created_at: '2026-12-24T12:29:37Z',
	...fields
});
const deployments = [
	started(1),
	started(2, { event: 'workflow_dispatch' }),
	started(3, { status: 'completed' }),
	started(4, { created_at: '2026-12-24T12:00:00Z' })
];
assert.deepEqual(publish(green, { deployments }).posts, [
	dispatch,
	['/actions/runs/1/cancel', undefined]
]);
// One that ended meanwhile cannot be: said, and the publication goes on.
const late = publish(green, {
	deployments,
	refuse: (endpoint) => {
		if (endpoint.endsWith('/cancel')) throw new Error('HTTP 409');
	}
});
assert.deepEqual(late.posts, [dispatch]);
assert.match(late.text, /could not be cancelled: HTTP 409/);

// The publication itself is not swallowed when GitHub refuses it.
assert.throws(
	() =>
		publish(green, {
			refuse: () => {
				throw new Error('HTTP 403');
			}
		}),
	/HTTP 403/
);

// While it goes on, nothing may put the run back to queued.
const isGoing = (runs, poll) => isPublishing(PREFIX, green, poll, () => ({ workflow_runs: runs }));
assert.equal(isGoing([], 0), true, 'not created yet');
assert.equal(isGoing([], 2), false, 'there is none');
assert.equal(isGoing([started(2)], 9), true);
assert.equal(isGoing([started(3, { status: 'completed' })], 0), false);
assert.throws(() => isPublishing(PREFIX, [], 0, () => {}), /no end time/);

// The workflow: dispatched for dev, listening to CI for main alone.
const workflow = YAML.parse(fs.readFileSync(abs('github.workflows', DEPLOY), 'utf8'));
assert.deepEqual(workflow.on.workflow_run.branches, ['main']);
assert.equal(workflow.on.workflow_dispatch.inputs.run_id.required, true);
console.log('[OK] a dev run publishes the site it tested, once, with the workflow of dev.');
