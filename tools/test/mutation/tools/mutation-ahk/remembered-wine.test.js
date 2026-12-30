// tools/test/mutation/tools/mutation-ahk/remembered-wine.test.js

/**
 * ==============================================================================
 * MODULE: What The Runs Without A Mutant Remember
 * DESCRIPTION:
 * A function that remembers its last answer, judged under Wine from the coverage to
 * the report: the value an unchanged run left in memory must not kill a mutant, in
 * a new run or among the kills an earlier tool kept.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { inFolder, writeFiles } from './lib/suite.js';
import { DRIVER, judge, skip, writeShop } from './lib/wine-shop.js';

const SOURCE = [
	'Label(Key) {',
	'\tstatic Kept := 0',
	'\tstatic Text := ""',
	'\tif (Key != Kept) {',
	'\t\tKept := Key',
	'\t\tText := "key " . Key',
	'\t}',
	'\treturn Text',
	'}',
	'Clear(Box) {',
	'\tif Box.Has("a")',
	'\t\tBox.Delete("a")',
	'}'
];
const TESTS = {
	'test_label.ahk': [
		'TwoKeys() {',
		'\tAssertEqual(Label(1), "key 1")',
		'\tAssertEqual(Label(2), "key 2")',
		'}',
		'Test("two keys", TwoKeys)',
		'Emptied() {',
		'\tBox := Map("a", 1)',
		'\tClear(Box)',
		'\tAssertEqual(Box.Count, 0)',
		'}',
		'Test("a cleared box", Emptied)'
	]
};
// Without its key the text is only written again at each call: no test can see it.
const FORGETS = 'Kept := Key';
// Nothing is left below the condition: the script without it does not load.
const LAST = 'Box.Delete("a")';

/** The state a report gives the removal of a statement. */
const removed = ({ mutants }, statement) =>
	[...mutants.killed, ...mutants.survivors].find(
		({ original, replacement }) => original === statement && replacement === ''
	)?.state;

test('a value the unchanged code remembered kills nothing', { skip }, () =>
	inFolder((root) => {
		writeShop(root, SOURCE, TESTS);
		const run = judge(root);
		assert.equal(removed(run, FORGETS), 'survived', run.said);
		assert.equal(removed(run, LAST), 'killed', run.said);
		assert.doesNotMatch(run.said, /no second run confirmed/);

		// What an earlier tool kept: that kill was believed, and nothing says it was proved.
		const cache = path.join(root, '.mutation-cache');
		const [file] = fs.readdirSync(cache);
		const rows = fs.readFileSync(path.join(cache, file), 'utf8').split('\n').filter(Boolean);
		const verdicts = rows.map((row) => JSON.parse(row));
		const kill = verdicts.find(({ value }) => value?.killer?.test === 'two keys').value;
		const start = SOURCE.join('\n').indexOf(FORGETS);
		const forgets = `:${start}:${start + FORGETS.length}:`;
		const old = verdicts.map(({ key, value, ...rest }) => {
			if (!value?.state) return { key, value, ...rest };
			const { confirmed, ...verdict } = key.endsWith(forgets) ? kill : value;
			return { key, value: verdict };
		});
		fs.writeFileSync(path.join(cache, file), old.map((row) => `${JSON.stringify(row)}\n`).join(''));
		assert.equal(removed(judge(root), FORGETS), 'killed', 'the older kill is kept');
		const proved = judge(root, '--prove-kept');
		assert.match(proved.said, /windows: \d+ kept kill\(s\) to prove, 1 did not hold/);
		assert.equal(removed(proved, FORGETS), 'survived', proved.said);
		assert.equal(removed(proved, LAST), 'killed', proved.said);
	})
);

test('a verdict ends when a fixture its test reads changes', { skip }, () =>
	inFolder((root) => {
		const reads = [
			'Cases() => FileRead(A_ScriptDir . "/fixtures/limits.txt")',
			'Test("the limits", () => AssertEqual(Limit(Integer(Cases())), 1))'
		];
		writeShop(root, ['Limit(A) {', '\treturn A > 5 ? 1 : 0', '}'], { 'test_limits.ahk': reads });
		const cases = `${DRIVER}/tests/fixtures/limits.txt`;
		const state = () => {
			const { mutants } = judge(root);
			return [...mutants.killed, ...mutants.survivors].find(
				({ original, replacement }) => original === '5' && replacement === '6'
			).state;
		};
		writeFiles(root, { [cases]: '9' });
		assert.equal(state(), 'survived');
		writeFiles(root, { [cases]: '6' });
		assert.equal(state(), 'killed', 'the sharper case was asked');
		writeFiles(root, { [cases]: '9' });
		assert.equal(state(), 'survived', 'the kill did not outlive its case');
	})
);
