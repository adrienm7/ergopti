// tools/test/fixtures/macos-stage-chain.cjs
'use strict';

/** Records a wholly green macOS lane through the stage owner itself, for the tests that alter one receipt. */
const roles = require('../../ci/verdicts/macos-stage-roles.cjs');

/** An unpublished push, with the smallest scenario list that fills three lots. */
const context = {
	source_sha: 'a'.repeat(40),
	run_id: '1234',
	event_name: 'push',
	release: false,
	complete: false,
	scenarios: ['clean', 'karabiner_config', 'upgraded']
};
/** The host a cell runs on. */
const host = (cell) => ({
	os: cell.runner === 'ubuntu-latest' ? 'linux' : 'darwin',
	architecture: cell.architecture.endsWith('amd64') ? 'x64' : 'arm64'
});
/**
 * The successful direct aggregates the job of a receiving stage's first cell
 * is given: every job of the predecessor stages, then the jobs of its own
 * stage it needs (the E2E job needs the managed Ollama build job).
 */
function needsOf(receiver, result = 'success') {
	const job = roles.jobOf(receiver, roles.plan(receiver, context)[0], context);
	return Object.fromEntries(
		[
			...roles.PREDECESSORS[receiver].flatMap((stage) => roles.STAGE_JOBS[stage]),
			...(roles.JOB_NEEDS[job] ?? [])
		].map((name) => [name, { result }])
	);
}
/** Admits one receiving stage from its predecessors' receipts, as the workflow does. */
function admitted(receiver, all, ctx = context, attempt = 1) {
	// Integration and Build are single fixed cells: no human lot matrix to admit.
	const displayed = ['integration', 'build'].includes(receiver)
		? undefined
		: roles.displayPlan(receiver, ctx);
	return roles.admit(
		receiver,
		displayed?.matrix.lot[0],
		displayed?.metadata,
		needsOf(receiver),
		ctx,
		attempt,
		() => roles.PREDECESSORS[receiver].flatMap((stage) => all[stage])
	);
}
/** Every receipt of a wholly green run, and its proof. */
function complete(ctx = context, attempt = 1) {
	const all = {};
	for (const stage of roles.STAGES) {
		const prior =
			stage === 'unit' ? { context: ctx, chain: [] } : admitted(stage, all, ctx, attempt);
		all[stage] = roles
			.plan(stage, ctx)
			.map((cell) => roles.record(stage, cell, 'success', prior, ctx, host(cell), attempt));
	}
	const proof = roles.union('testbuild', all.testbuild, 'success', ctx, attempt);
	return { all, proof };
}

module.exports = { admitted, complete, context, host, needsOf };
