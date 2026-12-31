// tools/test/test-publication-plan-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Publication Plan Refusal Tests
 * DESCRIPTION:
 * The persisted plan is what a release is published from. Each refusal is
 * proved with a plan that is wrong in one way only, so that no other check of
 * the plan can stand in for the one under test.
 *
 * ROOT CAUSE ENCODED:
 * Most plan checks could be deleted with every test green: the wrong plans
 * the tests built were each refused by several checks at once, or not built.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { create, receive, read, validate, main } = require('../ci/release/publication-plan.cjs');
const products = require('../lib/product/products.cjs');

const SCRIPT = path.join(__dirname, '..', 'ci', 'release/publication-plan.cjs');
const MAX_FIELD = 4096;
const MAX_PLAN_BYTES = 64 * 1024;

const scheduler = {
	GITHUB_REPOSITORY: 'owner/name',
	GITHUB_SHA: 'a'.repeat(40),
	GITHUB_RUN_ID: '42',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/dev',
	CI_OS_SELECTION: 'all'
};
const everything = {
	CI_PLAN_LINUX_BUNDLE: 'bundle-linux.tar.gz',
	CI_PLAN_CHANNEL: 'dev',
	CI_PLAN_COMMON_CHECKS: 'full',
	CI_PLAN_COMMON_SITE: 'true',
	...Object.fromEntries(
		['WINDOWS', 'MACOS', 'LINUX'].flatMap((system) => [
			['CI_PLAN_LANE_' + system, 'true'],
			['CI_PLAN_UNIT_ROWS_' + system, 'full'],
			['CI_PLAN_TAIL_' + system, 'true']
		])
	)
};
const released = (version, channel, prerelease) => ({
	CI_PLAN_RELEASE: 'true',
	CI_PLAN_VERSION: version,
	CI_PLAN_TAG: 'v' + version,
	CI_PLAN_TITLE: `${products.name('layout', 'display')} v${version}`,
	CI_PLAN_PRERELEASE: prerelease,
	CI_PLAN_CHANNEL: channel
});
// A dev push that publishes nothing may narrow; a release may not.
const narrowed = create({ ...scheduler, ...everything, CI_PLAN_RELEASE: 'false' });
const devRelease = create({
	...scheduler,
	...everything,
	...released('1.2.3-dev.4', 'dev', 'true')
});
const mainRelease = create({
	...scheduler,
	...everything,
	...released('1.2.3', 'main', 'false'),
	GITHUB_REF: 'refs/heads/main'
});

/** A copy of a valid record with some plan and context fields replaced. */
function changed(record, plan, context = {}) {
	const copy = structuredClone(record);
	Object.assign(copy.plan, plan);
	Object.assign(copy.context, context);
	return copy;
}

function refuses(label, record, reason = { name: 'AssertionError' }) {
	assert.throws(() => validate(record), reason, label);
}

function shapes() {
	for (const record of [narrowed, devRelease, mainRelease]) assert.equal(validate(record), record);
	refuses('no record', null);
	refuses('a list carrying the record keys', Object.assign([], narrowed));
	for (const key of ['context', 'plan']) {
		refuses('a list as ' + key, { ...narrowed, [key]: Object.assign([], narrowed[key]) });
		refuses('a foreign key in ' + key, {
			...narrowed,
			[key]: { ...narrowed[key], foreign: 'x' }
		});
	}
	refuses('another schema', { ...narrowed, schema_version: 2 });
}

function identity() {
	const bad = (label, context, reason) =>
		refuses(label, changed(narrowed, {}, context), reason || { name: 'AssertionError' });
	bad('a repository without owner', { repository: 'name' });
	bad('a short source', { source_sha: 'abc' });
	bad('run zero', { run_id: '0' });
	bad('attempt zero', { producer_attempt: '0' });
	bad('an unknown event', { event: 'schedule' });
	bad('a ref outside refs/', { ref: 'heads/dev' });
	for (const [label, selection] of [
		['a number', 7],
		['two lines', 'all\nlinux'],
		['too long', 'x'.repeat(MAX_FIELD + 1)]
	])
		bad('a selection that is ' + label, { selection }, /Invalid publication context: selection/);
	validate(changed(narrowed, {}, { selection: 'x'.repeat(MAX_FIELD) }));
	const unset = { ...scheduler, ...everything, CI_PLAN_RELEASE: 'false' };
	delete unset.CI_OS_SELECTION;
	assert.equal(create(unset).context.selection, 'all');
}

function fields() {
	const bad = (label, record, plan, reason) =>
		refuses(label, changed(record, plan), reason || { name: 'AssertionError' });
	for (const [label, value] of [
		['a number', 7],
		['two lines', 'a\nb'],
		['too long', 'x'.repeat(MAX_FIELD + 1)]
	])
		bad(label, narrowed, { carried_reds: value }, /Invalid publication field: carried_reds/);
	validate(changed(narrowed, { carried_reds: 'x'.repeat(MAX_FIELD) }));
	bad('an undecided release', narrowed, { release: 'maybe' });
	bad('an odd profile name', narrowed, { native_qualification_profile: 'a b' });
	bad('an undecided tail', narrowed, { tail_windows: 'maybe' }, /later stages decision/);
	bad('a release without a tail', devRelease, { tail_linux: 'false' }, /later stages out/);
	bad(
		'a left out lane with its tail',
		narrowed,
		{ lane_macos: 'false', tail_macos: 'true' },
		/later stages out/
	);
	bad('unknown Common checks', narrowed, { common_checks: 'some' }, /Invalid Common checks/);
	const scoped = 'scoped:' + 'b'.repeat(64);
	validate(changed(narrowed, { common_checks: scoped }));
	bad('a release with scoped checks', devRelease, { common_checks: scoped }, /scopes the Common/);
	bad('a release carrying reds', devRelease, { carried_reds: 'one' }, /carries older reds/);
	bad('an undecided site chain', narrowed, { common_site: 'maybe' }, /site chain decision/);
	bad('a reused run beside a built site', narrowed, { site_source_run: '41' }, /reuses a site/);
	bad(
		'a reused source beside a built site',
		narrowed,
		{ site_source_sha: 'b'.repeat(40) },
		/reuses a site/
	);
}

function releases() {
	const bad = (label, record, plan, context) => refuses(label, changed(record, plan, context));
	bad('a release from a pull request', devRelease, {}, { event: 'pull_request' });
	bad('a release from a feature branch', mainRelease, {}, { ref: 'refs/heads/feature' });
	bad('a tag of another version', mainRelease, {
		tag: 'v1.2.4',
		title: `${products.name('layout', 'display')} v1.2.4`
	});
	bad('a foreign title', mainRelease, { title: 'v1.2.3' });
	bad('a channel the tag does not belong to', devRelease, { channel: 'main' });
	bad(
		'a dev version on the stable branch',
		devRelease,
		{ prerelease: 'false' },
		{
			ref: 'refs/heads/main'
		}
	);
	bad('a stable version on dev', mainRelease, { prerelease: 'true' }, { ref: 'refs/heads/dev' });
	bad('a stable release marked prerelease', mainRelease, { prerelease: 'true' });
	bad('a dev release marked stable', devRelease, { prerelease: 'false' });
	for (const key of ['version', 'tag', 'title', 'prerelease'])
		bad('no release with a ' + key, narrowed, { [key]: 'x' });
	bad('no release on the stable channel', narrowed, { channel: 'main' });
}

const lanes = (result) =>
	Object.fromEntries(['core', 'windows', 'macos', 'linux', 'complete'].map((k) => [k, { result }]));
const failedCore = { ...lanes('success'), core: { result: 'failure' } };

function received() {
	assert.throws(() => receive(narrowed, scheduler, failedCore), {
		message: /^A publication lane did not succeed: core\n/
	});
	assert.throws(() => receive(changed(narrowed, { carried_reds: 'one' }), scheduler, failedCore), {
		message: /^A publication lane did not succeed: core \(older reds run again: one\)\n/
	});
	// A manual run is judged by its own five-job verdict.
	const dispatch = { ...scheduler, GITHUB_EVENT_NAME: 'workflow_dispatch' };
	const manual = create({ ...dispatch, ...everything, CI_PLAN_RELEASE: 'false' });
	receive(manual, dispatch, lanes('success'));
	assert.throws(() => receive(manual, dispatch, failedCore), /Manual CI|core/);
}

/** The manual run of a branch that keeps to its changes: Linux alone, by its Unit rows. */
function branchRuns() {
	const branch = {
		...scheduler,
		GITHUB_EVENT_NAME: 'workflow_dispatch',
		GITHUB_REF: 'refs/heads/work',
		CI_SCOPE: 'changed'
	};
	const linuxAlone = {
		...everything,
		CI_PLAN_RELEASE: 'false',
		CI_PLAN_LANE_WINDOWS: 'false',
		CI_PLAN_TAIL_WINDOWS: 'false',
		CI_PLAN_LANE_MACOS: 'false',
		CI_PLAN_TAIL_MACOS: 'false',
		CI_PLAN_TAIL_LINUX: 'false',
		CI_PLAN_UNIT_ROWS_LINUX: 'scoped:core',
		CI_PLAN_COMMON_SITE: 'false'
	};
	const record = create({ ...branch, ...linuxAlone });
	const ended = (more = {}) => ({
		...lanes('skipped'),
		core: { result: 'success' },
		linux: { result: 'success' },
		...more
	});
	receive(record, branch, ended());
	// What the plan ran must be green, and what it left out must not have run.
	for (const [job, result] of [
		['linux', 'failure'],
		['linux', 'skipped'],
		['core', 'failure'],
		['windows', 'success'],
		['complete', 'success']
	])
		assert.throws(() => receive(record, branch, ended({ [job]: { result } })), Error, job);
	// The run that ends is the run that was planned.
	assert.throws(
		() => receive(record, { ...branch, CI_SCOPE: 'complete' }, ended()),
		/Publication identity differs: scope/
	);
	// A system nobody chose stays out; one that was chosen may only be left out by its changes.
	const chosen = { ...branch, CI_OS_SELECTION: 'windows' };
	assert.throws(() => create({ ...chosen, ...linuxAlone }), { name: 'AssertionError' });
	// The same plan is refused wherever it could pass for the proof of a release.
	for (const more of [
		{ CI_SCOPE: 'complete' },
		{ GITHUB_REF: 'refs/heads/dev' },
		{ GITHUB_REF: 'refs/heads/main' },
		{ GITHUB_EVENT_NAME: 'push' },
		{ CI_PLAN_RELEASE: 'true' }
	])
		assert.throws(
			() => create({ ...branch, ...linuxAlone, ...more }),
			{ name: 'AssertionError' },
			JSON.stringify(more)
		);
	assert.throws(() => create({ ...branch, ...linuxAlone, CI_SCOPE: 'some' }), /Invalid manual CI/);
}

/** Variables whose plan image is exactly `bytes` bytes, mostly of bytes JSON escapes. */
function environmentOfSize(bytes) {
	const escaped = (length) => '\x01'.repeat(length);
	const env = {
		...scheduler,
		...everything,
		CI_PLAN_RELEASE: 'false',
		CI_PLAN_CARRIED_REDS: escaped(MAX_FIELD),
		CI_OS_SELECTION: escaped(MAX_FIELD),
		GITHUB_EVENT_NAME: 'pull_request',
		GITHUB_REF: 'refs/'
	};
	const missing = bytes - Buffer.byteLength(JSON.stringify(create(env)) + '\n');
	// An escaped byte takes six, a plain one takes one.
	env.GITHUB_REF += escaped(Math.floor(missing / 6)) + 'p'.repeat(missing % 6);
	return env;
}

function sizeLimit(folder) {
	const largest = path.join(folder, 'largest');
	main(['create', largest], environmentOfSize(MAX_PLAN_BYTES));
	assert.equal(fs.statSync(largest).size, MAX_PLAN_BYTES);
	assert.equal(read(largest).plan.release, 'false');
	assert.throws(
		() => main(['create', path.join(folder, 'larger')], environmentOfSize(MAX_PLAN_BYTES + 1)),
		/Publication plan size is invalid/
	);
}

function files() {
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'plan-'));
	try {
		assert.throws(() => read(folder), /Publication plan/);
		for (const argv of [[], ['create'], ['delete', 'x'], ['receive', 'x', 'y']])
			assert.throws(() => main(argv, {}), /Publication plan mode\/path required/);
		sizeLimit(folder);
		receiving(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

function receiving(folder) {
	const printed = [];
	const log = console.log;
	console.log = (line) => printed.push(line);
	const output = path.join(folder, 'output');
	const run = (name, record, env) => {
		const file = path.join(folder, name);
		fs.writeFileSync(file, JSON.stringify(record) + '\n');
		main(['receive', file], {
			...scheduler,
			CI_JOB_RESULTS: JSON.stringify({ ...lanes('success'), complete: { result: 'skipped' } }),
			GITHUB_OUTPUT: output,
			...env
		});
	};
	try {
		assert.throws(
			() => run('no-port', narrowed, { GITHUB_OUTPUT: '' }),
			/Publication output port is missing/
		);
		run('plain', narrowed);
		assert.deepEqual(printed, []);
		run('reds', changed(narrowed, { carried_reds: 'one, two' }));
		assert.deepEqual(printed, ['::notice::Older reds this run proved green: one, two.']);
		assert.match(fs.readFileSync(output, 'utf8'), /^carried_reds=one, two$/m);
	} finally {
		console.log = log;
	}
	const refused = spawnSync(process.execPath, [SCRIPT, 'delete', 'x'], { encoding: 'utf8' });
	assert.equal(refused.status, 1);
	assert.match(refused.stderr, /^Publication plan mode\/path required\./);
}

shapes();
identity();
fields();
releases();
received();
branchRuns();
files();
console.log('Publication plan refusals: passed.');
