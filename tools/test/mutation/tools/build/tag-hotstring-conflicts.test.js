// tools/test/mutation/tools/build/tag-hotstring-conflicts.test.js

/**
 * ==============================================================================
 * MODULE: Hotstring Conflict Tagger Mutation Suite
 * DESCRIPTION:
 * Pins the conflict tagger on synthetic word lists: every firing rule and the
 * rewrite of a tag.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { listOf, FORMS, tagger, LANGS, EN } from './lib/tag-world.js';

const { exports: api, internals } = tagger();
const entry = (trigger, auto, word, output = 'x', recommended = undefined) => ({
	trigger,
	output,
	auto,
	word,
	recommended
});

test('the public surface is the six documented functions', () => {
	assert.deepEqual(Object.keys(api), [
		'catalogueFiles',
		'computeConflicts',
		'firesInLanguage',
		'recommendedSections',
		'run',
		'tagText'
	]);
});

test('hasPrefix agrees with a linear search', () => {
	const sorted = ['ab', 'abc', 'b', 'bca', 'd', 'de', 'f'];
	for (const prefix of [...sorted, 'a', 'abd', 'bc', 'c', 'e', 'g', '0', '', 'fa']) {
		assert.equal(
			internals.hasPrefix(sorted, prefix),
			sorted.some((word) => word.startsWith(prefix)),
			prefix
		);
	}
	assert.equal(internals.hasPrefix([], ''), false);
});

test('a word is lower, upper or title case', () => {
	for (const word of ['oui', 'OUI', 'Oui', 'Été', 'a', 'A'])
		assert.equal(internals.caseCanBeWord(word), true, word);
	for (const word of ['OUi', 'oUi', 'OuI', "'Ab", 'ouI'])
		assert.equal(internals.caseCanBeWord(word), false, word);
});

test('each firing position matches its own part of a word', () => {
	const list = listOf(['abcd']);
	const fires = (trigger, auto, word) => internals.matchesWord({ auto, word }, trigger, list);
	const table = [
		// trigger, end/word, end/anywhere, auto/word, auto/anywhere
		['abcd', true, true, true, true],
		['ab', false, false, true, true],
		['cd', false, true, false, true],
		['bc', false, false, false, true],
		['x', false, false, false, false]
	];
	for (const [trigger, whole, end, start, inside] of table) {
		assert.deepEqual(
			[
				fires(trigger, false, true),
				fires(trigger, false, false),
				fires(trigger, true, true),
				fires(trigger, true, false)
			],
			[whole, end, start, inside],
			trigger
		);
	}
});

test('an empty trigger and a mixed-case one never fire', () => {
	const list = listOf(['abc']);
	assert.equal(api.firesInLanguage(entry('', false, false), list), false);
	assert.equal(api.firesInLanguage(entry('aBc', false, true), list), false);
	assert.equal(api.firesInLanguage(entry('ABC', false, true), list), true);
});

test('a kept roll never fires, even on a word', () => {
	const list = listOf(["mp'", "ct'"], { forms: FORMS });
	assert.equal(api.firesInLanguage(entry("mp'", false, true), list), false);
	assert.equal(api.firesInLanguage(entry("ct'", false, true), list), true);
});

test('an automatic trigger may close a word with punctuation', () => {
	const list = listOf(['ship'], { forms: FORMS, common: new Map() });
	const fires = (trigger, auto, word) => api.firesInLanguage(entry(trigger, auto, word), list);
	assert.equal(fires('ship,', true, true), true);
	assert.equal(fires('hip,', true, false), true);
	assert.equal(fires('hip,', true, true), false, 'the word start is kept');
	assert.equal(fires('shi,', true, true), false, 'the closed trigger ends the word');
	assert.equal(fires('ship,', false, true), false, 'an end character does not close');
	assert.equal(fires('ship;', true, true), false, 'only listed punctuation');
	assert.equal(fires(',', true, false), false, 'punctuation alone closes nothing');
	const plain = listOf(['ship']);
	assert.equal(api.firesInLanguage(entry('ship,', true, true), plain), false);
});

test('a capitals entry conflicts only when recommended and its trigger is a word', () => {
	const list = listOf(['ram', 'google', "don't"], { forms: FORMS });
	const fires = (trigger, output, recommended, over = list) =>
		api.firesInLanguage(entry(trigger, false, true, output, recommended), over);
	assert.equal(fires('ram', 'RAM', true), true);
	assert.equal(fires('ram', 'RAM', false), false);
	assert.equal(fires('ram', 'RAM', undefined), false);
	assert.equal(fires('ram', 'RAM', true, listOf(['ram'])), false, 'no forms');
	assert.equal(fires('ram', 'ram', true), false, 'identity mask');
	assert.equal(fires("don't", 'don’t', true), false, 'only the apostrophe differs');
	assert.equal(fires("don't", 'donʼt', true), false, 'only the apostrophe differs');
	assert.equal(fires("don't", "DON'T", true), true);
	assert.equal(fires('nasa', 'NASA', true), false);
	assert.equal(fires('google', 'Google', true), false);
});

test('a frequent common word conflicts when it is at least half as frequent as its correction', () => {
	const common = new Map([['xaby', 10]]);
	const replaces = (trigger, auto, word, own = new Map()) =>
		internals.replacesCommonWord({ auto, word, output: 'Q' }, trigger, common, own);
	const table = [
		// trigger, end/word, end/anywhere, auto/word, auto/anywhere
		['xaby', true, true, true, true],
		['xa', false, false, true, true],
		['by', false, true, false, true],
		['ab', false, false, false, true],
		['z', false, false, false, false]
	];
	for (const [trigger, whole, end, start, inside] of table) {
		assert.deepEqual(
			[
				replaces(trigger, false, true),
				replaces(trigger, false, false),
				replaces(trigger, true, true),
				replaces(trigger, true, false)
			],
			[whole, end, start, inside],
			trigger
		);
	}
	assert.equal(replaces('ab', true, false, new Map([['xqy', 20]])), true);
	assert.equal(replaces('ab', true, false, new Map([['xqy', 20.1]])), false);
	assert.equal(replaces('ab', true, false, new Map([['other', 99]])), true);
});

test('common words are only read for a pack that has frequencies', () => {
	const list = listOf(['zzz'], { forms: FORMS, common: new Map([['israel', 1]]) });
	const item = entry('israel', false, true, 'israël');
	assert.equal(api.firesInLanguage(item, list, new Map()), true);
	assert.equal(api.firesInLanguage(item, list), false);
});

test('conflicts are sorted and never name the own language', () => {
	const lists = new Map([
		['fr', listOf(['abc'])],
		['en', listOf(['abc'])],
		['de', listOf(['abc'])],
		['it', listOf(['zzz'])]
	]);
	const item = entry('abc', false, true);
	assert.deepEqual(api.computeConflicts(item, null, lists), ['de', 'en', 'fr']);
	assert.deepEqual(api.computeConflicts(item, 'en', lists), ['de', 'fr']);
});

test('the own language frequencies reach the common-word rule', () => {
	const lists = new Map([
		['fr', listOf([], { frequency: new Map([['israël', 8]]) })],
		['en', listOf([], { forms: FORMS, common: new Map([['israel', 4]]) })]
	]);
	const item = entry('israel', false, true, 'israël');
	assert.deepEqual(api.computeConflicts(item, 'fr', lists), ['en']);
	lists.get('fr').frequency.set('israël', 9);
	assert.deepEqual(api.computeConflicts(item, 'fr', lists), []);
});

test('only a mask ending with the trigger takes its words out', () => {
	const lists = new Map([['en', listOf(['iraqi'])]]);
	const item = entry('QI', true, false);
	const masked = (trigger) => api.computeConflicts(item, 'fr', lists, [{ trigger, word: false }]);
	assert.deepEqual(masked('raqi'), []);
	assert.deepEqual(masked('ira'), ['en']);
});

test('a tag is written with quoted codes and one space after commas', () => {
	assert.equal(internals.renderConflicts(['de', 'en']), 'conflicts = ["de", "en"]');
	assert.equal(internals.renderConflicts([]), 'conflicts = []');
});

/**
 * Tags lines placed in one section.
 * @param {string[]} lines Entry lines.
 * @param {object} [options] lists and recommended.
 * @returns {object} tagText's result.
 */
function tag(lines, { lists = EN, own = 'fr', recommended } = {}) {
	return api.tagText(['[[s]]', ...lines].join('\n'), own, lists, LANGS, 'f.toml', recommended);
}
const lineOf = (result) => result.text.split('\n')[1];

test('a missing tag is added in the canonical spelling, whatever the spacing', () => {
	for (const written of [
		'"diner"={output="x", is_word=true}',
		'"diner"  =  {output="x", is_word=true   }  '
	]) {
		const result = tag([written]);
		assert.equal(lineOf(result), '"diner" = {output="x", is_word=true, conflicts = ["en"] }');
		assert.deepEqual(result.problems, ['f.toml:2: diner should be tagged ["en"]']);
		assert.deepEqual([...result.tags], [['en', 1]]);
	}
});

test('a brace inside a string is not taken for the end of the entry', () => {
	const result = tag(['"diner" = { output = "a}b", is_word = true }']);
	assert.equal(lineOf(result), '"diner" = { output = "a}b", is_word = true, conflicts = ["en"] }');
});

test('a canonical tag is accepted and counted', () => {
	const line = '"diner" = { output = "x", is_word = true, conflicts = ["en"] }';
	const result = tag([line, line.replace('"diner"', '"Diner"')]);
	assert.deepEqual(result.problems, []);
	assert.deepEqual([...result.tags], [['en', 2]]);
});

test('a differently spaced tag is rewritten and a stale one removed', () => {
	for (const tail of [',conflicts=["en"]}', ',   conflicts   =   ["en"]   }']) {
		const result = tag([`"diner" = { output = "x", is_word = true${tail}`]);
		assert.equal(lineOf(result), '"diner" = { output = "x", is_word = true, conflicts = ["en"] }');
		assert.equal(result.problems.length, 1);
	}
	const stale = tag(['"zz" = { output = "x", conflicts = ["en"] }']);
	assert.equal(lineOf(stale), '"zz" = { output = "x" }');
	assert.deepEqual(stale.problems, ['f.toml:2: zz should be tagged []']);
	assert.deepEqual([...stale.tags], []);
});

test('only the last conflicts member is the tag', () => {
	const result = tag(['"zz" = { m = { y = 1, conflicts = ["de"] }, conflicts = ["en"] }']);
	assert.equal(lineOf(result), '"zz" = { m = { y = 1, conflicts = ["de"] } }');
});

test('an unusable tag is reported', () => {
	const misplaced = '"diner" = { conflicts = ["en"], output = "x", is_word = true }';
	const result = tag([misplaced]);
	assert.deepEqual(result.problems, ['f.toml:2: conflicts must be the last member of diner']);
	assert.equal(lineOf(result), misplaced);
	for (const [written, shown] of [
		['[]', '[]'],
		['["xx"]', '["xx"]'],
		['[1]', '[1]']
	]) {
		const bad = tag([`"zz" = { output = "x", conflicts = ${written} }`]);
		assert.deepEqual(bad.problems, [
			`f.toml:2: invalid conflicts ${shown}`,
			'f.toml:2: zz should be tagged []'
		]);
	}
});

test('conflicts hidden in a nested table is unreadable, in a string it is text', () => {
	for (const nested of ['{conflicts=["en"]}', '{ y = 1,  conflicts  = ["en"] }']) {
		const line = `"diner" = { output = "x", m = ${nested} }`;
		const result = tag([line]);
		assert.deepEqual(result.problems, ['f.toml:2: unreadable conflicts on diner']);
		assert.equal(lineOf(result), line);
	}
	const text = tag(['"zz" = { output = "a\\", conflicts = \\\\ , conflicts = b" }']);
	assert.deepEqual(text.problems, []);
});

test('only entries of an array section are read', () => {
	const bare = (name) => `"${name}" = { output = "x", is_word = true }`;
	const source = [
		bare('diner'),
		'[[s]]  ',
		'# "diner" = { output = "x" }',
		`  ${bare('dINer')}`,
		'"Diner" = { output = "[a]", is_word = true }',
		'[[t]] # comment',
		bare('DINER'),
		'[table]',
		'"dIner" = { output = "x" }'
	].join('\n');
	const seen = [];
	const result = api.tagText(source, 'fr', EN, LANGS, 'f', (name) => seen.push(name) && false);
	assert.deepEqual(seen, ['s', 's']);
	assert.deepEqual(result.problems, [
		'f:5: Diner should be tagged ["en"]',
		'f:7: DINER should be tagged ["en"]'
	]);
});

test('an entry followed by a comment is left alone', () => {
	const line = '"diner" = { output = "x", is_word = true } # c';
	assert.equal(lineOf(tag([line])), line);
});

test('an escaped quote stays part of the trigger', () => {
	const lists = new Map([['en', listOf(['a"b'])]]);
	const result = tag(['"a\\"b" = { output = "x", is_word = true }'], { lists });
	assert.deepEqual(result.problems, ['f.toml:2: a"b should be tagged ["en"]']);
});

test('auto_expand, is_word and the recommended section reach the rule', () => {
	const lists = new Map([['en', listOf(['abcd'], { forms: FORMS, common: new Map() })]]);
	const tagged = (trigger, flags, options = {}) =>
		tag([`"${trigger}" = { output = "${trigger.toUpperCase()}x"${flags} }`], { lists, ...options })
			.problems.length === 1;
	assert.equal(tagged('bc', ', auto_expand = true'), true);
	assert.equal(tagged('bc', ''), false);
	assert.equal(tagged('cd', ''), true);
	assert.equal(tagged('cd', ', is_word = true'), false);
	const capitals = ['"abcd" = { output = "ABCD", is_word = true }'];
	assert.equal(tag(capitals, { lists }).problems.length, 0);
	assert.equal(tag(capitals, { lists, recommended: (s) => s === 's' }).problems.length, 1);
});

test('an entry without output replaces its trigger with nothing', () => {
	const lists = new Map([
		['fr', listOf([], { frequency: new Map([['ac', 100]]) })],
		['en', listOf([], { forms: FORMS, common: new Map([['abc', 1]]) })]
	]);
	assert.deepEqual(tag(['"b" = { auto_expand = true }'], { lists }).problems, []);
});

test('masks of the file protect the words they complete', () => {
	const lists = new Map([['en', listOf(['iraqi', 'qiblah'])]]);
	const flags = 'auto_expand = true';
	const run = (maskLine, header = '[[m]]') =>
		api
			.tagText(
				[header, maskLine, '[[s]]', `"qi" = { output = "x", ${flags}, is_word = true }`].join('\n'),
				'fr',
				lists,
				LANGS,
				'f'
			)
			.problems.filter((problem) => problem.includes(': qi ')).length;
	assert.equal(run('"IRAQI" = { output = "IRAQI" }'), 1, 'qiblah still fires at a word start');
	assert.equal(run('"qi" = { output = "qi", is_word = true }'), 0);
	// « aqi » sits inside « xaqi »: a word-start mask leaves it, an anywhere
	// mask removes it.
	const inside = new Map([['en', listOf(['xaqi'])]]);
	const count = (word) =>
		api
			.tagText(
				[
					'[[m]]',
					`"aqi" = { output = "aqi"${word} }`,
					'[[s]]',
					'"qi" = { output = "x", auto_expand = true }'
				].join('\n'),
				'fr',
				inside,
				LANGS,
				'f'
			)
			.problems.filter((problem) => problem.includes(': qi ')).length;
	assert.equal(count(''), 0);
	assert.equal(count(', is_word = true'), 1);
	assert.equal(run('"iraqi" = { output = "iraq" }'), 1);
	assert.equal(run('qi = { output = "qi", is_word = true }', '[_meta]'), 1, 'not an entry table');
});
