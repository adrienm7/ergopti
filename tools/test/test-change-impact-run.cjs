// tools/test/test-change-impact-run.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Run Outputs Tests
 * DESCRIPTION:
 * The planner's outputs are what every later job of a CI run reads. These give
 * it a complete run and pull requests over modelled repositories and compare
 * each output, the annotations and the run summary.
 *
 * ROOT CAUSE ENCODED:
 * The outputs were only read in part, so a missing or renamed one, a wrong
 * reason or an unbounded list of red jobs passed every test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Impact = require('../ci/scope/change-impact.cjs');
const { carriedNames } = require('../ci/scope/change-impact.cjs');
const UnitScope = require('../ci/scope/unit-scope.cjs');
const CommonScope = require('../ci/scope/common-scope.cjs');
const { rel } = require('#paths');
const { sharedRel } = require('../lib/paths.cjs');
const { APP_ROOT: APP } = require('./lib/change-features.cjs');

const BASE = 'b'.repeat(40);
const LANES = ['windows', 'macos', 'linux'];
const TITLES = { windows: 'Windows', macos: 'macOS', linux: 'Linux' };

const selected = (on = LANES) =>
	Object.fromEntries(
		LANES.map((lane) => ['CI_LANE_' + lane.toUpperCase(), String(on.includes(lane))])
	);

/** A repository whose changes since any base are `files`; null: no common history. */
function repository(files, asked = []) {
	const none = () => new Set();
	return {
		changedSince: (base) => (asked.push(base), files),
		repositoryPorts: () => ({
			domains: ['hotstrings'],
			closure: { windows: none(), macos: none(), linux: none() },
			named: () => false,
			siteClosure: none(),
			siteRead: () => false
		}),
		unitScope: (lane) => ({
			mode: UnitScope.SCOPED,
			reason: 'planted tests',
			rows: [UnitScope.allRows(lane)[0]],
			files: ['z', 'a'].map(
				(name) => (lane === 'windows' ? '' : 'tests/') + 'meta/' + name + '.' + lane
			)
		}),
		commonChecks: () => new Set()
	};
}

const noApi = () => assert.fail('the API must not be read');
function run(env, repo, readApi = noApi) {
	const written = { output: [], summary: [], log: [] };
	const port = (name) => (text) => written[name].push(text);
	const lanes = Impact.main(
		{ ...selected(), GITHUB_REPOSITORY: 'owner/name', ...env },
		{
			output: port('output'),
			summary: port('summary'),
			log: port('log'),
			readApi,
			repo
		}
	);
	assert.ok(written.output.every((line) => line.endsWith('\n')));
	const outputs = written.output.map((line) => {
		const cut = line.indexOf('=');
		return [line.slice(0, cut), line.slice(cut + 1, -1)];
	});
	return {
		lanes,
		names: outputs.map(([name]) => name),
		out: Object.fromEntries(outputs),
		...written
	};
}

const NAMES = [
	...LANES.map((lane) => 'lane_' + lane),
	...LANES.flatMap((lane) => ['tail_', 'unit_scope_', 'unit_rows_'].map((part) => part + lane)),
	'complete',
	'android',
	'ios',
	'common_site',
	'common_scope',
	'common_checks',
	'carried_reds',
	'site_source_run',
	'site_source_sha'
];

function refusals() {
	const push = { CI_EVENT: 'push', CI_REF: 'refs/heads/main', CI_RELEASE: 'false' };
	for (const lane of LANES) {
		for (const value of [undefined, '', 'yes']) {
			const env = { ...push, ['CI_LANE_' + lane.toUpperCase()]: value };
			assert.throws(() => run(env, repository([])), {
				message: `Invalid selected lane for ${lane}: ${value}`
			});
		}
	}
	const pull = { CI_EVENT: 'pull_request', CI_REF: 'refs/pull/1/merge', CI_RELEASE: 'false' };
	for (const base of [undefined, '', 'main']) {
		assert.throws(() => run({ ...pull, CI_PR_BASE: base }, repository([])), {
			message: 'Invalid pull request base.'
		});
	}
}

function complete() {
	const repo = repository([]);
	repo.changedSince = () => assert.fail('a complete run compares nothing');
	const reason = 'only a dev push or a pull request narrows the lanes';
	const result = run(
		{
			...selected(['windows', 'linux']),
			CI_EVENT: 'push',
			CI_REF: 'refs/heads/main',
			CI_RELEASE: 'false'
		},
		repo
	);
	assert.deepEqual(result.names, NAMES);
	assert.deepEqual(result.lanes, { windows: true, macos: false, linux: true });
	for (const lane of LANES) {
		const runs = String(lane !== 'macos');
		assert.equal(result.out['lane_' + lane], runs);
		assert.equal(result.out['tail_' + lane], runs);
		assert.deepEqual(JSON.parse(result.out['unit_scope_' + lane]), {
			mode: 'full',
			rows: UnitScope.everyRow(lane),
			whole: [],
			files: []
		});
		assert.equal(result.out['unit_rows_' + lane], 'full');
	}
	assert.equal(result.out.complete, 'true');
	assert.equal(result.out.common_site, 'true');
	assert.deepEqual(JSON.parse(result.out.common_scope), CommonScope.fullScope());
	assert.equal(result.out.common_checks, 'full');
	assert.equal(result.out.carried_reds, '');
	assert.equal(result.out.site_source_run, '');
	assert.equal(result.out.site_source_sha, '');
	assert.deepEqual(result.log, [
		`Windows lane runs: ${reason}.`,
		'macOS lane skipped: not selected.',
		`Linux lane runs: ${reason}.`,
		`Android app runs: ${reason}.`,
		`iOS keyboard runs: ${reason}.`,
		`Common site chain runs: ${reason}.`
	]);
	assert.equal(result.summary.length, 1);
	assert.match(result.summary[0], new RegExp('Scope: complete \\(' + reason + '\\)\\.'));
	assert.match(result.summary[0], new RegExp('\\| Common checks \\| every lot \\| every lot: '));
}

const PHONES = { android: 'Android app', ios: 'iOS keyboard' };
const PULL = {
	CI_EVENT: 'pull_request',
	CI_REF: 'refs/pull/1/merge',
	CI_RELEASE: 'false',
	CI_PR_BASE: BASE
};

function nothingChanged() {
	const asked = [];
	const result = run(PULL, repository([], asked));
	assert.deepEqual(asked, [BASE], 'the changes since one proof are read once');
	assert.deepEqual(result.lanes, { windows: false, macos: false, linux: false });
	assert.equal(result.out.complete, 'false');
	for (const lane of LANES) {
		assert.equal(result.out['lane_' + lane], 'false');
		assert.equal(result.out['tail_' + lane], 'false');
		assert.equal(result.out['unit_rows_' + lane], 'full');
	}
	for (const phone of Object.keys(PHONES)) {
		assert.equal(result.out[phone], 'false');
		assert.ok(result.log.includes(`${PHONES[phone]} skipped: no change since ${'b'.repeat(12)}.`));
	}
	assert.equal(result.out.common_site, 'false');
	// A pull request never deploys, so it names no run to reuse.
	assert.equal(result.out.site_source_run, '');
	assert.equal(result.out.site_source_sha, '');
	const reason = 'no change since ' + 'b'.repeat(12);
	assert.equal(
		result.log.at(-1),
		`Common site chain skipped: ${reason}; the deployment reuses the site that run tested.`
	);
}

function oneLaneChanged() {
	const file = `${APP}/linux/hotstrings/a.lua`;
	const result = run(PULL, repository([file]));
	assert.deepEqual(result.lanes, { windows: false, macos: false, linux: true });
	const first = UnitScope.allRows('linux')[0];
	assert.equal(result.out.unit_rows_linux, 'scoped:' + first);
	assert.deepEqual(JSON.parse(result.out.unit_scope_linux), {
		mode: 'scoped',
		rows: [first],
		whole: [],
		files: ['tests/meta/a.linux', 'tests/meta/z.linux']
	});
	assert.equal(result.out.common_site, 'false');
	assert.match(result.summary[0], /Features touched: hotstrings\./);
	assert.match(result.log.at(-1), /^Common site chain skipped: 1 file\(s\) since b{12}|reaches/);
}

/** A phone keyboard runs for the files that reach it alone, and names the first. */
function onePhoneChanged() {
	const since = '1 file(s) since ' + 'b'.repeat(12);
	for (const [phone, other, tree] of [
		['android', 'ios', rel('ergoptia.android')],
		['ios', 'android', rel('ergoptia.ios')]
	]) {
		const file = tree + '/src/a.txt';
		const result = run(PULL, repository([file]));
		assert.deepEqual([result.out[phone], result.out[other]], ['true', 'false']);
		const said = (name) => result.log.find((line) => line.startsWith(PHONES[name]));
		assert.equal(said(phone), `${PHONES[phone]} runs: ${file} — ${since}.`);
		assert.equal(said(other), `${PHONES[other]} skipped: ${since}.`);
		assert.deepEqual(result.lanes, { windows: false, macos: false, linux: false });
	}
}

/** A phone job red on an older run runs again, and the run names it. */
function aRedPhoneRunsAgain() {
	const jobs = [
		{ name: 'Android', conclusion: 'failure' },
		{ name: 'iOS', conclusion: 'success' }
	];
	const head = { id: 1, head_sha: BASE, conclusion: 'failure', event: 'push' };
	const readApi = (endpoint) =>
		/\/jobs\?/.test(endpoint)
			? { total_count: 2, jobs: endpoint.endsWith('&page=1') ? jobs : [] }
			: { workflow_runs: [head] };
	const push = { CI_EVENT: 'push', CI_REF: 'refs/heads/dev', CI_RELEASE: 'false' };
	const result = run(push, repository([]), readApi);
	assert.deepEqual([result.out.android, result.out.ios], ['true', 'false']);
	assert.equal(result.out.carried_reds, 'Android');
	assert.ok(result.log.some((line) => /^Android app runs: red since run 1 \(Android: /.test(line)));
}

/** A lane the manual choice left out stays out whatever changed. */
function unselected() {
	const result = run(
		{ ...PULL, ...selected(['macos']) },
		repository([sharedRel() + '/core/a.lua', 'new-root-file'])
	);
	assert.deepEqual(result.lanes, { windows: false, macos: true, linux: false });
	for (const lane of ['windows', 'linux']) {
		assert.equal(result.out['lane_' + lane], 'false');
		assert.equal(result.out['tail_' + lane], 'false');
		assert.ok(result.log.includes(`${TITLES[lane]} lane skipped: not selected.`));
	}
	assert.equal(result.out.common_site, 'true');
}

function redNames() {
	const names = (reds) => carriedNames(reds);
	assert.equal(names([]), '');
	assert.equal(names(['a', 'b']), 'a, b');
	const exact = ['x'.repeat(3000), 'y'.repeat(498)];
	assert.equal(names(exact), exact.join(', '));
	assert.equal(names([...exact, 'z', 'w']), exact.join(', ') + ' and 2 more');
	assert.equal(names(['x'.repeat(3501), 'a']), ' and 2 more');
}

refusals();
complete();
nothingChanged();
oneLaneChanged();
onePhoneChanged();
aRedPhoneRunsAgain();
unselected();
redNames();
console.log('Change impact run outputs: passed.');
