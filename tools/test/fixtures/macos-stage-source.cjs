// tools/test/fixtures/macos-stage-source.cjs
'use strict';

const START = require('./lane-start-conditions.cjs');

// The one admission of the E2E cells: Integration green, the native builds over.
const E2E_CONDITION = "${{ !cancelled() && needs.integration-hs.result == 'success' }}";
// The Apple silicon jobs beside the stages, which no release runs, and their verdict.
const APPLE_CONDITIONS = Object.freeze({
	'apple-ollama-build': '${{ !inputs.release }}',
	'apple-e2e': E2E_CONDITION.replace('&&', '&& !inputs.release &&'),
	'apple-launch': START.launch.replace('&&', '&& !inputs.release &&'),
	'apple-ok': 'always() && inputs.tail && !inputs.release',
	'apple-unproven': "always() && needs.apple-ok.outputs.unproven != ''"
});
/** What spares the run a missing Mac: every job here but the verdict that judges failures. */
const APPLE_TOLERANCE = "${{ github.ref_name != 'main' }}";
/** The continue-on-error a job of the lane must carry; none, whatever the stage, but these. */
const toleranceOf = (id) =>
	Object.hasOwn(APPLE_CONDITIONS, id) && id !== 'apple-ok' ? APPLE_TOLERANCE : null;

/** Selects actual guarded role steps; job graph and source predicates remain unchanged. */
const assert = require('node:assert/strict');
const raw = require('../ci-pipeline.cjs');
const stage = Object.freeze({
	'test-hs': 'test-hs',
	'integration-hs': 'integration-hs',
	'e2e-hs': 'e2e-hs',
	'e2e-ollama-build': 'e2e-ollama-build',
	'tooltip-canvas': 'e2e-hs',
	'managed-ollama-native': 'e2e-hs',
	'managed-ollama-build': 'e2e-ollama-build',
	'item36-native': 'e2e-hs',
	'launcher-native': 'e2e-hs',
	'lease-silence-native': 'e2e-hs',
	'package-macos': 'package-macos',
	launch: 'launch',
	'cold-bootstrap-native': 'launch',
	'macos-ok': 'macos-ok'
});
/** Every job of the lane, in order: its needs and its stage. */
const GRAPH = [
	['test-hs', [], 'unit'],
	['integration-hs', ['test-hs'], 'integration'],
	// A matrix cell cannot need another cell: the managed Ollama builds run
	// in their own E2E job, which the receiving E2E job and Build need.
	['e2e-ollama-build', ['integration-hs'], 'e2e'],
	['e2e-hs', ['integration-hs', 'e2e-ollama-build'], 'e2e'],
	['package-macos', ['e2e-ollama-build', 'e2e-hs'], 'build'],
	['launch', ['package-macos'], 'testbuild'],
	// Beside the stages: nothing but their own verdict needs one of these.
	['apple-ollama-build', ['integration-hs'], 'e2e'],
	['apple-e2e', ['integration-hs', 'apple-ollama-build'], 'e2e'],
	['apple-launch', ['package-macos'], 'testbuild'],
	['macos-ok', ['launch'], 'verdict'],
	// A verdict of what ran, then the cells nobody ran, shown in red beside the run.
	['apple-ok', ['package-macos', 'apple-ollama-build', 'apple-e2e', 'apple-launch'], 'judgement'],
	['apple-unproven', ['apple-ok'], 'verdict'],
	['macos-rows-ok', ['test-hs'], 'rows-verdict']
];
/** The condition a lane job must carry: its own, else its stage's. */
function admission(id, stageCondition) {
	return { ...START, ...APPLE_CONDITIONS, 'e2e-hs': E2E_CONDITION }[id] ?? stageCondition ?? null;
}
function expression(value) {
	return value
		.trim()
		.replace(/^\$\{\{\s*/, '')
		.replace(/\s*\}\}$/, '')
		.trim();
}
/** Transpose an independently authored old step's metadata to its admitted cell fields. */
function metadata(value, role) {
	assert.ok(Object.hasOwn(stage, role), 'Unknown Mac role');
	if (typeof value === 'string')
		return value.replace(/matrix\.(role|runner|architecture|scenario)/g, (_, field) =>
			role === 'test-hs'
				? 'fromJSON(steps.stage-selection.outputs.cell).' + field
				: 'env.MACOS_STAGE_' + field.toUpperCase()
		);
	if (Array.isArray(value)) return value.map((part) => metadata(part, role));
	if (value && typeof value === 'object')
		return Object.fromEntries(
			Object.entries(value).map(([key, part]) => [key, metadata(part, role)])
		);
	return value;
}
function condition(role, predicate = null) {
	assert.ok(Object.hasOwn(stage, role), 'Unknown Mac role');
	// The unit and integration cells run on the stubbed host without role guards.
	if (role === 'test-hs' || role === 'integration-hs' || role === 'macos-ok') return predicate;
	const parts = ["steps.stage-admission.outcome == 'success'"];
	if (role !== 'package-macos') parts.push("env.MACOS_STAGE_ROLE == '" + role + "'");
	if (['item36-native', 'lease-silence-native'].includes(role))
		parts.push("(github.event_name == 'workflow_dispatch' && !inputs.release)");
	if (predicate) parts.push('(' + expression(metadata(predicate, role)) + ')');
	return '${{ ' + parts.join(' && ') + ' }}';
}
function selected(job, role) {
	assert.ok(Object.hasOwn(stage, role), 'Unknown Mac role');
	const marker = "env.MACOS_STAGE_ROLE == '" + role + "'";
	const found = raw.steps(job).filter((step) => raw.stepField(step.body, 'if')?.includes(marker));
	assert.ok(found.length > 0, 'Missing Mac role ' + role);
	for (const step of found) {
		const predicate = raw.stepField(step.body, 'if');
		const prefix = condition(role).slice(0, -3);
		assert.ok(
			predicate === condition(role) || predicate.startsWith(prefix + ' && ('),
			'Unadmitted Mac role predicate'
		);
	}
	return found;
}
function body(source, role) {
	assert.ok(Object.hasOwn(stage, role), 'Unknown Mac role');
	const jobs = raw
		.jobsOfText(source, '.github/workflows/ci-macos.yml')
		.filter((job) => job.id === stage[role]);
	assert.equal(jobs.length, 1, 'Missing or duplicate Mac stage');
	return (
		'    steps:\n' +
		selected(jobs[0].body, role)
			.map((step) => step.body)
			.join('\n')
	);
}
module.exports = {
	APPLE_CONDITIONS,
	toleranceOf,
	E2E_CONDITION,
	GRAPH,
	admission,
	stage,
	metadata,
	condition,
	selected,
	body
};
