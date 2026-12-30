// tools/test/lib/browser-archive-steps.cjs
/** The steps that keep the browsers' Ubuntu archives between runs, as a job must call them. */
'use strict';

const pipeline = require('../ci-pipeline.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const ACTIONS_REL = `${rel('github')}/actions`;
const RESTORE = `./${ACTIONS_REL}/restore-browser-archives`;
const KEEP = `./${ACTIONS_REL}/save-browser-archives`;

/** The restore call of a job; one that keeps the archives afterwards names it. */
function restoreStep(id) {
	const name = "Restore the browsers' Ubuntu archives";
	return id ? { name, id, uses: RESTORE } : { name, uses: RESTORE };
}

const KEEP_STEP = {
	name: "Keep the browsers' Ubuntu archives",
	if: '${{ !cancelled() }}',
	uses: KEEP,
	with: { matched_key: '${{ steps.browser-archives.outputs.matched_key }}' }
};

/**
 * The conditions of those steps. The jobs that install both browsers keep the
 * archives also after a stopped install, so the next run resumes (2026-11-05).
 */
const CONDITIONS = [
	[KEEP_STEP.name, KEEP_STEP.if],
	['Name the used browser archive set', '${{ !cancelled() }}'],
	[
		'Save the browser archive cache',
		"${{ !cancelled() && steps.used.outputs.count != '0' && steps.used.outputs.key != inputs.matched_key }}"
	]
];
function conditions(workflow) {
	return ['common-e2e', 'common-testbuild'].flatMap((job) =>
		CONDITIONS.map(([name, condition]) => [workflow, job, name, condition])
	);
}

/** Leaves each job the steps it declares: the loader lists an action's own after its call. */
function keepDeclaredSteps(...jobs) {
	const unrolled = new Set(
		pipeline
			.actions()
			.filter((action) => [RESTORE, KEEP].includes(`./${action.rel.replace(/\/action\.yml$/, '')}`))
			.flatMap(({ text }) => [...text.matchAll(/^ {4}- name: (.+)$/gm)].map((match) => match[1]))
	);
	for (const job of jobs) job.steps = job.steps.filter((step) => !unrolled.has(step.name));
}

/** The steps that judge the site, which no condition may skip: keeping archives judges nothing. */
function judgedSteps(job) {
	return job.steps.filter((step) => step.name !== KEEP_STEP.name);
}

module.exports = {
	ACTIONS_REL,
	KEEP_STEP,
	restoreStep,
	conditions,
	keepDeclaredSteps,
	judgedSteps
};
