// tools/test/test-change-impact.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Planner Tests
 * DESCRIPTION:
 * Proves the lane decisions CI and verify-change share: a feature change runs
 * that feature's lanes, a docs change runs no native lane, shared
 * infrastructure runs everything, and a dev push measures each lane from that
 * lane's last green verdict.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { rel, expand } = require('#paths');
const Impact = require('../ci/change-impact.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
let checks = 0;
const refuses = (action) => {
	assert.throws(action);
	checks++;
};

// Fixture ports: deliberately three feature names only, the ones the paths
// below use (not a scan of the trees), a tiny tool closure, no quoted reads.
const FIXTURE_FEATURES = 'hotstrings tap_hold settings'.split(' ');
const WINDOWS_TOOL = rel('tools.test', 'run-ahk-fixture.cjs');
const COMMON_TOOL = rel('tools.test', 'test-common-fixture.cjs');
const ports = (named = () => false) => ({
	domains: FIXTURE_FEATURES,
	closure: { windows: new Set([WINDOWS_TOOL]), macos: new Set(), linux: new Set() },
	named
});
const plan = (files, named) => Impact.planImpact(files, ports(named));
const lanesOf = (result) => Impact.LANES.filter((lane) => result.lanes[lane]);

// ==================================================
// ======= 1/ Path classes ==========================
// ==================================================

// A hotstrings-only change runs the hotstrings suites on the three OS (Common
// always runs) and nothing marks it full.
{
	const hotstrings = plan([expand('{ergoptia.hotstrings_catalogue}/_index.toml')]);
	assert.deepEqual(lanesOf(hotstrings), ['windows', 'macos', 'linux']);
	assert.deepEqual(hotstrings.features, ['hotstrings']);
	assert.equal(hotstrings.full, false);
	checks++;
}
// A driver's own hotstrings source runs that driver's lane only.
{
	const windows = plan([expand('{ergoptia.windows}/hotstrings/adapters/registry_notify.ahk')]);
	assert.deepEqual(lanesOf(windows), ['windows']);
	assert.deepEqual(windows.features, ['hotstrings']);
	assert.match(windows.reasons.macos, /not affected/);
	checks++;
}
// A docs-only change runs no driver lane.
{
	const docs = plan([rel('docs.memory', 'README.md'), 'TODO.md', rel('docs.plans', 'x.md')]);
	assert.deepEqual(lanesOf(docs), []);
	assert.equal(docs.full, false);
	checks++;
}
// A site-only change runs no driver lane either.
assert.deepEqual(lanesOf(plan([rel('site.routes', '+page.svelte')])), []);
checks++;
// A workflow change runs everything.
for (const file of [
	rel('github.workflows', 'ci.yml'),
	rel('github.workflows', 'ci-macos.yml'),
	'manifest/paths.json',
	'package-lock.json',
	'package.json',
	'.node-version',
	rel('tools.ci', 'change-impact.cjs'),
	rel('tools.lib', 'repo-paths.cjs')
]) {
	const result = plan([file]);
	assert.deepEqual(lanesOf(result), ['windows', 'macos', 'linux'], file);
	assert.equal(result.full, true, file);
	checks++;
}
// An unclassified path is shared until proven otherwise.
{
	const unknown = plan([rel('ergopti', 'linux', 'symbols', 'x')]);
	assert.deepEqual(lanesOf(unknown), ['windows', 'macos', 'linux']);
	assert.equal(unknown.full, true);
	checks++;
}
// Shared AutoHotkey runs Windows, shared Lua macOS and Linux, other shared data all.
assert.deepEqual(lanesOf(plan([expand('{ergoptia.shared}/settings/engine/policy.ahk')])), [
	'windows'
]);
assert.deepEqual(lanesOf(plan([expand('{ergoptia.shared}/settings/engine/policy.lua')])), [
	'macos',
	'linux'
]);
assert.deepEqual(lanesOf(plan([expand('{ergoptia.shared}/core/features.json')])), [
	'windows',
	'macos',
	'linux'
]);
checks++;
// A tool runs the lanes whose closure holds it; any other tool runs Common only.
assert.deepEqual(lanesOf(plan([WINDOWS_TOOL])), ['windows']);
assert.deepEqual(lanesOf(plan([COMMON_TOOL])), []);
checks++;
// A docs, site or driver file another lane's sources read keeps that lane.
{
	const read = rel('docs', 'field-reports', 'a.md');
	const named = (name, lane) => lane === 'linux' && name === rel('docs', 'field-reports');
	assert.deepEqual(lanesOf(plan([read], named)), ['linux']);
	const site = (name, lane) => lane === 'macos' && name === rel('site.lib');
	assert.deepEqual(lanesOf(plan([rel('site.lib', 'x.js')], site)), ['macos']);
	const driverFile = expand('{ergoptia.linux}/settings/engine/x.lua');
	const driverRead = (name, lane) => lane === 'macos' && name === driverFile;
	assert.deepEqual(lanesOf(plan([driverFile], driverRead)), ['macos', 'linux']);
	// The driver tree root itself is too broad a name to count as a read.
	const rootRead = (name) => name === expand('{ergoptia.linux}');
	assert.deepEqual(lanesOf(plan([driverFile], rootRead)), ['linux']);
	checks++;
}
// verify-change selects its local driver suites through the same rule.
assert.deepEqual(Impact.lanesOfAppFile(expand('{ergoptia.macos}/init.lua')), ['macos']);
assert.deepEqual(Impact.lanesOfAppFile(rel('tools.test', 'x.cjs')), ['windows', 'macos', 'linux']);
checks++;

// ==================================================
// ======= 2/ Names and reads =======================
// ==================================================

const FIELD_REPORTS = rel('docs', 'field-reports');
assert.deepEqual(Impact.namesOf(`${FIELD_REPORTS}/a.md`), [`${FIELD_REPORTS}/a.md`, FIELD_REPORTS]);
assert.deepEqual(Impact.namesOf('README.md'), ['README.md']);
checks++;
const quotedRead = new RegExp(Impact.quotedReadPattern(FIELD_REPORTS));
assert.ok(quotedRead.test(`local DIR = "${FIELD_REPORTS}"`));
assert.ok(quotedRead.test(`open('${FIELD_REPORTS}/latest.md')`));
assert.ok(!quotedRead.test(`-- see ${FIELD_REPORTS} for the format`));
assert.ok(!quotedRead.test(`"${FIELD_REPORTS}X"`));
assert.ok(!new RegExp(Impact.quotedReadPattern('a.md')).test('"aXmd"'));
checks++;
// A change too large to grep counts as read by every lane, never as read by none.
{
	const many = Array.from({ length: Impact.MAX_GUARDED_NAMES + 1 }, (_, i) => `docs/many/${i}.md`);
	const named = Impact.quotedReadPort(many);
	assert.equal(named('docs/many/0.md', 'linux', false), true);
	checks++;
}
// Tools a script names: tools/ paths, manifest placeholders, relative requires, __dirname joins.
{
	const tools = Impact.toolsIndex([
		'tools/test/a.cjs',
		'tools/test/lib/b.cjs',
		'tools/test/fixtures/set/c.json',
		'tools/test/fixtures/set/d.json',
		'tools/build/e.sh'
	]);
	const text = [
		"require('./lib/b')",
		'bash tools/build/e.sh',
		"path.join(__dirname, 'fixtures', 'set', 'c.json')",
		'node {tools.test}/a.cjs'
	].join('\n');
	assert.deepEqual(Impact.toolsNamedBy(text, 'tools/test/x.cjs', tools).sort(), [
		'tools/build/e.sh',
		'tools/test/a.cjs',
		'tools/test/fixtures/set/c.json',
		'tools/test/lib/b.cjs'
	]);
	// A named folder brings its files, a top folder does not.
	assert.deepEqual(Impact.toolsNamedBy('see tools/test/fixtures/set', 'x', tools).length, 2);
	assert.deepEqual(Impact.toolsNamedBy('see tools/test for the suites', 'x', tools), []);
	checks++;
	assert.deepEqual(
		Impact.npmScriptsOf('run: npm run build:x && npm test', {
			'build:x': 'node tools/build/x.cjs && npm run inner',
			inner: 'bash tools/build/e.sh',
			test: 'node tools/test/a.cjs'
		}),
		['node tools/build/x.cjs && npm run inner', 'bash tools/build/e.sh', 'node tools/test/a.cjs']
	);
	checks++;
}

// ==================================================
// ======= 3/ Runs that narrow ======================
// ==================================================

assert.equal(
	Impact.narrowing({ event: 'push', ref: 'refs/heads/dev', release: 'false' }).narrow,
	true
);
assert.equal(
	Impact.narrowing({ event: 'pull_request', ref: 'refs/pull/1/merge', release: 'false' }).narrow,
	true
);
for (const run of [
	{ event: 'push', ref: 'refs/heads/main', release: 'false' },
	{ event: 'push', ref: 'refs/heads/main', release: 'true' },
	{ event: 'push', ref: 'refs/heads/dev', release: 'true' },
	{ event: 'workflow_dispatch', ref: 'refs/heads/dev', release: 'false' }
])
	assert.equal(Impact.narrowing(run).narrow, false, JSON.stringify(run));
checks++;

// ==================================================
// ======= 4/ Lane baselines ========================
// ==================================================

const sha = (letter) => letter.repeat(40);
const verdict = (title, conclusion) => ({
	name: title + ' / Verdict (All mandatory results)',
	conclusion
});
const api = (runs, jobsByRun) => (endpoint) => {
	if (endpoint.includes('/workflows/ci.yml/runs?')) return { workflow_runs: runs };
	const id = Number(endpoint.match(/\/runs\/(\d+)\/jobs/)[1]);
	const jobs = jobsByRun[id] || [];
	return endpoint.endsWith('&page=1')
		? { total_count: jobs.length, jobs }
		: { total_count: jobs.length, jobs: [] };
};
{
	const runs = [
		{ id: 4, head_sha: sha('d'), conclusion: 'cancelled' },
		{ id: 3, head_sha: sha('c'), conclusion: 'failure' },
		{ id: 2, head_sha: sha('b'), conclusion: 'failure' },
		{ id: 1, head_sha: sha('a'), conclusion: 'success' }
	];
	const jobs = {
		4: [verdict('Windows', 'success'), verdict('macOS', 'success'), verdict('Linux', 'success')],
		3: [verdict('Windows', 'success'), verdict('macOS', 'failure')],
		2: [verdict('macOS', 'success'), verdict('Linux', 'success')],
		1: [verdict('Windows', 'success'), verdict('macOS', 'success'), verdict('Linux', 'success')]
	};
	const baselines = Impact.laneBaselines('adrienm7/ergopti', api(runs, jobs), () => true);
	// A cancelled run proves nothing; each lane takes its own newest green verdict.
	assert.deepEqual(baselines, { windows: sha('c'), macos: sha('b'), linux: sha('b') });
	// A run HEAD does not descend from (a force push) proves nothing either.
	const descends = (commit) => commit !== sha('b');
	assert.deepEqual(Impact.laneBaselines('adrienm7/ergopti', api(runs, jobs), descends), {
		windows: sha('c'),
		macos: sha('a'),
		linux: sha('a')
	});
	assert.deepEqual(
		Impact.laneBaselines('adrienm7/ergopti', api([], {}), () => true),
		{
			windows: null,
			macos: null,
			linux: null
		}
	);
	checks++;
	refuses(() => Impact.laneBaselines('../foreign', api(runs, jobs), () => true));
	refuses(() =>
		Impact.laneBaselines(
			'adrienm7/ergopti',
			() => ({}),
			() => true
		)
	);
	refuses(() =>
		Impact.laneBaselines('adrienm7/ergopti', api([{ id: 1, head_sha: 'HEAD' }], {}), () => true)
	);
}

// ==================================================
// ======= 5/ CI entry point ========================
// ==================================================

const runMain = (env, repo, readApi) => {
	const output = [];
	const summary = [];
	const log = [];
	const lanes = Impact.main(
		{
			CI_LANE_WINDOWS: 'true',
			CI_LANE_MACOS: 'true',
			CI_LANE_LINUX: 'true',
			GITHUB_REPOSITORY: 'adrienm7/ergopti',
			...env
		},
		{
			output: (text) => output.push(text),
			summary: (text) => summary.push(text),
			log: (line) => log.push(line),
			readApi:
				readApi ||
				(() => {
					throw new Error('The API must not be read');
				}),
			repo
		}
	);
	return { lanes, output: output.join(''), summary: summary.join(''), log };
};
const noRepo = {
	changedSince: () => {
		throw new Error('git must not be read');
	},
	repositoryPorts: () => {
		throw new Error('git must not be read');
	}
};
// A manual run keeps its selection without reading the API or git.
{
	const run = runMain(
		{
			CI_EVENT: 'workflow_dispatch',
			CI_REF: 'refs/heads/dev',
			CI_RELEASE: 'false',
			CI_LANE_WINDOWS: 'false',
			CI_LANE_LINUX: 'false'
		},
		noRepo
	);
	assert.equal(run.output, 'lane_windows=false\nlane_macos=true\nlane_linux=false\n');
	checks++;
}
// main and a publishing dev push run every lane.
for (const env of [
	{ CI_EVENT: 'push', CI_REF: 'refs/heads/main', CI_RELEASE: 'true' },
	{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'true' }
]) {
	assert.equal(
		runMain(env, noRepo).output,
		'lane_windows=true\nlane_macos=true\nlane_linux=true\n'
	);
	checks++;
}
// A dev push measures each lane from its own green verdict and records why.
{
	const changes = {
		[sha('a')]: [rel('docs.memory', 'README.md')],
		[sha('b')]: [rel('docs.memory', 'README.md'), expand('{ergoptia.linux}/init.lua')]
	};
	const repo = {
		changedSince: (base) => (Object.hasOwn(changes, base) ? changes[base] : null),
		repositoryPorts: () => ports()
	};
	const runs = [
		{ id: 2, head_sha: sha('a'), conclusion: 'failure' },
		{ id: 1, head_sha: sha('b'), conclusion: 'success' }
	];
	const jobs = {
		2: [verdict('Windows', 'success'), verdict('macOS', 'success')],
		1: [verdict('Linux', 'success')]
	};
	const run = runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' },
		repo,
		api(runs, jobs)
	);
	assert.equal(run.output, 'lane_windows=false\nlane_macos=false\nlane_linux=true\n');
	assert.match(run.summary, /\| Windows \| skipped \| not affected/);
	assert.match(run.summary, /\| Linux \| runs \| .*init\.lua/);
	assert.ok(run.log.some((line) => /^macOS lane skipped: not affected/.test(line)));
	checks++;
}
// A lane no recent green verdict proves runs; a pull request uses its base.
{
	const repo = {
		changedSince: (base) => (base === sha('e') ? [rel('docs.memory', 'README.md')] : null),
		repositoryPorts: () => ports()
	};
	const dev = runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' },
		repo,
		api([], {})
	);
	assert.equal(dev.output, 'lane_windows=true\nlane_macos=true\nlane_linux=true\n');
	assert.match(dev.summary, /no green Windows verdict/);
	const pull = runMain(
		{
			CI_EVENT: 'pull_request',
			CI_REF: 'refs/pull/9/merge',
			CI_RELEASE: 'false',
			CI_PR_BASE: sha('e')
		},
		repo
	);
	assert.equal(pull.output, 'lane_windows=false\nlane_macos=false\nlane_linux=false\n');
	checks++;
	refuses(() =>
		runMain({ CI_EVENT: 'pull_request', CI_REF: 'refs/pull/9/merge', CI_RELEASE: 'false' }, repo)
	);
}
refuses(() =>
	runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/main', CI_RELEASE: 'true', CI_LANE_WINDOWS: 'yes' },
		noRepo
	)
);

// The nightly backstop dispatches a full run unless the dev head is proven.
{
	const nightlyApi = (runs, jobs) => (endpoint) =>
		endpoint.endsWith('/commits/dev') ? { sha: sha('f') } : api(runs, jobs)(endpoint);
	const all = [
		verdict('Windows', 'success'),
		verdict('macOS', 'success'),
		verdict('Linux', 'success')
	];
	const attempt = (runs, jobs) => {
		let dispatched = 0;
		const result = Impact.nightly('adrienm7/ergopti', {
			readApi: nightlyApi(runs, jobs),
			dispatch: () => dispatched++,
			log: () => {}
		});
		assert.equal(dispatched, result ? 1 : 0);
		return result;
	};
	assert.equal(attempt([], {}), true);
	// A narrowed dev push that skipped a lane does not prove the head.
	assert.equal(
		attempt([{ id: 5, status: 'completed', head_sha: sha('f') }], { 5: all.slice(0, 2) }),
		true
	);
	assert.equal(attempt([{ id: 5, status: 'completed', head_sha: sha('f') }], { 5: all }), false);
	assert.equal(
		attempt([{ id: 6, status: 'in_progress', event: 'workflow_dispatch', head_sha: sha('f') }], {}),
		false
	);
	checks++;
	refuses(() => Impact.nightly('../foreign', { readApi: () => ({}), dispatch() {}, log() {} }));
	refuses(() =>
		Impact.nightly('adrienm7/ergopti', { readApi: () => ({}), dispatch() {}, log() {} })
	);
}

// ==================================================
// ======= 6/ The real repository ===================
// ==================================================

// Every tools file a lane workflow names is in that lane's closure, and a
// tool no lane names is not: the closure is derived, not kept by hand.
{
	const closure = Impact.laneToolClosure();
	for (const lane of Impact.LANES) {
		const workflow = fs.readFileSync(
			path.join(ROOT, rel('github.workflows', 'ci-' + lane + '.yml')),
			'utf8'
		);
		const named = [...workflow.matchAll(/tools\/[A-Za-z0-9_./-]+\.(?:cjs|sh|ps1|py)/g)]
			.map((match) => match[0])
			.filter((file) => fs.existsSync(path.join(ROOT, file)));
		assert.ok(named.length > 0, lane + ' workflow names no tool');
		for (const file of named) assert.ok(closure[lane].has(file), lane + ' closure misses ' + file);
	}
	assert.ok(!closure.windows.has(rel('tools.test', 'test-change-impact.cjs')));
	checks++;
}

console.log(`Change impact planner: ${checks} checks passed.`);
