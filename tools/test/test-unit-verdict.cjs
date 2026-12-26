// tools/test/test-unit-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Unit Stage Verdict Tests
 * DESCRIPTION:
 * A native lane whose later stages the plan left out ends green only when the
 * persisted plan of this run and source says so and the Unit stage passed.
 * Each lane is asked for its own Unit job; every other case is refused, and
 * the command the workflow runs ends red with the reason.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const { create } = require('../ci/release/publication-plan.cjs');
const { verdict } = require('../ci/verdicts/unit-verdict.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const CLI = path.join(__dirname, '..', 'ci', 'verdicts/unit-verdict.cjs');
const JOBS = { windows: 'test-ahk', macos: 'test-hs', linux: 'test-linux' };
const base = {
	GITHUB_REPOSITORY: 'owner/repository',
	GITHUB_SHA: 'a'.repeat(40),
	GITHUB_RUN_ID: '42',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/dev',
	CI_OS_SELECTION: 'all',
	CI_PLAN_RELEASE: 'false',
	CI_PLAN_CHANNEL: 'dev',
	CI_PLAN_LINUX_BUNDLE: 'bundle.tar.gz',
	CI_PLAN_COMMON_CHECKS: 'full',
	CI_PLAN_COMMON_SITE: 'true'
};
for (const lane of Object.keys(JOBS)) {
	const suffix = lane.toUpperCase();
	base[`CI_PLAN_LANE_${suffix}`] = 'true';
	base[`CI_PLAN_UNIT_ROWS_${suffix}`] = 'full';
	base[`CI_PLAN_TAIL_${suffix}`] = 'false';
}
const record = create(base);
const needs = (lane, result = 'success') => JSON.stringify({ [JOBS[lane]]: { result } });
const env = (lane, changes = {}) => ({
	GITHUB_SHA: base.GITHUB_SHA,
	GITHUB_RUN_ID: base.GITHUB_RUN_ID,
	NEEDS: needs(lane),
	...changes
});

for (const lane of Object.keys(JOBS))
	assert.equal(
		verdict(lane, record, env(lane)),
		'Unit rows passed (full); no change since the last proof reaches the later stages.'
	);

// The log names the rows the lane ran, its own and not another lane's.
const scoped = create({
	...base,
	CI_PLAN_UNIT_ROWS_WINDOWS: 'scoped:meta',
	CI_PLAN_UNIT_ROWS_LINUX: 'scoped:'
});
assert.match(verdict('windows', scoped, env('windows')), /passed \(scoped:meta\);/);
assert.match(verdict('macos', scoped, env('macos')), /passed \(full\);/);
assert.match(verdict('linux', scoped, env('linux')), /passed \(scoped:\);/);

// Only the three native lanes exist; a name every object carries is none of them.
for (const lane of ['', 'core', 'toString', undefined])
	assert.throws(() => verdict(lane, record, env('linux')), /Unknown lane: /, String(lane));

assert.throws(() => verdict('linux', {}, env('linux')), /Publication plan shape changed/);
assert.throws(
	() => verdict('linux', record, env('linux', { GITHUB_SHA: 'b'.repeat(40) })),
	/belongs to another source/
);
assert.throws(
	() => verdict('linux', record, env('linux', { GITHUB_RUN_ID: '43' })),
	/belongs to another run/
);

// The plan itself must have run the lane and left its later stages out.
const leftOut = create({
	...base,
	CI_PLAN_LANE_LINUX: 'false',
	CI_PLAN_TAIL_LINUX: 'false'
});
assert.throws(() => verdict('linux', leftOut, env('linux')), /does not run this lane/);
const whole = create({ ...base, CI_PLAN_TAIL_LINUX: 'true' });
assert.throws(() => verdict('linux', whole, env('linux')), /runs the later stages/);

// The Unit stage of this lane alone, and only a success.
for (const [given, reason] of [
	[{}, /needs the Unit stage alone/],
	[{ 'test-hs': { result: 'success' } }, /needs the Unit stage alone/],
	[
		{ 'test-linux': { result: 'success' }, 'e2e-linux': { result: 'success' } },
		/needs the Unit stage alone/
	],
	[{ 'test-linux': { result: 'failure' } }, /did not succeed/],
	[{ 'test-linux': { result: 'skipped' } }, /did not succeed/],
	[{ 'test-linux': { result: 'cancelled' } }, /did not succeed/],
	[{ 'test-linux': {} }, /did not succeed/]
])
	assert.throws(
		() => verdict('linux', record, env('linux', { NEEDS: JSON.stringify(given) })),
		reason,
		JSON.stringify(given)
	);
assert.throws(() => verdict('linux', record, env('linux', { NEEDS: undefined })), /JSON/);

// The command of the workflow.
const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'unit-verdict-'));
try {
	const plan = path.join(folder, 'plan.json');
	fs.writeFileSync(plan, JSON.stringify(record) + '\n');
	const run = (args, changes) =>
		spawnSync(process.execPath, [CLI, ...args], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: { ...process.env, ...env('macos', changes) }
		});
	const passed = run(['macos', plan]);
	assert.equal(passed.status, 0, passed.stderr);
	assert.match(passed.stdout, /^Unit rows passed \(full\)/);
	assert.equal(passed.stderr, '');

	const red = run(['macos', plan], { NEEDS: needs('macos', 'failure') });
	assert.equal(red.status, 1);
	assert.match(red.stderr, /The Unit stage did not succeed\./);
	assert.equal(red.stdout, '');

	for (const args of [[], ['macos'], ['macos', plan, 'extra']]) {
		const refused = run(args);
		assert.equal(refused.status, 1, args.join(' '));
		assert.equal(refused.stderr, 'Usage: unit-verdict.cjs <lane> <plan.json>\n');
		assert.equal(refused.stdout, '');
	}
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}

console.log('Unit stage verdict: passed.');
