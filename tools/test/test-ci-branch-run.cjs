// tools/test/test-ci-branch-run.cjs

/**
 * ==============================================================================
 * MODULE: Branch Run Tests
 * DESCRIPTION:
 * Holds what the manual run of a branch executes after each kind of change, on
 * the real repository, and what it says of the reds of dev: its own systems and
 * no other, and nothing that could pass for a proof of what it left out.
 *
 * ROOT CAUSE ENCODED:
 * A manual run took whole systems with every shared check, so a Linux change
 * waited for the site, the Macs and the phones, one branch after the other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { rel } = require('#paths');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { TREES_REL: APP } = require('../lib/paths.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const CommonScope = require('../ci/scope/common-scope.cjs');
const Ledger = require('../ci/verdicts/job-ledger.cjs');
const { DEV, PARTS, first, plan, sha } = require('./fixtures/planned-run.cjs');

let checks = 0;
const held = (action) => {
	action();
	checks++;
};

const BRANCH_RUN = {
	CI_EVENT: 'workflow_dispatch',
	CI_REF: 'refs/heads/work',
	CI_SCOPE: 'changed',
	CI_BASE_BRANCH: 'dev'
};
/** The plan of a branch that changes these files, while dev is green unless told otherwise. */
const branch = (files, { runs = [{ head: 'a', jobs: { '*': 'success' } }], ...more } = {}) =>
	plan(runs, { f: files }, { ...BRANCH_RUN, ...more });
/** Everything a run executes beside the lots of Common that every change runs. */
const reached = ({ lanes, site, values }) => [
	...Object.keys(lanes),
	...(site ? ['site'] : []),
	...['android', 'ios'].filter((phone) => values[phone] === 'true')
];
const sourceOf = (lane, extension) =>
	first(new RegExp('^' + APP + '/' + lane + '/hotstrings/.+\\.' + extension + '$'));

// Each everyday change runs its own systems, and no other.
for (const [file, expected] of [
	[sourceOf('linux', 'lua'), ['linux']],
	[sourceOf('windows', 'ahk'), ['windows']],
	[sourceOf('macos', 'lua'), ['macos']],
	[first(new RegExp('^' + APP + '/_shared/hotstrings/.+\\.lua$')), ['macos', 'linux']],
	[rel('site.routes', '+page.svelte'), ['site']],
	[first(new RegExp('^' + APP + '/android/.+\\.java$')), ['android']],
	['TODO.md', []]
])
	held(() => assert.deepEqual(reached(branch([file])), expected, file));
// A path nobody classified runs everything, and so does the shared infrastructure.
for (const file of ['unknown-root/x.txt', 'package-lock.json'])
	held(() => {
		const run = branch([file]);
		assert.deepEqual(Object.keys(run.lanes), Impact.LANES, file);
		assert.equal(run.site, true, file);
		assert.equal(run.common.mode, CommonScope.FULL, file);
	});
// The systems chosen by hand only narrow it further.
held(() => {
	const file = first(new RegExp('^' + APP + '/_shared/hotstrings/.+\\.lua$'));
	const run = branch([file], { CI_LANE_WINDOWS: 'false', CI_LANE_MACOS: 'false' });
	assert.deepEqual(reached(run), ['linux']);
	assert.match(run.summary, /\| macOS \| skipped \| not selected \|/);
	assert.deepEqual(reached(branch(['TODO.md'], { CI_LANE_MACOS: 'false' })), []);
});
// What dev has red is named, and neither run for it nor counted as proven by it.
held(() => {
	const e2e = ['Linux / E2E tests (Menus)', 'Linux / Build (Package)'];
	const runs = [
		{
			head: 'c',
			jobs: {
				'*': 'success',
				linux: 'failure',
				'macos:core': 'failure',
				extra: e2e.map((name) => ({ name, conclusion: 'failure' }))
			}
		}
	];
	const run = branch([sourceOf('linux', 'lua')], { runs });
	assert.deepEqual(reached(run), ['linux'], 'a red of macOS is not this branch to prove');
	assert.equal(run.values.carried_reds, '');
	const [here, left] = run.summary.split('Red on dev and left out here');
	for (const job of e2e) assert.ok(here.includes('- ' + job + ' — red on dev too (run 1'), job);
	assert.ok(left.includes('- macOS / Unit tests (core) — red on dev too (run 1'));
	// A docs branch runs none of them: dev's red changes nothing of what it reaches.
	assert.deepEqual(reached(branch(['TODO.md'], { runs })), []);
	// Without any proof of dev, the branch still runs its own changes and no more.
	assert.deepEqual(reached(branch(['TODO.md'], { runs: [] })), []);
});
// It names what it left out, and deploys nothing.
held(() => {
	const run = branch(['TODO.md']);
	assert.equal(run.values.complete, 'false');
	assert.equal(run.values.site_source_run, '');
	assert.match(run.summary, /Compared with `dev`, which this branch left at f{12}\./);
	assert.match(run.summary, /\| Common lots left out \| .*Shared ui/);
	assert.match(run.summary, /Left to the complete run of CI/);
});
// The complete scope, and any manual run of dev or main, leave nothing out.
for (const more of [{ CI_SCOPE: 'complete' }, { CI_REF: DEV }, { CI_REF: 'refs/heads/main' }])
	held(() => {
		const run = branch(['TODO.md'], more);
		assert.deepEqual(Object.keys(run.lanes), Impact.LANES);
		assert.equal(run.values.complete, 'true');
		assert.equal(run.common.mode, CommonScope.FULL);
	});
// A run that could compare nothing says so instead of ending green.
held(() => {
	assert.throws(() => branch(['TODO.md'], { CI_REF: 'refs/heads/x', CI_BASE_BRANCH: 'x' }), {
		message: 'A branch is not compared with itself: x'
	});
	assert.throws(() => branch(['TODO.md'], { CI_SCOPE: '' }), /Invalid manual CI scope/);
});
// The runs of other branches never prove a part of dev: the ledger reads dev alone.
held(() => {
	const asked = [];
	Ledger.readLedger('adrienm7/ergopti', PARTS, {
		readApi: (endpoint) => (asked.push(endpoint), { workflow_runs: [] }),
		descends: () => true
	});
	assert.deepEqual(asked.length, 1);
	assert.match(asked[0], /[?&]branch=dev&/);
});
// The choice the workflow offers: a branch keeps to its changes unless told otherwise.
held(() => {
	const text = fs.readFileSync(path.join(REPO_ROOT, rel('github.workflows', 'ci.yml')), 'utf8');
	const { scope, base } = require('yaml').parse(text).on.workflow_dispatch.inputs;
	assert.deepEqual([scope.type, scope.required, scope.default], ['choice', true, 'changed']);
	assert.deepEqual(scope.options, ['changed', 'complete']);
	assert.deepEqual([base.type, base.required, base.default], ['string', true, 'dev']);
});

console.log(`Branch run: ${checks} checks passed.`);
