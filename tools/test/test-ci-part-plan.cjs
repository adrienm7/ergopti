// tools/test/test-ci-part-plan.cjs

/**
 * ==============================================================================
 * MODULE: CI Part Plan Tests
 * DESCRIPTION:
 * Holds what a dev push runs after each everyday kind of change, on the real
 * repository, and what it carries over from red runs: a job green on the same
 * inputs is not run again, a red one is run again whole until it is green, and
 * no path is left unclassified.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { rel, expand } = require('#paths');
const { TREES_REL } = require('../lib/paths.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const PartPlan = require('../ci/scope/part-plan.cjs');
const { ANDROID_JOB } = PartPlan;
const CommonLots = require('../ci/scope/common-lots.cjs');
const Classes = require('../ci/scope/impact-classes.cjs');
const CommonScope = require('../ci/scope/common-scope.cjs');
const Ledger = require('../ci/verdicts/job-ledger.cjs');
const UnitScope = require('../ci/scope/unit-scope.cjs');
const UnitVerdict = require('../ci/verdicts/unit-verdict.cjs');
const Verify = require('./verify-change.cjs');
const Scans = require('./lib/check-scans.cjs');
const { checkSources } = require('./lib/check-sources.cjs');

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
const DEV = 'refs/heads/dev';
const INVENTORY = require('./lib/js-feature-inventory.cjs').loadInventory(ROOT);
let checks = 0;
const held = (action) => {
	action();
	checks++;
};

const tracked = execFileSync('git', ['ls-files', '-z'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 1 << 28
})
	.split('\0')
	.filter(Boolean);
const PARTS = PartPlan.runParts(CommonLots.lotsOf(DEV));
const sha = (letter) => letter.repeat(40);

/**
 * Plans one dev push against past runs, newest first: each names its head and
 * the conclusion of the parts it settled ("*" for every other part).
 */
function plan(runs, changes) {
	const listing = runs.map(({ head, conclusion = 'failure', event = 'push' }, index) => ({
		id: runs.length - index,
		head_sha: sha(head),
		conclusion,
		event
	}));
	const jobsOf = ({ jobs }) =>
		Object.entries(PARTS)
			.map(([part, { proof }]) => ({ name: proof, conclusion: jobs[part] ?? jobs['*'] }))
			.filter((job) => job.conclusion)
			.concat(jobs.extra || []);
	const values = {};
	let summary = '';
	Impact.main(
		{
			CI_LANE_WINDOWS: 'true',
			CI_LANE_MACOS: 'true',
			CI_LANE_LINUX: 'true',
			GITHUB_REPOSITORY: 'adrienm7/ergopti',
			CI_EVENT: 'push',
			CI_REF: DEV,
			CI_RELEASE: 'false'
		},
		{
			output: (text) => {
				const line = text.trimEnd();
				values[line.slice(0, line.indexOf('='))] = line.slice(line.indexOf('=') + 1);
			},
			summary: (text) => (summary += text),
			log: () => {},
			readApi: (endpoint) => {
				if (endpoint.includes('/workflows/ci.yml/runs?')) return { workflow_runs: listing };
				const [, id, page] = endpoint.match(/\/runs\/(\d+)\/jobs.*&page=(\d+)$/);
				const jobs = jobsOf(runs[runs.length - Number(id)]);
				return { total_count: jobs.length, jobs: page === '1' ? jobs : [] };
			},
			repo: {
				changedSince: (base) => changes[base[0]] ?? null,
				repositoryPorts: (files) => Impact.repositoryPorts(files),
				unitScope: (lane, record) =>
					UnitScope.unitScope(lane, record, (files) => Verify.driverTestScope(files, null)),
				commonChecks: (record) => Verify.changeCheckIds(record.files.map(({ file }) => file))
			}
		}
	);
	const lanes = Object.fromEntries(
		Impact.LANES.filter((lane) => values['lane_' + lane] === 'true').map((lane) => [
			lane,
			{ tail: values['tail_' + lane] === 'true', ...JSON.parse(values['unit_scope_' + lane]) }
		])
	);
	const common = JSON.parse(values.common_scope);
	return { values, summary, lanes, common, site: values.common_site === 'true' };
}
/** The plan of one push after a run that proved everything. */
const after = (...files) => plan([{ head: 'a', jobs: { '*': 'success' } }], { a: files });
const first = (pattern) => {
	const file = tracked.find((candidate) => pattern.test(candidate));
	assert.ok(file, 'the repository holds a file for ' + pattern);
	return file;
};
const lotsRun = ({ common }) =>
	Object.entries(common.lots)
		.filter(([, scope]) => scope === CommonScope.FULL || scope.length > 0)
		.map(([feature]) => feature);

// ==================================================
// ======= 1/ What each everyday change runs ========
// ==================================================

const APP = TREES_REL;
const HOTSTRINGS = first(Classes.HOTSTRING_DATA);

// A packaged hotstring: no OS lane. Common checks its format and data, once.
held(() => {
	const run = after(HOTSTRINGS);
	assert.deepEqual(run.lanes, {});
	assert.equal(run.common.lots['hotstrings-format'], CommonScope.FULL);
	// A check edited since its scans were recorded is picked for more files until the
	// next record, so counting it would turn this red by the number of edited checks.
	const record = Scans.readRecord();
	const names = INVENTORY.checks.filter(
		(check) =>
			check.args.some((arg) => arg.endsWith('.cjs')) &&
			Scans.isRecorded(check, checkSources, record)
	);
	const picked = new Set(Object.values(run.common.lots).flat());
	const selected = names.filter(({ id }) => picked.has(id));
	assert.ok(names.length > INVENTORY.checks.length / 2, 'most checks have a record');
	assert.ok(
		selected.length > 0 && selected.length < names.length / 10,
		`a few checks, not all: ${selected.length} of ${names.length}`
	);
});
// The Android app: its own job, no desktop lane, no site; a push that left it red runs it again.
held(() => {
	const source = first(new RegExp('^' + rel('ergoptia.android') + '/src/.+\\.java$'));
	const run = after(source);
	assert.equal(run.values.android, 'true');
	assert.deepEqual(run.lanes, {});
	assert.equal(run.site, false);
	assert.equal(after('TODO.md').values.android, 'false');
	const carried = plan(
		[
			{ head: 'b', jobs: { android: 'failure' } },
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ a: ['TODO.md', source], b: ['TODO.md'] }
	);
	assert.equal(carried.values.android, 'true');
	assert.match(carried.values.carried_reds, new RegExp(ANDROID_JOB));
});
// A site page and the site's content: the site chain alone.
for (const file of [
	rel('site.routes', '+page.svelte'),
	first(new RegExp('^' + rel('site') + '/content/data/_generated/.+\\.json$'))
])
	held(() => {
		const run = after(file);
		assert.deepEqual(run.lanes, {}, file);
		assert.equal(run.site, true, file);
	});
// Docs and TODO: no lane, no site, no slow suite.
held(() => {
	const run = after('TODO.md', rel('docs.memory', 'README.md'));
	assert.deepEqual(run.lanes, {});
	assert.equal(run.site, false);
	for (const lot of ['properties', 'mutation-rehearsal', 'hotstrings-format', 'shared-ui'])
		assert.deepEqual(run.common.lots[lot], [], lot);
});
// A translation: the unit tests that read it on each OS, no package or launch.
held(() => {
	const run = after(
		rel('i18n.package') + '/locales/fr.json',
		rel('i18n') + '/data/locales/fr.json'
	);
	assert.deepEqual(Object.keys(run.lanes), Impact.LANES);
	for (const [lane, { tail, mode, files, whole }] of Object.entries(run.lanes)) {
		assert.equal(tail, false, lane);
		assert.equal(mode, 'scoped', lane);
		assert.ok(files.length > 0, lane);
		assert.deepEqual(whole, [], lane);
	}
});
// One unit test: that test, on its own OS.
held(() => {
	const file = first(new RegExp('^' + APP + '/macos/tests/unit/.+/test_[a-z_]+\\.lua$'));
	const run = after(file);
	assert.deepEqual(Object.keys(run.lanes), ['macos']);
	assert.deepEqual(run.lanes.macos.files, [file.slice((APP + '/macos/').length)]);
	assert.equal(run.lanes.macos.tail, false);
});
// A driver's source: its own lane, with its package and its launch.
held(() => {
	const run = after(first(new RegExp('^' + APP + '/linux/hotstrings/engine/.+\\.lua$')));
	assert.deepEqual(Object.keys(run.lanes), ['linux']);
	assert.equal(run.lanes.linux.tail, true);
	assert.deepEqual(run.lanes.linux.whole, [], 'the other distributions wait');
});
// A shared window's style: the site chain, which renders every window.
held(() => {
	const run = after(rel('lab.ui') + '/hotstring_editor/style.css');
	assert.equal(run.site, true);
	for (const { tail } of Object.values(run.lanes)) assert.equal(tail, false);
});
// A ratchet baseline: Common, without the property and mutation suites.
held(() => {
	const run = after(rel('tools') + '/lint/baselines/code-quality-baseline.json');
	assert.deepEqual(run.lanes, {});
	assert.equal(run.site, false);
	assert.deepEqual(run.common.lots.properties, []);
});
// A lane's workflow: that lane, whole.
held(() => {
	const run = after(rel('github.workflows', 'ci-windows.yml'));
	assert.deepEqual(Object.keys(run.lanes), ['windows']);
	assert.equal(run.lanes.windows.mode, 'full');
	assert.equal(run.lanes.windows.tail, true);
});
// Shared infrastructure and a path nobody classified: everything.
for (const file of ['package-lock.json', 'manifest/paths.json', 'unknown-root/x.txt'])
	held(() => {
		const run = after(file);
		for (const lane of Impact.LANES) {
			// Everything but the Linux distributions, which wait for the complete run.
			const { mode, whole } = run.lanes[lane];
			if (lane === 'linux') assert.deepEqual(whole, UnitScope.allRows(lane), file);
			else assert.equal(mode, 'full', file);
			assert.equal(run.lanes[lane].tail, true, file);
		}
		assert.equal(run.common.mode, CommonScope.FULL, file);
		assert.equal(run.site, true, file);
	});
// package.json: its scripts alone are not a dependency change.
held(() => {
	const base = { name: 'x', scripts: { a: '1', b: '2' }, dependencies: { c: '1' } };
	const text = (value) => JSON.stringify(value);
	assert.deepEqual(
		Classes.changedScripts(text(base), text({ ...base, scripts: { a: '1', b: '3', d: '4' } })),
		['b', 'd']
	);
	assert.equal(
		Classes.changedScripts(text(base), text({ ...base, dependencies: { c: '2' } })),
		null
	);
	const lanes = (scriptLanes) =>
		Impact.classifyFile('package.json', {
			domains: [],
			closure: {},
			named: () => false,
			scriptLanes
		});
	assert.deepEqual(lanes(['linux']).lanes, ['linux']);
	assert.deepEqual(lanes([]).lanes, []);
	assert.equal(lanes(null).full, true);
});

// ==================================================
// ======= 2/ Every path is classified ==============
// ==================================================

// An unclassified path runs everything: safe, and slow for whoever edits it.
// Name what it can break in impact-classes.cjs instead of adding it here.
held(() => {
	const ports = {
		domains: [],
		closure: Object.fromEntries(Impact.LANES.map((lane) => [lane, new Set()])),
		named: () => false
	};
	assert.deepEqual(
		tracked.filter((file) => Impact.classifyFile(file, ports).kind === 'unclassified'),
		[],
		'unclassified paths run every lane: give each a class in ' +
			rel('tools.ci', 'scope/impact-classes.cjs')
	);
});

// ==================================================
// ======= 3/ Red for days ==========================
// ==================================================

const DOCS = ['TODO.md'];
// One Unit row has been red since run 2. A docs push runs that row again,
// whole, and no other row; the lane's later stages were never proven, so they
// run too.
held(() => {
	const windows = Object.fromEntries(
		UnitScope.allRows('windows').map((row) => ['windows:' + row, 'success'])
	);
	const run = plan(
		[
			{
				head: 'c',
				jobs: { '*': 'success', ...windows, 'windows:core': 'failure', windows: 'failure' }
			},
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ c: DOCS, a: [...DOCS, expand('{ergoptia.windows}/hotstrings/adapters/registry_notify.ahk')] }
	);
	assert.deepEqual(Object.keys(run.lanes), ['windows']);
	assert.deepEqual(run.lanes.windows.rows, ['core']);
	assert.deepEqual(run.lanes.windows.whole, ['core']);
	assert.equal(run.lanes.windows.tail, true, 'the later stages never ran green on that source');
	assert.equal(run.values.carried_reds, 'Windows / Unit tests (core)');
	assert.match(run.summary, /core: red since run 2 \(Windows \/ Unit tests \(core\): failure\)/);
	assert.match(
		run.summary,
		/Still red from an older run, run again whole: Windows \/ Unit tests \(core\)/
	);
});
// A red whose change is elsewhere is still carried: no push can hide it.
for (const conclusion of ['failure', 'cancelled', 'timed_out'])
	held(() => {
		const e2e = 'macOS / E2E tests (Tooltip canvas (macOS 15, Apple silicon))';
		const run = plan(
			[
				{
					head: 'c',
					jobs: { '*': 'success', macos: 'failure', extra: [{ name: e2e, conclusion }] }
				},
				{ head: 'a', jobs: { '*': 'success' } }
			],
			{ c: DOCS, a: DOCS }
		);
		assert.deepEqual(Object.keys(run.lanes), ['macos'], conclusion);
		assert.equal(run.lanes.macos.tail, true);
		assert.deepEqual(run.lanes.macos.rows, ['meta'], 'the green rows are not run again');
		assert.equal(run.values.carried_reds, e2e);
	});
// Once a newer run proves the part green, it is carried no more.
held(() => {
	const run = plan(
		[
			{ head: 'd', jobs: { '*': 'success' } },
			{ head: 'c', jobs: { 'linux:ui': 'failure' } }
		],
		{ d: DOCS, c: DOCS }
	);
	assert.deepEqual(run.lanes, {});
	assert.equal(run.values.carried_reds, '');
	assert.match(run.summary, /No older red to carry/);
});
// A complete run counts: a red it finds is carried by the next push.
held(() => {
	const run = plan(
		[
			{ head: 'c', event: 'workflow_dispatch', jobs: { '*': 'success', 'linux:core': 'failure' } },
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ c: DOCS, a: DOCS }
	);
	assert.deepEqual(run.lanes.linux.whole, ['core']);
	// A run of another trigger proves nothing and accuses nothing.
	const other = plan(
		[
			{ head: 'c', event: 'schedule', jobs: { 'linux:core': 'failure' } },
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ c: DOCS, a: DOCS }
	);
	assert.deepEqual(other.lanes, {});
});
// A red Common lot runs whole; the others keep to the change.
held(() => {
	const run = plan(
		[
			{ head: 'c', jobs: { '*': 'success', 'common:menus': 'failure' } },
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ c: DOCS, a: DOCS }
	);
	assert.equal(run.common.lots.menus, CommonScope.FULL);
	assert.notEqual(run.common.lots['shared-ui'], CommonScope.FULL);
	assert.match(run.values.carried_reds, /Common \/ Unit tests \(Menus\)/);
});
// A push a newer one replaced while it waited ran no job: its files still
// count from the older proof, and an older red stays carried.
held(() => {
	const source = expand('{ergoptia.windows}/hotstrings/adapters/registry_notify.ahk');
	const run = plan(
		[
			{ head: 'd', conclusion: 'cancelled', jobs: {} },
			{ head: 'c', jobs: { '*': 'success', 'linux:core': 'failure' } },
			{ head: 'a', jobs: { '*': 'success' } }
		],
		{ d: DOCS, c: [...DOCS, source], a: [...DOCS, source] }
	);
	assert.deepEqual(Object.keys(run.lanes), ['windows', 'linux']);
	assert.deepEqual(run.lanes.linux.whole, ['core']);
});
// The workflow keeps that promise: dev runs one push at a time, and only the
// newest waiting one survives.
held(() => {
	const text = fs.readFileSync(path.join(ROOT, rel('github.workflows', 'ci.yml')), 'utf8');
	const { concurrency } = require('yaml').parse(text);
	assert.match(concurrency.group, /^ci-\$\{\{ github\.ref \}\}-.*'automatic'/);
	assert.match(concurrency['cancel-in-progress'], /github\.ref != 'refs\/heads\/dev'/);
});

// ==================================================
// ======= 4/ What the jobs receive =================
// ==================================================

// The scope a lot receives refuses a shape, a lot or a check it does not know.
held(() => {
	const scope = after('TODO.md').common;
	const read = (value) =>
		CommonScope.readScope(
			JSON.stringify(value),
			INVENTORY,
			CommonLots.lotsOf(DEV).map(({ feature }) => feature)
		);
	assert.deepEqual(read(scope), scope);
	assert.deepEqual(read(CommonScope.fullScope()), CommonScope.fullScope());
	assert.deepEqual(CommonScope.decisionOf(scope, 'shared-ui'), { run: false, checks: [] });
	assert.deepEqual(CommonScope.decisionOf(CommonScope.fullScope(), 'shared-ui'), {
		run: true,
		checks: null
	});
	const { menus: _menus, ...missing } = scope.lots;
	for (const bad of [
		{ ...scope, extra: 1 },
		{ mode: 'scoped', lots: missing },
		{ mode: 'scoped', lots: { ...scope.lots, menus: ['js-of-another-lot'] } },
		{ mode: 'full', lots: scope.lots }
	])
		assert.throws(() => read(bad));
	assert.match(CommonScope.summary(scope), /^scoped:[a-f0-9]{64}$/);
	// The lot whose receipt the verdict reads always runs.
	assert.ok(lotsRun(after('TODO.md')).includes(CommonScope.RECEIPT_FEATURE));
});
// A lane without its later stages ends green only on the persisted plan's word.
held(() => {
	const { create } = require('../ci/release/publication-plan.cjs');
	const env = {
		GITHUB_REPOSITORY: 'adrienm7/ergopti',
		GITHUB_SHA: sha('a'),
		GITHUB_RUN_ID: '9',
		GITHUB_RUN_ATTEMPT: '1',
		GITHUB_EVENT_NAME: 'push',
		GITHUB_REF: DEV,
		CI_PLAN_RELEASE: 'false',
		CI_PLAN_CHANNEL: 'dev',
		CI_PLAN_LINUX_BUNDLE: 'bundle.tar.gz',
		CI_PLAN_LANE_WINDOWS: 'false',
		CI_PLAN_LANE_MACOS: 'false',
		CI_PLAN_LANE_LINUX: 'true',
		CI_PLAN_TAIL_WINDOWS: 'false',
		CI_PLAN_TAIL_MACOS: 'false',
		CI_PLAN_TAIL_LINUX: 'false',
		CI_PLAN_UNIT_ROWS_WINDOWS: 'full',
		CI_PLAN_UNIT_ROWS_MACOS: 'full',
		CI_PLAN_UNIT_ROWS_LINUX: 'scoped:core',
		CI_PLAN_COMMON_CHECKS: 'full',
		CI_PLAN_COMMON_SITE: 'true'
	};
	const needs = (result) => ({ ...env, NEEDS: JSON.stringify({ 'test-linux': { result } }) });
	const record = create(env);
	assert.match(UnitVerdict.verdict('linux', record, needs('success')), /scoped:core/);
	for (const result of ['failure', 'cancelled', 'skipped'])
		assert.throws(() => UnitVerdict.verdict('linux', record, needs(result)));
	// A lane the plan leaves out, or whose later stages it runs, has no such end.
	assert.throws(() => UnitVerdict.verdict('macos', record, needs('success')));
	const complete = create({ ...env, CI_PLAN_TAIL_LINUX: 'true' });
	assert.throws(() => UnitVerdict.verdict('linux', complete, needs('success')));
	// main and a publishing run leave nothing out and carry nothing.
	for (const key of ['CI_PLAN_TAIL_LINUX', 'CI_PLAN_CARRIED_REDS', 'CI_PLAN_COMMON_CHECKS']) {
		const main = {
			...env,
			GITHUB_REF: 'refs/heads/main',
			CI_PLAN_UNIT_ROWS_LINUX: 'full',
			...Object.fromEntries(
				['WINDOWS', 'MACOS', 'LINUX'].flatMap((lane) => [
					['CI_PLAN_LANE_' + lane, 'true'],
					['CI_PLAN_TAIL_' + lane, 'true']
				])
			)
		};
		create(main);
		const changed = {
			CI_PLAN_TAIL_LINUX: 'false',
			CI_PLAN_CARRIED_REDS: 'x',
			CI_PLAN_COMMON_CHECKS: 'scoped:' + 'a'.repeat(64)
		};
		assert.throws(() => create({ ...main, [key]: changed[key] }), key);
	}
});
// A malformed listing or repository name stops the plan.
held(() => {
	const io = { readApi: () => ({}), descends: () => true };
	assert.throws(() => Ledger.readLedger('../foreign', PARTS, io));
	assert.throws(() => Ledger.readLedger('adrienm7/ergopti', PARTS, io));
	assert.throws(() =>
		Ledger.readLedger('adrienm7/ergopti', PARTS, {
			...io,
			readApi: () => ({ workflow_runs: [{ id: 1, head_sha: 'HEAD' }] })
		})
	);
});

console.log(`CI part plan: ${checks} checks passed.`);
