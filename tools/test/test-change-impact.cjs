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
// The Windows driver's entry script is named after the application (manifest/products.json).
const WINDOWS_ENTRY = `${require('#products').name('app', 'file_stem')}.ahk`;

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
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
const SITE_TOOL = rel('tools.test', 'browser/site-fixture.playwright.cjs');
const ports = (named = () => false, siteRead = () => false) => ({
	domains: FIXTURE_FEATURES,
	closure: { windows: new Set([WINDOWS_TOOL]), macos: new Set(), linux: new Set() },
	named,
	siteClosure: new Set([SITE_TOOL]),
	siteRead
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
	const unknown = plan([rel('ergopti.linux', 'symbols', 'x')]);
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

// Common's site chain runs only for a change that can reach a site page or a
// shared UI window.
{
	const site = (files, siteRead) =>
		Impact.planImpact(
			files,
			ports(() => false, siteRead)
		).site;
	// Docs, driver sources, shared driver sources and tools the site jobs do
	// not run leave it out.
	assert.equal(site([rel('docs.memory', 'README.md'), 'TODO.md', 'README.md']), false);
	assert.equal(site([expand('{ergoptia.windows}/hotstrings/adapters/registry_notify.ahk')]), false);
	assert.equal(site([expand('{ergoptia.linux}/init.lua')]), false);
	assert.equal(site([expand('{ergoptia.shared}/settings/engine/policy.lua')]), false);
	assert.equal(site([COMMON_TOOL, WINDOWS_TOOL]), false);
	checks++;
	// A site source, shared data or UI (a hotstrings catalogue), a tool the
	// site jobs run, a web asset in a driver tree, infrastructure and an
	// unclassified path run it.
	for (const file of [
		rel('site.routes', '+page.svelte'),
		expand('{ergoptia.hotstrings_catalogue}/_index.toml'),
		expand('{ergoptia.shared}/ui/a11y_prefs.js'),
		SITE_TOOL,
		expand('{ergoptia.linux}/settings/ui/panel.js'),
		rel('github.workflows', 'ci-common.yml'),
		'package-lock.json',
		rel('ergopti.linux', 'symbols', 'x')
	])
		assert.equal(site([file]), true, file);
	checks++;
	// A docs or driver file a site source reads keeps it, with the reason.
	const read = expand(`{ergoptia.windows}/${WINDOWS_ENTRY}`);
	const result = Impact.planImpact(
		[read],
		ports(
			() => false,
			(file) => file === read
		)
	);
	assert.equal(result.site, true);
	assert.ok(
		result.siteReason.includes(`${WINDOWS_ENTRY} (read by a site source)`),
		result.siteReason
	);
	assert.match(
		Impact.planImpact(['TODO.md'], ports()).siteReason,
		/no changed file reaches a site page/
	);
	checks++;
}
// What a quoted string in a site source reads: the file, a folder below its
// tree, a glob (a template placeholder is a wildcard), from the root.
{
	const ahk = expand(`{ergoptia.windows}/${WINDOWS_ENTRY}`);
	assert.ok(Impact.siteStringReads('/' + expand('{ergoptia.windows}') + '/*.ahk', ahk));
	assert.ok(Impact.siteStringReads(expand('{ergoptia.windows}') + '/${name}.ahk', ahk));
	assert.ok(Impact.siteStringReads('./' + ahk, ahk));
	assert.ok(!Impact.siteStringReads('/' + expand('{ergoptia.windows}') + '/*.exe', ahk));
	const deep = expand('{ergoptia.windows}/hotstrings/engine/a.ahk');
	assert.ok(Impact.siteStringReads(expand('{ergoptia.windows}/hotstrings'), deep));
	// A tree root, or the application root, is a path table entry, not a read.
	assert.ok(!Impact.siteStringReads(expand('{ergoptia.windows}'), deep));
	assert.ok(!Impact.siteStringReads(expand('{ergoptia}'), deep));
	assert.ok(!Impact.siteStringReads(rel('docs'), rel('docs.memory', 'README.md')));
	assert.ok(Impact.siteStringReads(rel('docs.memory'), rel('docs.memory', 'README.md')));
	checks++;
}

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
// The fixed-string port reads the same quoted strings as the pattern.
{
	const spellings = new Set([FIELD_REPORTS, 'a.md']);
	assert.deepEqual(Impact.quotedReadsOf(`local DIR = "${FIELD_REPORTS}"`, spellings), [
		FIELD_REPORTS
	]);
	assert.deepEqual(Impact.quotedReadsOf(`open('${FIELD_REPORTS}/latest.md')`, spellings), [
		`${FIELD_REPORTS}/latest.md`
	]);
	assert.deepEqual(Impact.quotedReadsOf(`-- see ${FIELD_REPORTS} for the format`, spellings), []);
	assert.deepEqual(Impact.quotedReadsOf(`"${FIELD_REPORTS}X"`, spellings), []);
	assert.deepEqual(Impact.quotedReadsOf(`"${FIELD_REPORTS}'`, spellings), []);
	assert.deepEqual(Impact.quotedReadsOf(`f('x', "a.md")`, spellings), ['a.md']);
	checks++;
}
// A change too large to grep counts as read by every lane, never as read by none.
{
	const many = Array.from(
		{ length: Impact.MAX_GUARDED_NAMES + 1 },
		(_, i) => `${rel('docs')}/many/${i}.md`
	);
	const named = Impact.quotedReadPort(many);
	assert.equal(named(`${rel('docs')}/many/0.md`, 'linux', false), true);
	checks++;
}
// Tools a script names: tools/ paths, manifest placeholders, relative requires, __dirname joins.
{
	const tools = Impact.toolsIndex([
		`${rel('tools.test')}/a.cjs`,
		`${rel('tools.test')}/lib/b.cjs`,
		`${rel('tools.test')}/fixtures/set/c.json`,
		`${rel('tools.test')}/fixtures/set/d.json`,
		`${rel('tools.build')}/e.sh`
	]);
	const text = [
		"require('./lib/b')",
		`bash ${rel('tools.build')}/e.sh`,
		"path.join(__dirname, 'fixtures', 'set', 'c.json')",
		'node {tools.test}/a.cjs'
	].join('\n');
	assert.deepEqual(Impact.toolsNamedBy(text, `${rel('tools.test')}/x.cjs`, tools).sort(), [
		`${rel('tools.build')}/e.sh`,
		`${rel('tools.test')}/a.cjs`,
		`${rel('tools.test')}/fixtures/set/c.json`,
		`${rel('tools.test')}/lib/b.cjs`
	]);
	// A named folder brings its files, a top folder does not.
	assert.deepEqual(
		Impact.toolsNamedBy(`see ${rel('tools.test')}/fixtures/set`, 'x', tools).length,
		2
	);
	assert.deepEqual(Impact.toolsNamedBy(`see ${rel('tools.test')} for the suites`, 'x', tools), []);
	checks++;
	assert.deepEqual(
		Impact.npmScriptsOf('run: npm run build:x && npm test', {
			'build:x': `node ${rel('tools.build')}/x.cjs && npm run inner`,
			inner: `bash ${rel('tools.build')}/e.sh`,
			test: `node ${rel('tools.test')}/a.cjs`
		}),
		[
			`node ${rel('tools.build')}/x.cjs && npm run inner`,
			`bash ${rel('tools.build')}/e.sh`,
			`node ${rel('tools.test')}/a.cjs`
		]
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
	assert.deepEqual(baselines, { windows: sha('c'), macos: sha('b'), linux: sha('b'), site: null });
	// A run HEAD does not descend from (a force push) proves nothing either.
	const descends = (commit) => commit !== sha('b');
	assert.deepEqual(Impact.laneBaselines('adrienm7/ergopti', api(runs, jobs), descends), {
		windows: sha('c'),
		macos: sha('a'),
		linux: sha('a'),
		site: null
	});
	assert.deepEqual(
		Impact.laneBaselines('adrienm7/ergopti', api([], {}), () => true),
		{
			windows: null,
			macos: null,
			linux: null,
			site: null
		}
	);
	// The jobs of several runs are read together, every page of them, and the
	// newest green verdict still wins; once all are found nothing more is read.
	const many = Array.from({ length: 25 }, (_, index) => ({
		id: 100 - index,
		head_sha: index.toString(16).padStart(40, '0'),
		conclusion: 'failure'
	}));
	const filler = Array.from({ length: 60 }, (_, index) => ({ name: 'Job ' + index }));
	const paged = {};
	for (const run of many) paged[run.id] = [...filler, verdict('Windows', 'failure')];
	paged[97].push(verdict('Windows', 'success'));
	paged[95].push(verdict('Windows', 'success'), verdict('macOS', 'success'));
	paged[88].push(verdict('Linux', 'success'), {
		name: Impact.SITE_BASELINE_JOB,
		conclusion: 'success'
	});
	const readPage = (endpoint) => {
		if (endpoint.includes('/workflows/ci.yml/runs?')) return { workflow_runs: many };
		const [, id, size, page] = endpoint.match(/\/runs\/(\d+)\/jobs.*per_page=(\d+)&page=(\d+)$/);
		const jobs = paged[id];
		return { total_count: jobs.length, jobs: jobs.slice((page - 1) * size, page * size) };
	};
	const batches = [];
	const proven = {};
	assert.deepEqual(
		Impact.laneBaselines(
			'adrienm7/ergopti',
			readPage,
			() => true,
			proven,
			(endpoints) => {
				batches.push(endpoints.length);
				return endpoints.map(readPage);
			}
		),
		{
			windows: many[3].head_sha,
			macos: many[5].head_sha,
			linux: many[12].head_sha,
			site: many[12].head_sha
		}
	);
	assert.deepEqual(proven, { windows: '97', macos: '95', linux: '88', site: '88' });
	assert.deepEqual(batches, [10, 10, 10, 10], 'two batches of runs, two pages each');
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
	const text = output.join('');
	const values = Object.fromEntries(
		text
			.split('\n')
			.filter(Boolean)
			.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
	);
	return {
		lanes,
		// The lane lines alone, in their order.
		output: text
			.split('\n')
			.filter((line) => line.startsWith('lane_'))
			.map((line) => line + '\n')
			.join(''),
		values,
		summary: summary.join(''),
		log
	};
};
// A Unit scope seam: the repository one reads verify-change and git.
const fullUnits = (lane) => ({ mode: 'full', reason: 'fixture', rows: ['all'], files: [] });
const noRepo = {
	changedSince: () => {
		throw new Error('git must not be read');
	},
	repositoryPorts: () => {
		throw new Error('git must not be read');
	},
	unitScope: () => {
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
		repositoryPorts: () => ports(),
		unitScope: fullUnits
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
		repositoryPorts: () => ports(),
		unitScope: fullUnits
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

// Every running lane gets its Unit scope; every run says whether the site
// chain runs and, when a dev push skips it, which green run's site it reuses.
const judge = (conclusion) => ({ name: Impact.SITE_BASELINE_JOB, conclusion });
{
	const changes = {
		[sha('a')]: [rel('docs.memory', 'README.md')],
		[sha('b')]: [rel('docs.memory', 'README.md'), expand('{ergoptia.linux}/init.lua')]
	};
	const scoped = (lane, plan, base) => ({
		mode: 'scoped',
		reason: 'fixture ' + base.slice(0, 1),
		rows: ['modules'],
		files: ['tests/unit/x/test_y.lua']
	});
	const repo = {
		changedSince: (base) => (Object.hasOwn(changes, base) ? changes[base] : null),
		repositoryPorts: () => ports(),
		unitScope: scoped
	};
	const runs = [
		{ id: 2, head_sha: sha('a'), conclusion: 'failure' },
		{ id: 1, head_sha: sha('b'), conclusion: 'success' }
	];
	const jobs = {
		2: [verdict('Windows', 'success'), verdict('macOS', 'success')],
		1: [verdict('Linux', 'success'), judge('success')]
	};
	const run = runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' },
		repo,
		api(runs, jobs)
	);
	assert.deepEqual(JSON.parse(run.values.unit_scope_linux), {
		mode: 'scoped',
		rows: ['modules'],
		files: ['tests/unit/x/test_y.lua']
	});
	assert.equal(run.values.unit_rows_linux, 'scoped:modules');
	// A lane that does not run keeps the full summary.
	assert.equal(run.values.unit_rows_windows, 'full');
	// Docs and a Linux source since the last green judge: the site chain is
	// skipped and the deployment reuses run 1's tested site.
	assert.equal(run.values.common_site, 'false');
	assert.equal(run.values.site_source_run, '1');
	assert.equal(run.values.site_source_sha, sha('b'));
	assert.match(run.summary, /\| Common site chain \| skipped \| .*reuses the site/);
	assert.match(run.summary, /\| Linux Unit tests \| rows: modules \(1 file\(s\)\)/);
	checks++;
	// No green judge among the last pushes: the site chain runs.
	const unproven = runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' },
		repo,
		api(runs, { ...jobs, 1: [verdict('Linux', 'success'), judge('failure')] })
	);
	assert.equal(unproven.values.common_site, 'true');
	assert.equal(unproven.values.site_source_run, '');
	assert.match(unproven.summary, /no green site judge/);
	checks++;
	// A site change since the judge runs it.
	const siteChanges = { ...changes, [sha('b')]: [rel('site.routes', '+page.svelte')] };
	const siteRun = runMain(
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' },
		{ ...repo, changedSince: (base) => siteChanges[base] ?? null },
		api(runs, jobs)
	);
	assert.equal(siteRun.values.common_site, 'true');
	assert.match(siteRun.summary, /\| Common site chain \| runs \| .*\+page\.svelte \(site source\)/);
	checks++;
	// A pull request skips it without a run to reuse: it never deploys.
	const pull = runMain(
		{
			CI_EVENT: 'pull_request',
			CI_REF: 'refs/pull/9/merge',
			CI_RELEASE: 'false',
			CI_PR_BASE: sha('a')
		},
		repo
	);
	assert.equal(pull.values.common_site, 'false');
	assert.equal(pull.values.site_source_run, '');
	checks++;
	// main, a publishing run and a manual run run every Unit row and the site chain.
	for (const env of [
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/main', CI_RELEASE: 'true' },
		{ CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'true' },
		{ CI_EVENT: 'workflow_dispatch', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' }
	]) {
		const full = runMain(env, noRepo);
		assert.equal(full.values.common_site, 'true');
		for (const lane of Impact.LANES) assert.equal(full.values['unit_rows_' + lane], 'full');
		checks++;
	}
}

// The nightly backstop dispatches a full run unless the dev head is proven.
{
	const nightlyApi = (runs, jobs) => (endpoint) =>
		endpoint.endsWith('/commits/dev') ? { sha: sha('f') } : api(runs, jobs)(endpoint);
	const all = [
		verdict('Windows', 'success'),
		verdict('macOS', 'success'),
		verdict('Linux', 'success'),
		{ name: Impact.SITE_BASELINE_JOB, conclusion: 'success' }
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
	// Nor one that skipped the site chain.
	assert.equal(
		attempt([{ id: 5, status: 'completed', head_sha: sha('f') }], { 5: all.slice(0, 3) }),
		true
	);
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

// Started as a program, the planner must export before it runs: the selection it
// loads requires it back, and met an empty module on the first scoped lane.
{
	const source = fs.readFileSync(path.join(ROOT, rel('tools.ci', 'change-impact.cjs')), 'utf8');
	const [exported, started] = ['module.exports = {', 'if (require.main === module)'].map((text) =>
		source.indexOf(text)
	);
	assert.ok(exported > 0 && exported < started, 'the planner exports before it runs');
	checks++;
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

// The site closure holds what the site jobs run and nothing a lane alone
// runs; the site job text is cut from ci-common.yml job by job.
{
	const workflow = fs.readFileSync(
		path.join(ROOT, rel('github.workflows', 'ci-common.yml')),
		'utf8'
	);
	const text = Impact.siteJobsText(workflow);
	for (const job of Impact.SITE_CHAIN_JOBS) assert.ok(text.includes('  ' + job + ':\n'), job);
	assert.ok(!text.includes('  shared-validation:'));
	assert.ok(!text.includes('  common-verdict:'));
	refuses(() => Impact.siteJobsText(workflow.replace('  common-build:', '  common-built:')));
	const closure = Impact.siteToolClosure();
	assert.ok(closure.has(rel('tools.test', 'browser/site-structure.playwright.cjs')));
	// npm runs prebuild before build: the site build's tools are in.
	assert.ok(closure.has(rel('tools.build', 'build-site-static.cjs')));
	assert.ok(!closure.has(rel('tools.test', 'test-change-impact.cjs')));
	checks++;
}
// The real read guard: docs no site source reads and driver sources leave the
// site chain out; the top-level AutoHotkey files the versions page globs do not.
{
	const files = [
		rel('docs.tooling', 'ci-timing.md'),
		'TODO.md',
		expand('{ergoptia.linux}/init.lua'),
		expand('{ergoptia.windows}/hotstrings/engine/matcher/engine_main.ahk'),
		expand(`{ergoptia.windows}/${WINDOWS_ENTRY}`)
	];
	const real = Impact.repositoryPorts(files);
	assert.deepEqual(
		files.map((file) => Impact.classifySiteFile(file, real).site),
		[false, false, false, false, true]
	);
	checks++;
}

console.log(`Change impact planner: ${checks} checks passed.`);
