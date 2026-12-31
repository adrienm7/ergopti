// tools/test/mutation/tools/mutation-ahk/remembered-wine.test.js

/**
 * ==============================================================================
 * MODULE: What The Runs Without A Mutant Remember
 * DESCRIPTION:
 * A function that remembers its last answer, judged under Wine from the coverage to
 * the report: the value an unchanged run left in memory must not kill a mutant, in
 * a new run or among the kills an earlier tool kept. And what a run remembers of the
 * tests: a kill lasts while the statements it needs do.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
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

test(
	'a value computed once outside the module counts for every test of its function',
	{ skip },
	() =>
		inFolder((root) => {
			const source = ['#Include rate.ahk', 'Factor() {', '\treturn 10', '}'];
			writeShop(root, source, {
				// It runs first and computes the value: alone it notices nothing.
				'test_first.ahk': ['Test("any rate", () => Rate(1))'],
				'test_second.ahk': ['Test("the rate", () => AssertEqual(Rate(2), 20))']
			});
			const rate = ['Rate(A) {', '\tstatic Held := Factor()', '\treturn Held * A', '}'];
			const unread = (folder) => ({ [`${DRIVER}/${folder}/rate.ahk`]: rate });
			writeFiles(root, { [`${DRIVER}/rate.ahk`]: rate, ...unread('vendor'), ...unread('tests') });
			const { mutants, said } = judge(root);
			assert.deepEqual(mutants.survivors, [], said);
			assert.ok(mutants.killed.length > 0);
			assert.ok(mutants.killed.every(({ file }) => file === `${DRIVER}/shop.ahk`));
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

test(
	'kept kills outlive a new row of cases, and the statement that ends them is named',
	{ skip },
	() =>
		inFolder((root) => {
			const cases = (...rows) => [
				`for Row in [${rows.join(', ')}]`,
				'\tTest("case " . Row[1], AssertEqual.Bind(Row[2], 1))'
			];
			const loops = ['EachCase() {', '\tfor Row in [6]', '\t\tAssertEqual(Limit(Row), 1)', '}'];
			const tests = (...rows) => ({
				'test_limit.ahk': [...loops, 'Test("the limit", EachCase)'],
				'test_table.ahk': cases(...rows)
			});
			const source = ['Limit(A) {', '\treturn A > 5 ? 1 : 0', '}'];
			writeShop(root, source, tests('["one", 1]'));
			const first = judge(root);
			assert.ok(first.mutants, first.said);
			const kills = first.mutants.killed.length;
			const verdicts = kills + first.mutants.survivors.length;
			assert.ok(kills > 1, first.said);

			// As an earlier tool left it: under the state that tool gave each test.
			const cache = path.join(root, '.mutation-cache');
			const [name] = fs.readdirSync(cache);
			const lines = fs.readFileSync(path.join(cache, name), 'utf8').split('\n').filter(Boolean);
			const rows = lines.map((line) => JSON.parse(line));
			const isCarried = ({ key }) => key?.startsWith('carried:');
			const names = rows
				.filter(isCarried)
				.map(({ key, value }) => [value, key.slice('carried:'.length)]);
			assert.ok(names.length > 0, 'that tool read a word of the table elsewhere');
			// A row refers to a judge by the digest of its file and its state.
			const idOf = (pair) =>
				createHash('sha256').update(pair.join('\0')).digest('hex').slice(0, 16);
			const formerly = new Map(names);
			for (const { judge: pair } of rows.filter((row) => formerly.has(row.judge?.[1])))
				names.push([idOf(pair), idOf([pair[0], formerly.get(pair[1])])]);
			const older = names.reduce(
				(text, [from, to]) => text.replaceAll(from, to),
				lines.filter((_, at) => !isCarried(rows[at])).join('\n')
			);
			fs.writeFileSync(path.join(cache, name), `${older}\n`);
			const kept = judge(root);
			assert.match(kept.said, new RegExp(`${verdicts} verdicts were kept`), kept.said);
			assert.doesNotMatch(
				kept.said,
				/measuring what|kept kill\(s\) hold/,
				'and what each test enters'
			);

			const file = `${DRIVER}/tests/unit/apps/test_table.ahk`;
			writeFiles(root, { [file]: cases('["one", 1]', '["two", 1]') });
			const longer = judge(root);
			assert.doesNotMatch(longer.said, /kept kill\(s\) hold/, longer.said);
			assert.match(longer.said, new RegExp(`${verdicts} verdicts were kept`), longer.said);

			const framework = path.join(root, DRIVER, 'tests/test_framework.ahk');
			const text = fs.readFileSync(framework, 'utf8');
			const [changed] = text.match(/^AssertEqual\(.*\n/m);
			fs.writeFileSync(
				framework,
				text.replace(changed, () => `${changed}\t; Changed.\n`)
			);
			const stopped = judge(root, '--prove-kept');
			assert.equal(stopped.status, 2, stopped.said);
			assert.match(stopped.said, new RegExp(`windows: 0 of ${kills} kept kill\\(s\\) hold`));
			assert.match(
				stopped.said,
				new RegExp(`${kills}: test_framework.ahk « AssertEqual\\(.* changed`)
			);
			assert.match(stopped.said, /--prove-kept has nothing to prove/);
		})
);
