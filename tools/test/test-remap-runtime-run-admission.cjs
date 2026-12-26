// tools/test/test-remap-runtime-run-admission.cjs

/**
 * ==============================================================================
 * MODULE: Remap Runtime Build Admission Tests
 * DESCRIPTION:
 * Proves that publish-remap-runtime.yml publishes only an artifact whose build
 * run proved it: each required job, found by the name the build workflow gives
 * it, must have succeeded, whatever GitHub makes the conclusion of a run whose
 * optional Apple silicon install never got a machine.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const {
	WORKFLOW,
	REQUIRED,
	FORGIVEN,
	refusals
} = require('../ci/release/remap-runtime-run-admission.cjs');

const read = (relative) => fs.readFileSync(path.join(REPO_ROOT, relative), 'utf8');

// 1. The names are the build workflow's own, its matrix expanded: a renamed job cannot be missed.
const names = [];
for (const block of read(WORKFLOW).split(/^(?= {2}[a-z][a-z-]*:\n)/m)) {
	const name = /^ {4}name: '?([^'\n]+)'?$/m.exec(block)?.[1];
	if (!name) continue;
	const legs = /^ {8}os: \[([^\]]+)\]$/m.exec(block)?.[1].split(', ') ?? [''];
	for (const leg of legs) names.push(name.replace('${{ matrix.os }}', leg));
}
assert.deepEqual([...names].sort(), [...REQUIRED, ...FORGIVEN].sort());

// 2. A run is judged by those jobs, never by its own conclusion.
const run = {
	path: WORKFLOW,
	event: 'workflow_dispatch',
	status: 'completed',
	conclusion: 'success',
	head_sha: 'a'.repeat(40)
};
const jobs = (changed = {}) =>
	[...REQUIRED, ...FORGIVEN].map((name) => ({
		name,
		conclusion: name in changed ? changed[name] : name === FORGIVEN[1] ? 'skipped' : 'success'
	}));
assert.deepEqual(refusals(run, jobs()), []);
for (const conclusion of ['failure', 'cancelled'])
	assert.deepEqual(
		refusals(
			{ ...run, conclusion },
			jobs({ [FORGIVEN[0]]: 'cancelled', [FORGIVEN[1]]: 'failure' })
		),
		[],
		`an install no machine took is not refused when the run ends ${conclusion}`
	);
for (const name of REQUIRED) {
	for (const conclusion of ['failure', 'cancelled', 'skipped', null])
		assert.equal(refusals(run, jobs({ [name]: conclusion })).length, 1, `${name}: ${conclusion}`);
	assert.equal(
		refusals(
			run,
			jobs().filter((job) => job.name !== name)
		).length,
		1,
		`${name} missing`
	);
	assert.equal(
		refusals(run, [...jobs(), { name, conclusion: 'success' }]).length,
		1,
		`${name} twice`
	);
}
assert.equal(refusals(run, [...jobs(), { name: 'Another job', conclusion: 'failure' }]).length, 1);
for (const wrong of [
	{ path: rel('github.workflows', 'ci.yml') },
	{ event: 'push' },
	{ status: 'in_progress' },
	{ head_sha: 'dev' }
])
	assert.equal(refusals({ ...run, ...wrong }, jobs()).length, 1, JSON.stringify(wrong));

// 3. The build forgives the optional install alone, and its verdict stays red for one that ran and failed.
const build = read(WORKFLOW);
/** Whether only the optional install may fail without failing the run. */
function forgivesOnlyTheOptionalInstall(text) {
	const blocks = text.split(/^(?= {2}[a-z][a-z-]*:\n)/m);
	const job = (id) => blocks.find((block) => block.startsWith(`  ${id}:\n`)) || '';
	const forgiven = blocks
		.filter((block) => /continue-on-error|\|\| true/.test(block))
		.map((block) => /^ {2}([a-z-]+):/.exec(block)?.[1]);
	const verdict = job('install-verdict-apple');
	return (
		forgiven.join() === 'install-acceptance-apple,install-unproven-apple' &&
		/ {4}continue-on-error: true\n {4}runs-on: macos-26\n/.test(job('install-acceptance-apple')) &&
		verdict.includes('if [ "$INSTALLED" = true ]; then') &&
		/if \[ "\$STARTED" = true \]; then echo "::error::[^"]+"; exit 1; fi\n/.test(verdict) &&
		job('install-unproven-apple').includes("outputs.unproven == 'true'")
	);
}
assert.ok(forgivesOnlyTheOptionalInstall(build));
for (const [what, from, to] of [
	[
		'the vendor tests',
		'  vendor-header-tests:\n',
		'  vendor-header-tests:\n    continue-on-error: true\n'
	],
	[
		'the other installs',
		'  install-acceptance:\n',
		'  install-acceptance:\n    continue-on-error: true\n'
	],
	['a failed optional install', /exit 1; fi\n/, 'fi\n']
]) {
	const mutated = build.replace(from, to);
	assert.notEqual(mutated, build, what);
	assert.ok(!forgivesOnlyTheOptionalInstall(mutated), `${what} would be forgiven`);
}

// 4. The publication asks that judge, before it downloads or releases anything.
const publish = read(rel('github.workflows', 'publish-remap-runtime.yml'));
const admitted = publish.indexOf(
	`head_sha=$(node ${rel('tools', 'ci/release/remap-runtime-run-admission.cjs')})`
);
assert.ok(admitted > 0 && admitted < publish.indexOf('gh run download'));
assert.ok(admitted < publish.indexOf('gh release create'));

console.log(
	`[OK] remap runtime publication: ${REQUIRED.length} jobs prove a build, each by its name.`
);
