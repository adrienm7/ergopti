// tools/test/ci_readers/false_greens_output.test.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Output Tests
 * DESCRIPTION:
 * What find-false-greens.cjs prints is what a reader repairs from: each pattern, its count, its
 * limit and, when it is over, every occurrence. Each pattern is looked for in the trees that
 * can hold it, and the real command leaves with the verdict.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const test = require('node:test');
const Finder = require('../find-false-greens.cjs');
const { COUNTS, run } = require('./support/false_greens_run.cjs');
const { appPath } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const LABELS = {
	tautology: 'Assertion that cannot fail (Assert(true) / assert_true(true))',
	'vacuous-absence': 'Absence assertion on a _DriverFuncBodyOrEmpty() that may be empty',
	'dead-test': 'Test body that asserts nothing, or a Test() never registered',
	'pcall-only': 'Assertion on a pcall status — proves "did not crash", nothing else',
	'corpus-skip': 'Early return when a corpus could not be loaded — a missing contract passes',
	'unfloored-scan': 'Source-scan loop that never asserts it matched anything',
	'message-witness': 'Caught error message as the only throw witness — Error("") reads as no throw',
	'bare-try': 'Assertion inside a try with no catch or finally — AHK swallows its failure',
	'pcall-swallow': 'Assertion inside a pcall whose status is dropped — Lua swallows its failure'
};
const HAND = [
	'  Not detectable here — hunt these by hand (see the false-green-tests skill):',
	'   - a harness that stubs the very function the test claims to verify',
	'   - a source-grep pinning the current SPELLING of the code, not the invariant',
	''
];
const limits = (changed) => JSON.stringify({ ...COUNTS, ...changed });
const TITLE = 'find-false-greens: tests that cannot fail';
const count = (n) => String(n).padStart(4);

/** The lines of one pattern: its count, its label, its occurrences, then a blank one. */
const pattern = (state, found, name, limit, ...listed) => [
	`  ${state.padEnd(6)} ${count(found)}  ${name.padEnd(16)} baseline ${limit}`,
	`         ${LABELS[name]}`,
	...listed,
	''
];

test('every pattern is printed with its count, its limit and its meaning', () => {
	const { output } = run();
	assert.deepEqual(output.split('\n'), [
		TITLE,
		'',
		...Object.keys(LABELS).flatMap((name) => pattern('ok', 0, name, 0)),
		...HAND,
		'find-false-greens: within baseline (0 vs 0).'
	]);
});

test('a pattern over its limit prints all it found, and how to go on', () => {
	const macos = 'assert_true(true)\n  assert_false(false) -- why\n';
	const { output, status } = run({
		args: ['--pattern=tautology'],
		macos,
		baseline: limits({ tautology: 1 })
	});
	assert.equal(status, 1);
	const lines = output.split('\n');
	const places = lines.splice(4, 2);
	assert.deepEqual(
		places.map((line) => /^ {11}\S*\/macos\/test_a\.lua:(\d)$/.exec(line)?.[1]),
		['1', '2']
	);
	assert.deepEqual(lines, [
		TITLE,
		'',
		...pattern('OVER', 2, 'tautology', 1),
		...HAND,
		'find-false-greens: 1 new occurrence(s) above baseline — the ratchet only turns down.',
		'Make the test able to fail (skill false-green-tests); --update-baseline refuses a higher count.'
	]);
});

test('a pattern below its limit hides nothing of one above its own', () => {
	const baseline = limits({ 'bare-try': 5 });
	assert.equal(run({ macos: 'assert_true(true)\n', baseline }).status, 1);
});

test('a pattern at its limit is within it, and one below it is to be locked in', () => {
	const macos = 'assert_true(true)\n';
	const equal = run({ macos, baseline: limits({ tautology: 1 }) });
	assert.equal(equal.status, 0);
	assert.ok(equal.output.includes([...pattern('ok', 1, 'tautology', 1), ''].join('\n')));
	assert.ok(equal.output.endsWith('\nfind-false-greens: within baseline (1 vs 1).'));
	assert.ok(
		run({ macos, baseline: limits({ tautology: 1, 'bare-try': 2 }) }).output.endsWith(
			'\nfind-false-greens: within baseline (1 vs 3).\n' +
				'Some patterns dropped — re-run with --update-baseline to lock the improvement in.'
		)
	);
});

test('--list prints what is within the limit too, with its line cut to 120 characters', () => {
	const long = `assert_true(true, "${'a'.repeat(130)}")`;
	const { output } = run({
		args: ['--list', '--pattern=tautology'],
		linux: long,
		baseline: limits({ tautology: 1 })
	});
	const [place, text] = output.split('\n').slice(4, 6);
	assert.match(place, /^ {11}\S*\/linux\/test_a\.lua:1$/);
	assert.equal(text, `               ${long.slice(0, 120)}`);
});

test('an occurrence says what is wrong with it', () => {
	const { output } = run({ args: ['--pattern=dead-test'], macos: 'it("a", function() end)\n' });
	assert.match(output, /\/macos\/test_a\.lua:1 {2}— empty test body$/m);
});

test('the written baseline is said, with its counts', () => {
	const { output } = run({
		args: ['--update-baseline'],
		macos: 'assert_true(true)\n',
		baseline: limits({ tautology: 2 })
	});
	const written = JSON.stringify({ ...COUNTS, tautology: 1 }, null, '\t');
	assert.equal(
		output,
		`find-false-greens: baseline written to ${repoPaths.rel('tools.test')}/false-greens-baseline.json\n${written}`
	);
});

test('each pattern is looked for in the trees that can hold it', () => {
	const windows = [
		'AssertTrue(true)',
		'Hollow() {',
		'	X := 1',
		'}',
		'Test("a", Hollow)',
		'Absent() {',
		'	Body := _DriverFuncBodyOrEmpty("F")',
		'	Assert(InStr(Body, "x") = 0)',
		'}',
		'Skipped() {',
		'	Corpus := LoadCorpus()',
		'	if !Corpus {',
		'		return',
		'	}',
		'}',
		'Scanned() {',
		'	while (At := RegExMatch(Text, "x", &Hit, At)) {',
		'		Assert(Hit)',
		'	}',
		'}',
		'Caught() {',
		'	try F()',
		'	catch as E',
		'		Message := E.Message',
		'	AssertEqual("", Message)',
		'}',
		'Swallowed() {',
		'	try Assert(X)',
		'}'
	].join('\n');
	const lua = [
		'assert_true(true)',
		'it("a", function() end)',
		'local corpus = load_corpus()',
		'if not corpus then return end',
		'it("b", function()',
		'  for word in text:gmatch("x") do assert_eq(word, 1) end',
		'end)',
		'assert_true(pcall(f))',
		'pcall(function() assert_true(x) end)'
	].join('\n');
	const many = JSON.stringify(Object.fromEntries(Object.keys(COUNTS).map((name) => [name, 9])));
	const written = (trees) =>
		JSON.parse(run({ args: ['--update-baseline'], baseline: many, ...trees }).written);
	const shared = { tautology: 1, 'dead-test': 1, 'corpus-skip': 1, 'unfloored-scan': 1 };
	assert.deepEqual(written({ windows }), {
		...COUNTS,
		...shared,
		'vacuous-absence': 1,
		'message-witness': 1,
		'bare-try': 1
	});
	for (const tree of ['macos', 'linux'])
		assert.deepEqual(written({ [tree]: lua }), {
			...COUNTS,
			...shared,
			'pcall-only': 1,
			'pcall-swallow': 1
		});
});

test('the three trees are the tests of the drivers', () => {
	assert.deepEqual(
		Finder.TREES,
		[
			['windows', '.ahk'],
			['macos', '.lua'],
			['linux', '.lua']
		].map(([name, ext]) => ({ name, dir: appPath(name, 'tests'), ext }))
	);
});

test('the command itself reads its arguments, and leaves with the verdict', () => {
	const script = path.join(__dirname, '../find-false-greens.cjs');
	const { status, stderr } = spawnSync(process.execPath, [script, '--lists'], { encoding: 'utf8' });
	assert.equal(status, 1);
	assert.match(stderr, /Error: unknown argument --lists\n/);
});
