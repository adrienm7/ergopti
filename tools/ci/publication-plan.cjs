// tools/ci/publication-plan.cjs

/** Persists the validation plan across failed-job reruns without reusable outputs. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { selectLanes, verifyManualJobs } = require('./manual-ci-lanes.cjs');
const { loadChannels } = require('../build/release-channel.cjs');
const UnitScope = require('./unit-scope.cjs');

// A scalar plan carries no logs or assets; bound its complete retained image.
const MAX_PLAN_BYTES = 64 * 1024;

// The longest scalar a plan field may hold.
const MAX_FIELD = 4096;

const FIELDS = Object.freeze([
	'release',
	'version',
	'tag',
	'title',
	'prerelease',
	'channel',
	'linux_bundle',
	'native_qualification_profile',
	'lane_windows',
	'lane_macos',
	'lane_linux',
	'unit_rows_windows',
	'unit_rows_macos',
	'unit_rows_linux',
	'tail_windows',
	'tail_macos',
	'tail_linux',
	'common_checks',
	'carried_reds',
	'common_site',
	'site_source_run',
	'site_source_sha'
]);
const CONTEXT = Object.freeze([
	'repository',
	'source_sha',
	'run_id',
	'producer_attempt',
	'event',
	'ref',
	'selection'
]);

/**
 * Whether the plan left one native lane out because the changes do not affect
 * it (change-impact.cjs): only a dev push that publishes nothing or a pull
 * request may; every other plan selects its lanes from the event and the
 * manual choice alone.
 */
function laneLeftOut(c, p, os) {
	return narrows(c, p) && p['lane_' + os] === 'false';
}

/**
 * Whether the plan may narrow by the changed files (change-impact.cjs): only
 * a dev push that publishes nothing or a pull request. Leaving a lane out,
 * scoping a lane's Unit rows and skipping Common's site chain all need it.
 */
function narrows(c, p) {
	return (
		p.release === 'false' &&
		(c.event === 'pull_request' || (c.event === 'push' && c.ref === 'refs/heads/dev'))
	);
}

/**
 * Validates the Unit scopes, the later stages, Common's checks and the site
 * chain decision: everything runs unless the plan narrows, only a narrowed run
 * carries older reds, and a skipped site chain on a dev push names the green
 * run whose tested site the deployment reuses.
 */
function validateNarrowing(c, p) {
	for (const os of ['windows', 'macos', 'linux']) {
		const scope = UnitScope.parseSummary(p['unit_rows_' + os], UnitScope.everyRow(os));
		if (scope.mode !== UnitScope.FULL)
			assert.ok(
				narrows(c, p) && p['lane_' + os] === 'true',
				'Only a narrowed lane scopes its Unit rows.'
			);
		assert.ok(['true', 'false'].includes(p['tail_' + os]), 'Invalid later stages decision.');
		if (p['tail_' + os] !== p['lane_' + os])
			assert.ok(
				narrows(c, p) && p['lane_' + os] === 'true',
				'Only a narrowed lane leaves its later stages out.'
			);
	}
	assert.match(p.common_checks, /^(?:full|scoped:[a-f0-9]{64})$/, 'Invalid Common checks.');
	if (p.common_checks !== UnitScope.FULL)
		assert.ok(narrows(c, p), 'Only a narrowed run scopes the Common checks.');
	if (p.carried_reds !== '') assert.ok(narrows(c, p), 'Only a narrowed run carries older reds.');
	assert.ok(['true', 'false'].includes(p.common_site), 'Invalid site chain decision.');
	if (p.common_site === 'false' && c.event === 'push') {
		assert.ok(narrows(c, p), 'Only a narrowed run skips the site chain.');
		assert.match(p.site_source_run, /^[1-9][0-9]*$/, 'A skipped site chain names its reused run.');
		assert.match(
			p.site_source_sha,
			/^[a-f0-9]{40}$/,
			'A skipped site chain names its reused source.'
		);
	} else {
		if (p.common_site === 'false')
			assert.ok(narrows(c, p), 'Only a narrowed run skips the site chain.');
		assert.equal(p.site_source_run, '', 'Only a skipped site chain on a push reuses a site.');
		assert.equal(p.site_source_sha, '', 'Only a skipped site chain on a push reuses a site.');
	}
}

/** Requires a closed JSON object before trusting any of its fields. */
function exactKeys(value, keys) {
	assert.ok(value && typeof value === 'object' && !Array.isArray(value));
	assert.deepEqual(Object.keys(value).sort(), [...keys].sort(), 'Publication plan shape changed.');
}

/** Reads only non-secret scheduler identity and the original manual selection. */
function context(env) {
	const result = {
		repository: env.GITHUB_REPOSITORY,
		source_sha: env.GITHUB_SHA,
		run_id: env.GITHUB_RUN_ID,
		producer_attempt: env.GITHUB_RUN_ATTEMPT,
		event: env.GITHUB_EVENT_NAME,
		ref: env.GITHUB_REF,
		selection: env.CI_OS_SELECTION || 'all'
	};
	for (const key of CONTEXT)
		assert.ok(
			typeof result[key] === 'string' &&
				result[key].length <= MAX_FIELD &&
				!/[\r\n\0]/.test(result[key]),
			`Invalid publication context: ${key}`
		);
	assert.match(result.repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/);
	assert.match(result.source_sha, /^[a-f0-9]{40}$/);
	for (const key of ['run_id', 'producer_attempt']) assert.match(result[key], /^[1-9][0-9]*$/);
	assert.ok(['push', 'pull_request', 'workflow_dispatch'].includes(result.event));
	assert.ok(
		typeof result.ref === 'string' && result.ref.startsWith('refs/') && !/[\r\n\0]/.test(result.ref)
	);
	selectLanes(result.event, result.selection);
	return result;
}

/** Validates the original plan, retaining its approved qualification selection. */
function validate(record) {
	exactKeys(record, ['schema_version', 'context', 'plan']);
	assert.equal(record.schema_version, 1);
	exactKeys(record.context, CONTEXT);
	exactKeys(record.plan, FIELDS);
	const c = record.context;
	context({
		GITHUB_REPOSITORY: c.repository,
		GITHUB_SHA: c.source_sha,
		GITHUB_RUN_ID: c.run_id,
		GITHUB_RUN_ATTEMPT: c.producer_attempt,
		GITHUB_EVENT_NAME: c.event,
		GITHUB_REF: c.ref,
		CI_OS_SELECTION: c.selection
	});
	const p = record.plan;
	for (const key of FIELDS)
		assert.ok(
			typeof p[key] === 'string' && p[key].length <= MAX_FIELD && !/[\r\n\0]/.test(p[key]),
			`Invalid publication field: ${key}`
		);
	assert.ok(['true', 'false'].includes(p.release));
	assert.match(p.linux_bundle, /^[A-Za-z0-9._+-]+\.tar\.gz$/);
	assert.match(p.native_qualification_profile, /^[A-Za-z0-9_.-]*$/);
	const lanes = selectLanes(c.event, c.selection);
	for (const [os, enabled] of Object.entries(lanes))
		if (!laneLeftOut(c, p, os)) assert.equal(p[`lane_${os}`], String(enabled));
	validateNarrowing(c, p);
	if (p.release === 'true') {
		assert.equal(c.event, 'push');
		assert.ok(['refs/heads/main', 'refs/heads/dev'].includes(c.ref));
		assert.equal(p.tag, 'v' + p.version);
		assert.match(p.version, /^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-dev\.[1-9]\d*)?$/);
		assert.equal(p.title, 'Ergopti ' + p.tag);
		assert.equal(p.channel, loadChannels().channelForTag(p.tag));
		assert.equal(p.channel, c.ref === 'refs/heads/dev' ? 'dev' : 'main');
		assert.match(
			p.tag,
			c.ref === 'refs/heads/dev'
				? /^v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)-dev\.[1-9]\d*$/
				: /^v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)$/
		);
		assert.equal(p.prerelease, c.ref === 'refs/heads/dev' ? 'true' : 'false');
	} else {
		for (const key of ['version', 'tag', 'title', 'prerelease']) assert.equal(p[key], '');
		assert.equal(p.channel, 'dev');
	}
	return record;
}

/** Builds a create-only record from the final validation step's exact outputs. */
function create(env) {
	return validate({
		schema_version: 1,
		context: context(env),
		plan: Object.fromEntries(FIELDS.map((key) => [key, env['CI_PLAN_' + key.toUpperCase()] || '']))
	});
}

/** The older reds a plan runs again, for a refusal or a log line. */
function carried(plan) {
	return plan.carried_reds === '' ? '' : ' (older reds run again: ' + plan.carried_reds + ')';
}

/** Accepts retained earlier-attempt plans only within the same source and run. */
function receive(record, env, jobs) {
	validate(record);
	const current = context(env);
	for (const key of CONTEXT.filter((key) => key !== 'producer_attempt'))
		assert.equal(record.context[key], current[key], `Publication identity differs: ${key}`);
	assert.ok(
		BigInt(record.context.producer_attempt) <= BigInt(current.producer_attempt),
		'Publication plan comes from a future attempt.'
	);
	exactKeys(jobs, ['core', 'windows', 'macos', 'linux']);
	if (current.event === 'workflow_dispatch') {
		const outputs = Object.fromEntries(
			['windows', 'macos', 'linux'].map((os) => ['lane_' + os, record.plan['lane_' + os]])
		);
		// Common can succeed only after the validation producer succeeded. Its
		// scheduler result and the persisted plan retain the old five-job verdict.
		verifyManualJobs(current.event, current.selection, {
			...jobs,
			validate: { result: 'success', outputs }
		});
	} else {
		for (const [name, job] of Object.entries(jobs))
			if (name !== 'core' && laneLeftOut(record.context, record.plan, name))
				assert.equal(job?.result, 'skipped', 'A native lane the plan left out ran.');
			else
				assert.equal(
					job?.result,
					'success',
					'A publication lane did not succeed: ' + name + carried(record.plan)
				);
	}
	return record.plan;
}

/** Reads the exact create-owned JSON image through one bounded regular handle. */
function read(file) {
	const before = fs.lstatSync(file, { bigint: true });
	assert.ok(before.isFile() && !before.isSymbolicLink(), 'Publication plan is not a regular file.');
	assert.ok(
		before.size > 0n && before.size <= BigInt(MAX_PLAN_BYTES),
		'Publication plan size is invalid.'
	);
	const fd = fs.openSync(
		file,
		fs.constants.O_RDONLY | fs.constants.O_NONBLOCK | (fs.constants.O_NOFOLLOW || 0)
	);
	try {
		const acquired = fs.fstatSync(fd, { bigint: true });
		const same = (a, b) =>
			['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs'].every((key) => a[key] === b[key]);
		assert.ok(
			acquired.isFile() && same(before, acquired),
			'Publication plan changed before acquisition.'
		);
		const bytes = Buffer.alloc(Number(acquired.size) + 1);
		assert.equal(
			fs.readSync(fd, bytes, 0, bytes.length, 0),
			Number(acquired.size),
			'Publication plan read is incomplete or grew.'
		);
		const after = fs.lstatSync(file, { bigint: true });
		assert.ok(
			after.isFile() &&
				!after.isSymbolicLink() &&
				same(acquired, fs.fstatSync(fd, { bigint: true })) &&
				same(acquired, after),
			'Publication plan changed during reading.'
		);
		const raw = bytes.subarray(0, Number(acquired.size));
		const parsed = JSON.parse(raw.toString('utf8'));
		assert.ok(
			raw.equals(Buffer.from(JSON.stringify(parsed) + '\n', 'utf8')),
			'Publication plan bytes are not canonical.'
		);
		return parsed;
	} finally {
		fs.closeSync(fd);
	}
}

/** Uses a create-only artifact and refuses missing or malformed receiving data. */
function main(argv, env) {
	assert.ok(
		argv.length === 2 && ['create', 'receive'].includes(argv[0]),
		'Publication plan mode/path required.'
	);
	if (argv[0] === 'create') {
		const image = JSON.stringify(create(env)) + '\n';
		assert.ok(
			Buffer.byteLength(image, 'utf8') <= MAX_PLAN_BYTES,
			'Publication plan size is invalid.'
		);
		fs.writeFileSync(argv[1], image, { encoding: 'utf8', flag: 'wx' });
	} else {
		const plan = receive(read(argv[1]), env, JSON.parse(env.CI_JOB_RESULTS));
		assert.ok(env.GITHUB_OUTPUT, 'Publication output port is missing.');
		if (plan.carried_reds !== '')
			console.log('::notice::Older reds this run proved green: ' + plan.carried_reds + '.');
		fs.appendFileSync(
			env.GITHUB_OUTPUT,
			FIELDS.map((key) => `${key}=${plan[key]}\n`).join(''),
			'utf8'
		);
	}
}

if (require.main === module) {
	try {
		main(process.argv.slice(2), process.env);
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = { FIELDS, create, receive, validate, read, main };
