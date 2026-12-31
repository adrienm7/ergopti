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
const { readSpelled } = require('./lib/spelled-paths.cjs');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { API_PAGE_SIZE } = require('../ci/runner/github-api-page.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const {
	WORKFLOW,
	REQUIRED,
	FORGIVEN,
	refusals
} = require('../ci/release/remap-runtime-run-admission.cjs');

const read = (relative) => readSpelled(path.join(REPO_ROOT, relative));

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

// The refusals say what a maintainer must look at.
const reasons = refusals(
	{ path: 'a.yml', event: 'push', status: 'queued', head_sha: 'dev' },
	[...jobs({ [REQUIRED[0]]: 'failure' }), { name: 'Extra', conclusion: 'timed_out' }].filter(
		(job) => job.name !== REQUIRED[1]
	)
);
assert.deepEqual(reasons, [
	'it is a.yml, not the remap runtime build',
	'it was started by push; only a dispatch builds the artifact',
	'it is queued, not completed',
	'it names no commit',
	`« ${REQUIRED[0]} » ended failure, not success`,
	`0 job(s) are named « ${REQUIRED[1]} », not one`,
	'« Extra » ended timed_out'
]);
for (const conclusion of ['success', 'skipped'])
	assert.deepEqual(refusals(run, [...jobs(), { name: 'Extra', conclusion }]), []);

// The command the publication runs, against a planted GitHub.
const script = path.join(__dirname, '..', 'ci', 'release/remap-runtime-run-admission.cjs');
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'remap-'));
try {
	const calls = path.join(work, 'calls');
	const table = path.join(work, 'answers.json');
	const stub = path.join(work, 'stub.cjs');
	const answer = `{ readGitHubApi: (endpoint) => {
		const fs = require('node:fs');
		fs.appendFileSync(${JSON.stringify(calls)}, endpoint + '\\n');
		const found = JSON.parse(fs.readFileSync(${JSON.stringify(table)}, 'utf8'))[endpoint];
		if (!found) throw new Error('unplanted ' + endpoint);
		return found;
	} }`;
	fs.writeFileSync(
		stub,
		preloadPatch([[require.resolve('../ci/runner/github-api-read.cjs'), answer]])
	);
	const command = (answers, env) => {
		fs.writeFileSync(calls, '');
		fs.writeFileSync(table, JSON.stringify(answers));
		const clean = { ...process.env };
		delete clean.GITHUB_REPOSITORY;
		delete clean.RUN_ID;
		const done = spawnSync(process.execPath, ['--require', stub, script], {
			encoding: 'utf8',
			env: { ...clean, ...env }
		});
		return { ...done, calls: fs.readFileSync(calls, 'utf8').split('\n').filter(Boolean) };
	};
	const env = { GITHUB_REPOSITORY: 'planted-owner/planted.repo', RUN_ID: '123' };
	const route = 'repos/planted-owner/planted.repo/actions/runs/123';
	const page = (number) => `${route}/jobs?filter=latest&per_page=${API_PAGE_SIZE}&page=${number}`;
	// A full first page holds skipped work only, so the proof sits on the second.
	const answers = {
		[route]: run,
		[page(1)]: { jobs: Array(API_PAGE_SIZE).fill({ name: 'filler', conclusion: 'skipped' }) },
		[page(2)]: { jobs: jobs() }
	};
	const admitted = command(answers, env);
	assert.equal(admitted.status, 0, admitted.stderr);
	assert.equal(admitted.stdout, `${run.head_sha}\n`);
	assert.deepEqual(admitted.calls, [route, page(1), page(2)]);
	const refused = command(
		{ ...answers, [page(2)]: { jobs: jobs({ [REQUIRED[0]]: 'failure' }) } },
		env
	);
	assert.equal(refused.status, 1);
	assert.equal(refused.stdout, '', 'a refused run hands no commit to the publication');
	assert.equal(
		refused.stderr,
		`::error::Run 123 is refused: « ${REQUIRED[0]} » ended failure, not success.\n`
	);
	for (const wrong of [
		{},
		{ ...env, RUN_ID: '0' },
		{ ...env, RUN_ID: '12x' },
		{ ...env, RUN_ID: 'x12' },
		{ ...env, GITHUB_REPOSITORY: 'alone' },
		{ ...env, GITHUB_REPOSITORY: 'a/b/c' },
		{ ...env, GITHUB_REPOSITORY: 'a b/c' }
	]) {
		const invalid = command(answers, wrong);
		assert.equal(invalid.status, 1, JSON.stringify(wrong));
		// Each value is shown as it was received, an unset one as empty.
		const { RUN_ID: id = '', GITHUB_REPOSITORY: repository = '' } = wrong;
		assert.equal(
			invalid.stderr,
			`::error::RUN_ID '${id}' or GITHUB_REPOSITORY '${repository}' is not valid.\n`
		);
		assert.deepEqual(invalid.calls, []);
	}
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}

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
