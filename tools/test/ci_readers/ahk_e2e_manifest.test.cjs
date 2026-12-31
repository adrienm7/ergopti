// tools/test/ci_readers/ahk_e2e_manifest.test.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey End-To-End Manifest Tests
 * DESCRIPTION:
 * validate-ahk-e2e-manifest.cjs wants every vector of the hotstring corpus played twice, in
 * the engine alone and in a real Edit control, and every test the native plan announced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { abs } = require('../../lib/repo-paths.cjs');
const E2e = require('../validate-ahk-e2e-manifest.cjs');
const { vectors } = require(abs('ergoptia.shared', 'tests/corpus/hotstrings/matcher.cases.json'));

const VECTORS = [{ id: 'a' }, { id: 'b' }];
const TIERS = ['pure', 'native-edit'];
const DRY = '# dry-run - skipping execution.';
const namesOf = (list) =>
	TIERS.flatMap((tier) => [
		...list.map(({ id }) => `e2e[${tier}] ${id}`),
		`e2e[${tier}] supplementary trigger and completion preserve native edits (unicode-erase)`
	]);
const NAMES = namesOf(VECTORS);
/** A transcript of green tests, but for the statuses given by name. */
function tap(names, statuses = {}, timed = true) {
	const status = (name) => statuses[name] ?? 'ok';
	const failed = names.filter((name) => status(name) !== 'ok').length;
	return [
		`1..${names.length}`,
		...names.flatMap((name, at) => [
			`RUNNING ${at + 1}/${names.length} - ${name}`,
			`${status(name)} ${at + 1} - ${name}`,
			...(timed ? [`# duration_ms ${at + 1} 1.5`] : [])
		]),
		`# ${names.length - failed} passed, ${failed} failed.`
	].join('\n');
}
const plan = (names) => names.map((name) => `group\tfile.ahk\t${name}`).join('\r\n');
const discovered = (names) => `1..${names.length}\n${DRY}\n`;

test('both tiers of every vector are played, once and green', () => {
	const judge = (names, statuses, list = VECTORS) =>
		E2e.validateAhkE2eManifest(tap(names, statuses), list);
	const whole = judge(NAMES);
	assert.deepEqual([whole.complete, whole.errors, whole.executed_count], [true, [], 6]);
	const missing = (name) => [`Expected exactly one successful ${name}.`];
	for (const name of ['e2e[pure] a', 'e2e[native-edit] b'])
		assert.deepEqual(judge(NAMES.filter((each) => each !== name)).errors, missing(name));
	const twice = judge([...NAMES, 'e2e[pure] a']);
	assert.deepEqual([twice.complete, twice.errors], [false, missing('e2e[pure] a')]);
	assert.deepEqual(judge(NAMES, { 'e2e[pure] b': 'not ok' }).errors, [
		...missing('e2e[pure] b'),
		'The E2E runner contains failed terminal results.'
	]);
	assert.deepEqual(judge([...NAMES, 'other'], { other: 'not ok' }).errors, [
		'The E2E runner contains failed terminal results.'
	]);
});

test('a corpus that is empty, or whose names repeat, proves nothing', () => {
	const errors = (list) => E2e.validateAhkE2eManifest(tap(NAMES), list).errors;
	for (const list of [[], null, 'ab'])
		assert.deepEqual(errors(list), ['The canonical hotstring corpus must contain vectors.']);
	for (const bad of [{ id: 'a' }, { id: ' ' }, { id: 7 }, {}, null])
		assert.deepEqual(errors([...VECTORS, bad]), [
			'The canonical hotstring corpus must contain unique nonempty IDs.'
		]);
	assert.ok(
		E2e.validateAhkE2eManifest('', []).errors.includes('The E2E runner executed no tests.')
	);
	assert.equal(E2e.validateAhkE2eManifest(tap(namesOf(vectors))).complete, true);
	assert.equal(E2e.validateAhkE2eManifest(tap(NAMES)).complete, false);
});

test('the native discovery announces every mandatory test and runs none', () => {
	const judge = (names, output = discovered(names), list = VECTORS) =>
		E2e.validateAhkE2eDiscovery(plan(names), output, list);
	const extra = [...NAMES, 'another test'];
	assert.deepEqual(judge(extra), {
		complete: true,
		expected_count: 7,
		names: extra,
		errors: []
	});
	assert.deepEqual(judge(NAMES, `\uFEFF1..6\r\n${DRY}\r\n`).errors, []);
	for (const name of NAMES)
		assert.deepEqual(judge(NAMES.filter((each) => each !== name)).errors, [
			`Native discovery omitted ${name}.`
		]);
	assert.deepEqual(judge([...NAMES, 'E2E[PURE] A']).errors, [
		'The native plan contains duplicate test names.'
	]);
	const disagrees = ['Native discovery TAP and exported plan disagree.'];
	for (const output of [`1..5\n${DRY}`, DRY, `1..6\n1..6\n${DRY}`])
		assert.deepEqual(judge(NAMES, output).errors, disagrees);
	const unconfirmed = ['Native discovery did not confirm dry-run admission.'];
	for (const output of ['1..6', `1..6\n${DRY}\n${DRY}`, `1..6\n ${DRY}`])
		assert.deepEqual(judge(NAMES, output).errors, unconfirmed);
	const whole = discovered(NAMES);
	for (const line of [
		'RUNNING 1/6 - a',
		'ok 1 - a',
		'not ok 1 - a',
		'# duration_ms 1 2',
		'# 0 passed, 0 failed.'
	])
		assert.deepEqual(judge(NAMES, `${whole}${line}\n`).errors, [
			'Native discovery contains execution results.'
		]);
	for (const line of ['a SKIP', 'deferred here', '# excluded 3 tests'])
		assert.deepEqual(judge(NAMES, `${whole}${line}\n`).errors, [
			'Native discovery excluded tests.'
		]);
	assert.deepEqual(judge(NAMES, `${whole}skipped, not # excluded\n`).errors, []);
	const broken = E2e.validateAhkE2eDiscovery('no tabs here', discovered([]), []);
	assert.deepEqual([broken.complete, broken.expected_count, broken.names], [false, 0, []]);
	assert.match(broken.errors[0], /malformed native discovery row/);
	assert.equal(
		E2e.validateAhkE2eDiscovery(plan(namesOf(vectors)), discovered(namesOf(vectors))).complete,
		true
	);
	assert.equal(E2e.validateAhkE2eDiscovery(plan(NAMES), discovered(NAMES)).complete, false);
});

test('the run plays what the discovery announced, in its order and timed', () => {
	const names = [...NAMES, 'another test'];
	const discovery = { names, expected_count: names.length, errors: [] };
	const judge = (output, given = discovery) =>
		E2e.validateAhkE2ePlanExecution(output, given, VECTORS);
	const whole = judge(tap(names));
	assert.deepEqual(
		[whole.complete, whole.errors, whole.expected_count, whole.passed],
		[true, [], 7, 7]
	);
	assert.equal(judge(tap(NAMES)).complete, false);
	assert.equal(judge(tap([...names].reverse())).complete, false);
	assert.equal(judge(tap(names, {}, false)).complete, false);
	assert.deepEqual(judge(tap(names), { ...discovery, errors: ['before'] }).errors, ['before']);
	const skipped = 'Native E2E execution skipped tests.';
	for (const line of ['a SKIP', 'DEFERRED', '# excluded 3'])
		assert.deepEqual(judge(`${tap(names)}\n${line}\n`).errors, [skipped]);
	assert.ok(judge(`${tap(names)}\n${DRY}\n`).errors.includes(skipped));
	const red = judge(tap(names, { 'e2e[pure] a': 'not ok' }));
	assert.ok(red.errors.includes('Expected exactly one successful e2e[pure] a.'));
	const real = [...namesOf(vectors)];
	const all = { names: real, expected_count: real.length, errors: [] };
	assert.equal(E2e.validateAhkE2ePlanExecution(tap(real), all).complete, true);
});

test('the command reads the run, the plan or both, and refuses any other use', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-e2e-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const names = namesOf(vectors);
	for (const [name, text] of Object.entries({
		run: tap(names),
		cut: tap(names).split('\n').slice(0, -4).join('\n'),
		plan: plan(names),
		short: plan(names.slice(1)),
		discovery: discovered(names)
	}))
		fs.writeFileSync(path.join(folder, name), text);
	const run = (...args) => {
		const { status, stdout, stderr } = spawnSync(
			process.execPath,
			[path.join(__dirname, '..', 'validate-ahk-e2e-manifest.cjs'), ...args],
			{ encoding: 'utf8', cwd: folder }
		);
		return { status, stdout, stderr };
	};
	const played = `AHK E2E corpus and native Edit coverage complete: ${names.length} results.\n`;
	const announced = ['--plan', 'plan', '--discovery', 'discovery'];
	assert.deepEqual(run('--input', 'run'), { status: 0, stdout: played, stderr: '' });
	assert.deepEqual(run('--input', 'run', ...announced), { status: 0, stdout: played, stderr: '' });
	assert.deepEqual(run(...announced, '--json', 'out.json'), {
		status: 0,
		stdout: `AHK E2E native discovery complete: ${names.length} names.\n`,
		stderr: ''
	});
	assert.equal(
		fs.readFileSync(path.join(folder, 'out.json'), 'utf8'),
		`${JSON.stringify(E2e.validateAhkE2eDiscovery(plan(names), discovered(names)), null, 2)}\n`
	);
	for (const args of [
		['--input', 'cut'],
		['--input', 'run', '--plan', 'short', '--discovery', 'discovery'],
		['--plan', 'short', '--discovery', 'discovery']
	]) {
		const refused = run(...args);
		assert.deepEqual([refused.status, refused.stdout], [1, '']);
		assert.notEqual(refused.stderr, '');
	}
	const usage = 'Expected unique --input/--plan/--discovery/--json file arguments.\n';
	for (const args of [
		['--other', 'run'],
		['--input'],
		['--input', 'run', '--input', 'run'],
		['--input', '--json'],
		['run', '--input']
	])
		assert.deepEqual(run(...args), { status: 1, stdout: '', stderr: usage });
	const together = 'A native plan and discovery receipt must be supplied together.\n';
	for (const args of [
		[],
		['--json', 'x'],
		['--input', 'run', '--plan', 'plan'],
		['--input', 'run', '--discovery', 'discovery'],
		['--plan', 'plan'],
		['--discovery', 'discovery']
	])
		assert.deepEqual(run(...args), { status: 1, stdout: '', stderr: together });
	assert.match(run('--input', 'absent').stderr, /^ENOENT/);
});
