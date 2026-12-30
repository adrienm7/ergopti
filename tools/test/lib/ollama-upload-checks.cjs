// tools/test/lib/ollama-upload-checks.cjs

/**
 * ==============================================================================
 * MODULE: Managed Ollama Upload Checks
 * DESCRIPTION:
 * What test-managed-ollama-handoff.cjs asks of an upload GitHub refuses: it is
 * tried again, and a receiver whose toolchain step was skipped names that step.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const repoPaths = require('../../lib/repo-paths.cjs');
const Handoff = require('../../ci/release/managed-ollama-handoff.cjs');
const { requireToolchain } = require('../../ci/release/managed-ollama-toolchain.cjs');
const { CONTRACT } = require('../fixtures/ollama-producer-tree.cjs');

/**
 * @param {{steps: object[], hand: object, qualifiedUpload: object, root: string}} cell The end-to-end job.
 * @returns {number} How many controls ran.
 */
function checkRetriedUploads({ steps, hand, qualifiedUpload, root }) {
	// GitHub's artifact service once refused one evidence file of the Intel cell, and every
	// later step that runs only on success was skipped. An upload other steps or another
	// job wait for is tried again (upload-refused-2026-12-26).
	const RETRYING_UPLOAD = `./${repoPaths.rel('github')}/actions/upload-artifact`;
	const runtimeSteps = steps.filter(
		(step) =>
			/'managed-ollama-native'/.test(step.if ?? '') &&
			!step.if.includes("env.MACOS_STAGE_SCENARIO != 'runtime'")
	);
	const heldUploads = runtimeSteps
		.slice(0, runtimeSteps.indexOf(qualifiedUpload) + 1)
		.filter((step) => /actions\/upload-artifact/.test(step.uses ?? ''));
	assert.equal(heldUploads.length, 5, 'the runtime cell uploads its evidence between its proofs');
	// The clock's upload keeps the plain action its frozen contract names.
	const retried = heldUploads.filter((step) => !step.with.name.startsWith('native-http-clock-'));
	assert.equal(retried.length, 4);
	for (const step of [hand, ...retried])
		assert.equal(step.uses, RETRYING_UPLOAD, step.name + ' is tried again when GitHub refuses it');
	const uploadAction = YAML.parse(
		fs.readFileSync(path.join(root, RETRYING_UPLOAD, 'action.yml'), 'utf8')
	);
	const [firstTry, pause, secondTry, refusal] = uploadAction.runs.steps;
	assert.equal(uploadAction.runs.steps.length, 4);
	for (const attempt of [firstTry, secondTry]) {
		assert.equal(attempt.uses, 'actions/upload-artifact@v4');
		// Its failure is judged by the last step, or the second try would never run.
		assert.equal(attempt['continue-on-error'], true);
		for (const input of Object.keys(uploadAction.inputs).filter((name) => name !== 'overwrite'))
			assert.equal(attempt.with[input], '${{ inputs.' + input + ' }}');
	}
	assert.equal(secondTry.with.overwrite, true, 'the first try may have left the artifact');
	for (const step of [pause, secondTry, refusal])
		assert.match(step.if, /^\$\{\{ !cancelled\(\) && steps\.first\.outcome == 'failure'/);
	assert.match(refusal.if, /steps\.second\.outcome != 'success'/);
	assert.match(refusal.run, /^exit 1$/m, 'an artifact GitHub refused twice fails the step');
	for (const step of [hand, ...retried])
		for (const input of Object.keys(step.with))
			assert.ok(input in uploadAction.inputs, `${step.name}: the action drops ${input}`);
	return 5;
}

/**
 * @param {Function} producerTree Plants what a build cell leaves behind.
 * @param {Function} withScratch Runs in a folder of its own.
 * @param {object} context The planted run.
 * @returns {Promise<number>} How many controls ran.
 */
async function checkToolchainPaths(producerTree, withScratch, context) {
	// The same day, the receiver ran without the toolchain step's paths and said only
	// « The "path" argument must be of type string. Received undefined ».
	withScratch((scratch) => {
		const environment = { ...producerTree(scratch, context), ERGOPTI_OLLAMA_ASSET: undefined };
		assert.throws(
			() => Handoff.producerSources(CONTRACT, 'amd64', environment),
			/^Error: ERGOPTI_OLLAMA_ASSET not set in this cell$/
		);
	});
	const steps = [
		{ name: 'Set up job', conclusion: 'success' },
		{ name: 'Retain selected-release native ownership receiving', conclusion: 'failure' },
		{ name: 'Admit the canonical native toolchain and public inputs', conclusion: 'skipped' },
		{ name: 'Receive independent native HTTP clock', conclusion: 'failure' },
		{ name: 'Receive the clean native source asset', conclusion: null }
	];
	const environment = { RUNNER_TEMP: '/tmp' };
	await assert.rejects(
		requireToolchain(environment, async () => ({ steps })),
		(error) => {
			assert.match(error.message, /^ERGOPTI_OLLAMA_ASSET, .* not set: the toolchain step/);
			assert.match(error.message, /« Retain selected-release native ownership receiving »/);
			assert.match(error.message, /GitHub refused the upload/);
			return true;
		}
	);
	// A cell GitHub does not list, or lists without a failure, says so.
	for (const cell of [undefined, {}, { steps: steps.slice(0, 1) }])
		await assert.rejects(
			requireToolchain(environment, async () => cell),
			/did not run\. GitHub lists no failed step before this one\.$/
		);
	await requireToolchain(
		{
			ERGOPTI_OLLAMA_ASSET: 'a',
			ERGOPTI_OLLAMA_CATALOGUE: 'b',
			ERGOPTI_OLLAMA_BUILD_ROOT: 'c',
			RUNNER_TEMP: 'd'
		},
		() => assert.fail('a cell that holds its paths asks GitHub nothing')
	);
	return 4;
}

module.exports = { checkRetriedUploads, checkToolchainPaths };
