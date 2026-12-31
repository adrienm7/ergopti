// tools/test/test-publication-plan.cjs

/** Exercises retained publication authority without native jobs or publication. */
'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const laneNeeds = require('./lib/ci-lane-needs.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const { create, receive, read, main, FIELDS } = require('../ci/release/publication-plan.cjs');
const { PACKAGE_NEEDS, RELEASE_NEEDS } = require('./lib/ci-release-jobs.cjs');

const env = {
	GITHUB_REPOSITORY: 'adrienm7/ergopti',
	GITHUB_SHA: 'a'.repeat(40),
	GITHUB_RUN_ID: '12345',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/dev',
	CI_OS_SELECTION: 'all',
	CI_PLAN_RELEASE: 'true',
	CI_PLAN_VERSION: '0.0.0-dev.200',
	CI_PLAN_TAG: 'v0.0.0-dev.200',
	CI_PLAN_TITLE: 'Ergopti v0.0.0-dev.200',
	CI_PLAN_PRERELEASE: 'true',
	CI_PLAN_CHANNEL: 'dev',
	CI_PLAN_LINUX_BUNDLE: 'ErgoptiPlus-linux.tar.gz',
	CI_PLAN_NATIVE_QUALIFICATION_PROFILE: '',
	CI_PLAN_LANE_WINDOWS: 'true',
	CI_PLAN_LANE_MACOS: 'true',
	CI_PLAN_LANE_LINUX: 'true',
	CI_PLAN_UNIT_ROWS_WINDOWS: 'full',
	CI_PLAN_UNIT_ROWS_MACOS: 'full',
	CI_PLAN_UNIT_ROWS_LINUX: 'full',
	CI_PLAN_TAIL_WINDOWS: 'true',
	CI_PLAN_TAIL_MACOS: 'true',
	CI_PLAN_TAIL_LINUX: 'true',
	CI_PLAN_COMMON_CHECKS: 'full',
	CI_PLAN_CARRIED_REDS: '',
	CI_PLAN_COMMON_SITE: 'true',
	CI_PLAN_SITE_SOURCE_RUN: '',
	CI_PLAN_SITE_SOURCE_SHA: ''
};
const jobs = Object.fromEntries(
	['core', 'windows', 'macos', 'linux', 'complete'].map((key) => [key, { result: 'success' }])
);
let checks = 0;
function refuses(fn) {
	assert.throws(fn);
	checks++;
}
const record = create(env);
assert.deepEqual(receive(record, env, jobs), record.plan);
assert.deepEqual(receive(record, { ...env, GITHUB_RUN_ATTEMPT: '2' }, jobs), record.plan);
checks += 2;
for (const key of [
	'GITHUB_REPOSITORY',
	'GITHUB_SHA',
	'GITHUB_RUN_ID',
	'GITHUB_REF',
	'GITHUB_EVENT_NAME'
])
	refuses(() =>
		receive(record, { ...env, [key]: key === 'GITHUB_SHA' ? 'b'.repeat(40) : 'foreign' }, jobs)
	);
refuses(() => receive(record, { ...env, GITHUB_RUN_ATTEMPT: '0' }, jobs));
const future = structuredClone(record);
future.context.producer_attempt = '3';
refuses(() => receive(future, { ...env, GITHUB_RUN_ATTEMPT: '2' }, jobs));
for (const job of Object.keys(jobs))
	for (const status of ['failure', 'cancelled', 'skipped', '']) {
		const changed = structuredClone(jobs);
		changed[job].result = status;
		refuses(() => receive(record, env, changed));
	}
for (const job of Object.keys(jobs)) {
	const changed = structuredClone(jobs);
	delete changed[job];
	refuses(() => receive(record, env, changed));
}
refuses(() => receive(record, env, { ...jobs, validate: { result: 'success' } }));
// A Mac GitHub did not have may colour the macOS lane alone, whose verdicts decide.
const coloured = (lane, verdict) =>
	receive(record, env, { ...jobs, [lane]: { result: 'cancelled', outputs: { verdict } } });
assert.deepEqual(coloured('macos', 'success'), record.plan);
refuses(() => coloured('macos', 'unproven'));
refuses(() => coloured('windows', 'success'));
for (const field of FIELDS) {
	const changed = structuredClone(record);
	delete changed.plan[field];
	refuses(() => receive(changed, env, jobs));
}
for (const bad of [
	{ ...env, CI_PLAN_LANE_WINDOWS: 'false' },
	{
		...env,
		CI_PLAN_TAG: 'v1.2.3',
		CI_PLAN_VERSION: '1.2.3',
		CI_PLAN_TITLE: 'Ergopti v1.2.3',
		CI_PLAN_CHANNEL: 'main'
	},
	{ ...env, GITHUB_REF: 'refs/heads/main', CI_PLAN_PRERELEASE: 'false' },
	{ ...env, CI_PLAN_RELEASE: 'false' },
	{ ...env, CI_PLAN_TITLE: 'bad\nrelease=true' },
	{ ...env, CI_PLAN_LINUX_BUNDLE: '../outside.tar.gz' }
])
	refuses(() => create(bad));
refuses(() => create({ ...env, GITHUB_REF: 'refs/heads/' + 'x'.repeat(4097) }));
const stable = {
	...env,
	GITHUB_REF: 'refs/heads/main',
	CI_PLAN_VERSION: '1.0.2',
	CI_PLAN_TAG: 'v1.0.2',
	CI_PLAN_TITLE: 'Ergopti v1.0.2',
	CI_PLAN_CHANNEL: 'main',
	CI_PLAN_PRERELEASE: 'false'
};
assert.equal(receive(create(stable), stable, jobs).tag, 'v1.0.2');
checks++;
const manual = {
	...env,
	GITHUB_EVENT_NAME: 'workflow_dispatch',
	CI_OS_SELECTION: 'linux',
	CI_PLAN_RELEASE: 'false',
	CI_PLAN_VERSION: '',
	CI_PLAN_TAG: '',
	CI_PLAN_TITLE: '',
	CI_PLAN_PRERELEASE: '',
	CI_PLAN_LANE_WINDOWS: 'false',
	CI_PLAN_LANE_MACOS: 'false',
	CI_PLAN_TAIL_WINDOWS: 'false',
	CI_PLAN_TAIL_MACOS: 'false'
};
const skipped = { result: 'skipped' };
const subset = { ...jobs, windows: skipped, macos: skipped, complete: skipped };
assert.equal(receive(create(manual), manual, subset).release, 'false');
checks++;
refuses(() => receive(create(manual), manual, jobs));
// The complete checks run on a manual run of every system, and on no part of one.
refuses(() => receive(create(manual), manual, { ...subset, complete: { result: 'success' } }));
const whole = { ...manual, CI_OS_SELECTION: 'all' };
for (const os of ['WINDOWS', 'MACOS'])
	Object.assign(whole, { [`CI_PLAN_LANE_${os}`]: 'true', [`CI_PLAN_TAIL_${os}`]: 'true' });
assert.equal(receive(create(whole), whole, jobs).release, 'false');
refuses(() => receive(create(whole), whole, { ...jobs, complete: { result: 'skipped' } }));
// A dev push that publishes nothing may leave any native lane out
// (change-impact.cjs); it must then be skipped, never run.
const docsOnly = {
	...env,
	CI_PLAN_RELEASE: 'false',
	CI_PLAN_VERSION: '',
	CI_PLAN_TAG: '',
	CI_PLAN_TITLE: '',
	CI_PLAN_PRERELEASE: '',
	CI_PLAN_LANE_WINDOWS: 'false',
	CI_PLAN_LANE_MACOS: 'false',
	CI_PLAN_LANE_LINUX: 'false',
	CI_PLAN_TAIL_WINDOWS: 'false',
	CI_PLAN_TAIL_MACOS: 'false',
	CI_PLAN_TAIL_LINUX: 'false'
};
const coreOnly = {
	core: { result: 'success' },
	...Object.fromEntries(
		['windows', 'macos', 'linux', 'complete'].map((key) => [key, { result: 'skipped' }])
	)
};
assert.equal(receive(create(docsOnly), docsOnly, coreOnly).release, 'false');
checks++;
refuses(() => receive(create(docsOnly), docsOnly, jobs));
refuses(() => receive(create(docsOnly), docsOnly, { ...coreOnly, core: { result: 'failure' } }));
refuses(() =>
	receive(create(docsOnly), docsOnly, { ...coreOnly, complete: { result: 'success' } })
);
// Never on a publishing run, on main, or for a part of the native lanes.
refuses(() =>
	create({
		...env,
		CI_PLAN_LANE_WINDOWS: 'false',
		CI_PLAN_LANE_MACOS: 'false',
		CI_PLAN_LANE_LINUX: 'false'
	})
);
refuses(() => create({ ...docsOnly, GITHUB_REF: 'refs/heads/main' }));
refuses(() => create({ ...docsOnly, GITHUB_EVENT_NAME: 'workflow_dispatch' }));
// A pull request narrows like a dev push.
{
	const pull = { ...docsOnly, GITHUB_EVENT_NAME: 'pull_request', GITHUB_REF: 'refs/pull/7/merge' };
	assert.equal(receive(create(pull), pull, coreOnly).release, 'false');
	checks++;
}
// One affected lane runs and must succeed; the lanes left out must be skipped.
{
	const linuxOnly = { ...docsOnly, CI_PLAN_LANE_LINUX: 'true' };
	const results = { ...coreOnly, linux: { result: 'success' } };
	assert.equal(receive(create(linuxOnly), linuxOnly, results).release, 'false');
	checks++;
	refuses(() => receive(create(linuxOnly), linuxOnly, coreOnly));
	refuses(() =>
		receive(create(linuxOnly), linuxOnly, { ...results, windows: { result: 'success' } })
	);
	refuses(() =>
		receive(create(linuxOnly), linuxOnly, { ...results, linux: { result: 'failure' } })
	);
}
// A narrowed dev push may scope a running lane's Unit rows and skip Common's
// site chain, naming the green run whose tested site the deployment reuses.
{
	const scoped = {
		...docsOnly,
		CI_PLAN_LANE_WINDOWS: 'true',
		CI_PLAN_UNIT_ROWS_WINDOWS: 'scoped:hotstrings-shortcuts',
		CI_PLAN_UNIT_ROWS_LINUX: 'scoped:',
		CI_PLAN_COMMON_SITE: 'false',
		CI_PLAN_SITE_SOURCE_RUN: '777',
		CI_PLAN_SITE_SOURCE_SHA: 'b'.repeat(40)
	};
	scoped.CI_PLAN_LANE_LINUX = 'true';
	const results = { ...coreOnly, windows: { result: 'success' }, linux: { result: 'success' } };
	assert.equal(receive(create(scoped), scoped, results).common_site, 'false');
	checks++;
	// The scope names known rows of a lane that runs.
	refuses(() => create({ ...scoped, CI_PLAN_UNIT_ROWS_WINDOWS: 'scoped:unknown-row' }));
	refuses(() => create({ ...scoped, CI_PLAN_UNIT_ROWS_WINDOWS: 'scoped:meta,meta' }));
	refuses(() => create({ ...scoped, CI_PLAN_UNIT_ROWS_MACOS: 'scoped:meta' }));
	refuses(() => create({ ...scoped, CI_PLAN_UNIT_ROWS_WINDOWS: 'some' }));
	// A skipped site chain on a push names the reused run and source.
	refuses(() => create({ ...scoped, CI_PLAN_SITE_SOURCE_RUN: '' }));
	refuses(() => create({ ...scoped, CI_PLAN_SITE_SOURCE_SHA: 'HEAD' }));
	refuses(() => create({ ...scoped, CI_PLAN_COMMON_SITE: 'true' }));
	refuses(() => create({ ...scoped, CI_PLAN_COMMON_SITE: 'maybe' }));
	// A pull request skips it without a run to reuse; it never deploys.
	const pull = {
		...scoped,
		GITHUB_EVENT_NAME: 'pull_request',
		GITHUB_REF: 'refs/pull/7/merge',
		CI_PLAN_SITE_SOURCE_RUN: '',
		CI_PLAN_SITE_SOURCE_SHA: ''
	};
	assert.equal(receive(create(pull), pull, results).common_site, 'false');
	checks++;
	// Never on a publishing run, on main or on a manual run.
	for (const unscoped of [
		{
			...env,
			CI_PLAN_COMMON_SITE: 'false',
			CI_PLAN_SITE_SOURCE_RUN: '7',
			CI_PLAN_SITE_SOURCE_SHA: 'b'.repeat(40)
		},
		{ ...env, CI_PLAN_UNIT_ROWS_WINDOWS: 'scoped:meta' },
		{ ...scoped, GITHUB_REF: 'refs/heads/main' },
		{ ...manual, CI_PLAN_UNIT_ROWS_LINUX: 'scoped:meta' },
		{ ...manual, CI_PLAN_COMMON_SITE: 'false' }
	])
		refuses(() => create(unscoped));
}
const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-publication-plan-'));
try {
	const file = path.join(directory, 'plan.json'),
		output = path.join(directory, 'output');
	main(['create', file], env);
	assert.deepEqual(read(file), record);
	checks++;
	refuses(() => main(['create', file], env));
	const image = fs.readFileSync(file, 'utf8');
	for (const malformed of [
		image.trimEnd(),
		image.replace('"release":"true"', '"release":"false","release":"true"'),
		image.replace('"release"', '"relea\\u0073e"'),
		'\uFEFF' + image,
		image.replace(/\n$/, '\r\n')
	]) {
		fs.writeFileSync(file, malformed);
		refuses(() => read(file));
	}
	fs.writeFileSync(file, Buffer.alloc(65537, 32));
	refuses(() => read(file));
	refuses(() => read(directory));
	refuses(() => read(path.join(directory, 'missing')));
	fs.writeFileSync(file, image);
	const cli = path.resolve(__dirname, '../ci/release/publication-plan.cjs');
	const result = spawnSync(process.execPath, [cli, 'receive', file], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		env: {
			...process.env,
			...env,
			GITHUB_RUN_ATTEMPT: '2',
			GITHUB_OUTPUT: output,
			CI_JOB_RESULTS: JSON.stringify(jobs)
		}
	});
	assert.equal(result.error, undefined);
	assert.equal(result.signal, null);
	assert.equal(result.status, 0);
	assert.equal(result.stderr, '');
	assert.equal(
		fs.readFileSync(output, 'utf8'),
		FIELDS.map((key) => `${key}=${record.plan[key]}\n`).join('')
	);
	checks++;
	fs.unlinkSync(file);
	const absent = spawnSync(process.execPath, [cli, 'receive', file], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		env: { ...process.env, ...env, GITHUB_OUTPUT: output, CI_JOB_RESULTS: JSON.stringify(jobs) }
	});
	assert.equal(absent.status, 1);
	assert.equal(absent.signal, null);
	checks++;
} finally {
	fs.rmSync(directory, { recursive: true, force: true });
}

/**
 * Requires the actual scheduler and artifact channels before trusting a plan:
 * ci.yml validates and calls Release once every lane finished; ci-release.yml
 * receives the lane results and the selection from that caller alone.
 */
function validateWorkflow(workflow) {
	const jobs = workflow.root.jobs;
	const releaseJobs = workflow.release.jobs;
	const producer = jobs.validate.steps;
	const createStep = producer.at(-2);
	const upload = producer.at(-1);
	assert.equal(
		createStep.run,
		'node tools/ci/release/publication-plan.cjs create ci-publication-plan.json'
	);
	const sources = {
		release: 'meta',
		version: 'meta',
		tag: 'meta',
		title: 'meta',
		prerelease: 'meta',
		channel: 'meta',
		linux_bundle: 'contract',
		lane_windows: 'scope',
		lane_macos: 'scope',
		lane_linux: 'scope',
		unit_rows_windows: 'scope',
		unit_rows_macos: 'scope',
		unit_rows_linux: 'scope',
		tail_windows: 'scope',
		tail_macos: 'scope',
		tail_linux: 'scope',
		common_checks: 'scope',
		carried_reds: 'scope',
		common_site: 'scope',
		site_source_run: 'scope',
		site_source_sha: 'scope'
	};
	for (const key of FIELDS)
		assert.equal(
			createStep.env['CI_PLAN_' + key.toUpperCase()],
			'${{ steps.' + sources[key] + '.outputs.' + key + ' }}'
		);
	const selection = "${{ inputs.os_lanes || 'all' }}";
	assert.equal(createStep.env.CI_OS_SELECTION, selection);
	assert.equal(upload.uses, 'actions/upload-artifact@v4');
	assert.equal(upload.with.name, 'ci-publication-plan-${{ github.sha }}-${{ github.run_id }}');
	assert.equal(upload.with.path, 'ci-publication-plan.json');
	assert.equal(upload.with['if-no-files-found'], 'error');
	assert.equal(upload.with.overwrite, true);
	for (const lane of ['core', 'windows', 'macos', 'linux'])
		assert.deepEqual(jobs[lane].needs, laneNeeds(lane));
	const caller = jobs.publication;
	assert.equal(caller.uses, './.github/workflows/ci-release.yml');
	assert.deepEqual(caller.needs, ['macos', 'windows', 'linux', 'core', 'complete']);
	assert.equal(caller.if, 'always() && !cancelled()');
	assert.equal(caller.with.os_lanes, selection);
	assert.equal(caller.with.lane_results, '${{ toJSON(needs) }}');
	assert.deepEqual(Object.keys(releaseJobs), [...RELEASE_NEEDS, 'release']);
	const received = Object.keys(workflow.release.on.workflow_call.inputs);
	assert.deepEqual(received, ['os_lanes', 'scope', 'lane_results']);
	assert.deepEqual(Object.keys(caller.with), received);
	const preflight = releaseJobs['publication-plan'];
	assert.equal(preflight.needs, undefined);
	assert.equal(preflight.if, undefined);
	// Its one grant reads the run's own jobs for the timing summary; it holds no secret.
	assert.deepEqual(preflight.permissions, { contents: 'read', actions: 'read' });
	assert.ok(!JSON.stringify(preflight).includes('secrets.'));
	const download = preflight.steps.find((step) => step.uses === 'actions/download-artifact@v4');
	assert.equal(download.with.name, upload.with.name);
	assert.equal(download.with.path, 'publication-plan');
	const receiveStep = preflight.steps.at(-1);
	assert.equal(receiveStep.id, 'plan');
	assert.equal(receiveStep.env.CI_JOB_RESULTS, '${{ inputs.lane_results }}');
	assert.equal(receiveStep.env.CI_OS_SELECTION, '${{ inputs.os_lanes }}');
	assert.equal(receiveStep.env.CI_SCOPE, '${{ inputs.scope }}');
	assert.equal(
		receiveStep.run,
		'node tools/ci/release/publication-plan.cjs receive publication-plan/ci-publication-plan.json'
	);
	// The planner's decisions stay in the plan; Release forwards the release fields.
	for (const key of FIELDS.filter((key) => sources[key] !== 'scope'))
		assert.equal(preflight.outputs[key], '${{ steps.plan.outputs.' + key + ' }}');
	assert.deepEqual(releaseJobs.release.needs, RELEASE_NEEDS);
	for (const id of ['android-apk', 'ios-packages']) {
		assert.deepEqual(releaseJobs[id].needs, PACKAGE_NEEDS);
		assert.equal(releaseJobs[id].if, releaseJobs.release.if);
	}
	// The film renders only for a release; a failed render leaves Publish unrun.
	assert.deepEqual(releaseJobs['promo-film'].needs, ['publication-plan']);
	assert.deepEqual(releaseJobs['macos-update'].needs, ['publication-plan']);
	assert.deepEqual(releaseJobs['computer-words'].needs, ['publication-plan']);
	assert.deepEqual(releaseJobs['phone-files'].needs, ['publication-plan']);
	for (const id of ['computer-words', 'phone-files', 'phone-files-read'])
		assert.equal(releaseJobs[id].if, releaseJobs.release.if);
	assert.equal(releaseJobs['macos-update'].if, releaseJobs.release.if);
	assert.equal(releaseJobs['macos-update'].secrets, undefined);
	assert.equal(releaseJobs['promo-film'].if, releaseJobs.release.if);
	assert.ok(!JSON.stringify(releaseJobs['promo-film']).includes('secrets.'));
	assert.equal(
		releaseJobs.release.if,
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	);
	assert.ok(!JSON.stringify(releaseJobs.release).includes('needs.validate.outputs.'));
	for (const field of ['tag', 'version', 'title', 'prerelease', 'channel', 'linux_bundle'])
		assert.ok(
			JSON.stringify(releaseJobs.release).includes('needs.publication-plan.outputs.' + field)
		);
}
const readWorkflow = (file) =>
	YAML.parse(fs.readFileSync(path.resolve(__dirname, '../../.github/workflows', file), 'utf8'));
const workflow = { root: readWorkflow('ci.yml'), release: readWorkflow('ci-release.yml') };
validateWorkflow(workflow);
checks++;
for (const mutate of [
	(w) => {
		w.root.jobs.validate.steps.pop();
	},
	(w) => {
		w.root.jobs.validate.steps.at(-2).env.CI_PLAN_RELEASE = 'true';
	},
	(w) => {
		w.root.jobs.validate.steps.at(-1).with.name = 'unbound';
	},
	(w) => {
		w.root.jobs.core.needs = [];
	},
	(w) => {
		w.release.jobs['publication-plan'].steps.at(-1).env.CI_JOB_RESULTS = '{}';
	},
	(w) => {
		w.root.jobs.publication.with.lane_results = '{}';
	},
	(w) => {
		w.root.jobs.publication.needs = ['macos', 'windows', 'linux', 'core'];
	},
	(w) => {
		w.root.jobs.publication.if = 'success()';
	},
	(w) => {
		w.release.jobs['publication-plan'].needs = ['release'];
	},
	(w) => {
		w.release.jobs['publication-plan'].steps.at(-1).run = 'echo release=true >> "$GITHUB_OUTPUT"';
	},
	(w) => {
		w.release.jobs['publication-plan'].outputs.tag = '${{ inputs.tag }}';
	},
	(w) => {
		w.release.jobs.release.needs = ['validate'];
	},
	(w) => {
		w.release.jobs.release.if = 'always()';
	},
	(w) => {
		w.release.jobs.release.env.ERGOPTI_DEV_RELEASE_TAG = '${{ needs.validate.outputs.tag }}';
	}
]) {
	const changed = structuredClone(workflow);
	mutate(changed);
	refuses(() => validateWorkflow(changed));
}
for (const lane of ['core', 'windows', 'macos', 'linux'])
	for (const needs of [
		['validate'],
		['prepare-common'],
		['validate', 'prepare-common', 'foreign'],
		['validate', 'prepare-common', 'prepare-common'],
		['validate', 'prepare-common', 'core'],
		// Windows alone waits for its load check, and never skips it.
		lane === 'windows' ? ['validate', 'prepare-common'] : laneNeeds('windows')
	]) {
		const changed = structuredClone(workflow);
		changed.root.jobs[lane].needs = needs;
		refuses(() => validateWorkflow(changed));
	}

console.log(`Publication plan controls: ${checks} passed; no publication or native qualification.`);
