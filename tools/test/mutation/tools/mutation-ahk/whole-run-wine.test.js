// tools/test/mutation/tools/mutation-ahk/whole-run-wine.test.js

/**
 * ==============================================================================
 * MODULE: A Whole Run Of The Windows Lane
 * DESCRIPTION:
 * The command judges the mutants of a small driver under Wine, from its coverage to
 * its report: values set once, code that loads, code only a child script runs, and
 * the tests that cannot judge.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { inFolder, writeFiles } from './lib/suite.js';
import { DRIVER, judge, skip, writeShop } from './lib/wine-shop.js';

const UNIT = `${DRIVER}/tests/unit/apps`;
// A file of the shared tree, from the suite's folder.
const SHARED = path.posix.relative(
	`${DRIVER}/tests`,
	repoPaths.expand('{ergoptia.shared}/kept.json')
);
// One no driver file is: the lane does not answer for it.
const OUTSIDE = path.posix.relative(`${DRIVER}/tests`, repoPaths.expand('{packages}/README.md'));
const SOURCE = [
	'global STEP := 2',
	'Scale(A) {',
	'\tstatic Table := Factors()',
	'\tif A > 2',
	'\t\treturn A * Table["big"]',
	'\treturn A + STEP',
	'}',
	'Factors() {',
	'\treturn Map("big", 10)',
	'}',
	'Idle() {',
	'\treturn 5',
	'}',
	'Deep(A) {',
	'\treturn A * 3',
	'}',
	'Clean(Name) {',
	'\tif Name == "old"',
	`\t\tfor Kept in ["../kept.ahk", "${SHARED}", "${OUTSIDE}"]`,
	'\t\t\ttry FileDelete(A_ScriptDir . "/" . Kept)',
	'}'
];
const LONG = 'x'.repeat(400);
const TESTS = {
	'test_scale.ahk': [
		'Test("a big one", () => AssertEqual(Scale(3), 30))',
		'Test("a small one", () => AssertEqual(Scale(1), 3))'
	],
	// It registers a test under another name than the others.
	'more_scale.ahk': ['Test("a known one", () => AssertEqual(Scale(Known()), 40))'],
	'helpers.ahk': ['Known() => 4'],
	'test_child.ahk': [
		'RunChild(Lines) {',
		'\tScript := A_ScriptDir . "\\child_shop.ahk", Said := A_ScriptDir . "\\child_said.txt"',
		'\tfor Old in [Script, Said]',
		'\t\ttry FileDelete(Old)',
		'\tFileAppend("#Include ..\\shop.ahk`n" . Lines, Script)',
		"\tRunWait('\"' . A_AhkPath . '\" /ErrorStdOut \"' . Script . '\"')",
		'\treturn FileRead(Said)',
		'}',
		`Test("a child", () => AssertEqual(RunChild('FileOpen("child_said.txt", "w").Write(Deep(2))'), "6"))`
	],
	'test_clean.ahk': ['Test("nothing old", () => Clean("new"))'],
	'test_red.ahk': ['Test("a red one", () => AssertEqual(Scale(1), 4))'],
	'test_once.ahk': [
		'PassesOnce() {',
		'\tstatic Runs := 0',
		'\tRuns += 1',
		'\tif Runs > 1',
		`\t\tthrow Error("${LONG}")`,
		'\tAssertEqual(Scale(3), 30)',
		'}',
		'Test("once", PassesOnce)'
	],
	'test_excluded.ahk': ['Test("never", () => AssertEqual(Idle(), 5))']
};

/** Each mutant of a report as « line original -> replacement: state », in its order. */
const states = ({ mutants }) =>
	[...mutants.killed, ...mutants.survivors]
		.map(
			({ line, original, replacement, state }) => `${line} ${original} -> ${replacement}: ${state}`
		)
		.sort((left, right) => parseInt(left, 10) - parseInt(right, 10) || (left < right ? -1 : 1));

test('every mutant of a small driver is judged by the tests that can see it', { skip }, () =>
	inFolder((root) => {
		writeShop(root, SOURCE, TESTS, [`${DRIVER}/tests/**/*.ahk`, `!${UNIT}/test_excluded.ahk`]);
		writeFiles(root, {
			[`${DRIVER}/kept.ahk`]: '',
			[repoPaths.expand('{ergoptia.shared}/kept.json')]: '{}',
			// No unit test: the lane leaves it to the suite.
			[`${DRIVER}/tests/meta/test_of_the_source.ahk`]: 'Test("meta", () => AssertEqual(1, 2))\n'
		});
		const run = judge(root);
		assert.deepEqual(states(run), [
			'1 2 -> 3: killed',
			'4 2 -> 3: killed',
			'4 > -> <=: killed',
			'4 > -> >=: survived',
			'4 A > 2 -> (false): killed',
			'4 A > 2 -> (true): killed',
			'5 "big" -> "": killed',
			'5 * -> /: killed',
			'5 A * Table["big"] -> "": killed',
			'6 + -> -: killed',
			'6 A + STEP -> "": killed',
			'9 "big" -> "": killed',
			'9 10 -> 11: killed',
			'9 Map("big", 10) -> "": killed',
			'12 5 -> "": uncovered',
			'12 5 -> 6: uncovered',
			'15 * -> /: killed',
			'15 3 -> 4: killed',
			'15 A * 3 -> "": killed',
			'18 "old" -> "": survived',
			'18 == -> !==: survived',
			'18 Name == "old" -> (false): survived',
			'18 Name == "old" -> (true): survived',
			`19 "${OUTSIDE}" -> "": survived`,
			`19 "${SHARED}" -> "": survived`,
			'19 "../kept.ahk" -> "": survived',
			'20 "/" -> "": survived',
			'20 FileDelete(A_ScriptDir . "/" . Kept) -> : invalid'
		]);
		assert.deepEqual(run.open, [], 'its desktops are closed');
		const lane = run.said.split('\n').filter((line) => line.startsWith('  windows: '));
		const said = (words) => lane.filter((line) => line.includes(words));
		assert.match(said('measuring')[0], /what 6 test file\(s\) reach/);
		assert.match(said('put back')[0], /changed 2 driver files, put back: /);
		// 300 characters, the word « second » and a tab among them.
		assert.match(said('fails its second run')[0], /« once » .* second run: x{293}$/);
		assert.match(said('chosen test file')[0], /: 1 chosen test file\(s\) fail without any mutant/);

		const again = judge(root);
		assert.deepEqual(states(again), states(run));
		assert.doesNotMatch(again.said, /measuring|woven/, 'nothing learned is asked again');
	})
);
