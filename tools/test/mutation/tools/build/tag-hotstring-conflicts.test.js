// tools/test/mutation/tools/build/tag-hotstring-conflicts.test.js

/**
 * ==============================================================================
 * MODULE: Hotstring Conflict Tagger Mutation Suite
 * DESCRIPTION:
 * Pins tools/build/tag-hotstring-conflicts.cjs on synthetic word lists and an
 * in-memory catalogue: every firing rule, the rewrite of a tag, the files it
 * walks and what the command prints.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import wordLists from '../../../../lib/hotstring-word-lists.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './lib/load-module.js';

const ROOT = repoPaths.REPO_ROOT;
const SHARED = path.join(ROOT, 'apps/ergoptia/src/_shared');
const LOCALES = path.join(SHARED, 'core/i18n/data/locale_names.json');
const MANIFEST = path.join(SHARED, 'settings/data/features/manifest.toml');
const REGISTRY = path.join(ROOT, 'packages/layout/layouts/catalog/common');
const CAT = path.join(ROOT, 'cat');
const PACKS = path.join(ROOT, 'packs');
const WORD_SOURCES = path.join(ROOT, 'words.json');

/**
 * A word list without a file.
 * @param {string[]} words Folded words.
 * @param {object} [extra] forms, common, frequency.
 * @returns {object} Lookups.
 */
function listOf(words, extra = {}) {
	const set = new Set(words);
	return { ...wordLists.lookups(set, extra.forms), dictionary: set, ...extra };
}
const FORMS = {
	endings: ["'s"],
	punctuation: [','],
	words: [],
	kept: { "mp'": 'masked' },
	same_word: { google: 'the company' }
};

/**
 * Loads the tagger over an in-memory tree.
 * @param {object} [world] files, dirs, lists and loader options.
 * @returns {object} The loaded tool with its filesystem.
 */
function tagger({ files = {}, dirs = {}, lists = {}, ...options } = {}) {
	const fs = memoryFs(files);
	for (const [dir, names] of Object.entries(dirs)) fs.dirs.set(dir, names);
	const tool = load('tag-hotstring-conflicts.cjs', {
		modules: {
			fs,
			'../lib/hotstring-catalogue.cjs': {
				COMMON_DIR: CAT,
				packDir: (id) => path.join(PACKS, id)
			},
			'../lib/hotstring-word-lists.cjs': {
				...wordLists,
				SOURCES: WORD_SOURCES,
				readWordList: (source) => lists[source.language]
			}
		},
		expose: [
			'knownLanguages',
			'loadWordLists',
			'hasPrefix',
			'caseCanBeWord',
			'matchesWord',
			'replacesCommonWord',
			'renderConflicts'
		],
		...options
	});
	return { ...tool, fs };
}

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

const LANGS = new Set(['de', 'en', 'fr']);
const EN = new Map([['en', listOf(['diner'])]]);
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

const locales = (codes) =>
	JSON.stringify({ locales: Object.fromEntries(codes.map((c) => [c, {}])) });
const manifestOf = (offered, extra = '') =>
	[
		'[[features.hotstrings]]',
		'id = "other"',
		'enum_values = ["zz"]',
		extra,
		'[[features.hotstrings]]',
		'id = "typed_languages"',
		offered === undefined ? '' : `enum_values = ${JSON.stringify(offered)}`
	].join('\n');
const sourcesOf = (...codes) => JSON.stringify({ lists: codes.map((language) => ({ language })) });

/**
 * Loads the word lists over a synthetic sources.json.
 * @param {string[]} codes Listed languages.
 * @param {string[]|undefined} offered Setting values.
 * @returns {Map<string, object>} Lists.
 */
function loadLists(codes, offered) {
	const tool = tagger({
		files: { [WORD_SOURCES]: sourcesOf(...codes), [MANIFEST]: manifestOf(offered) },
		lists: { de: 'D', en: 'E' }
	});
	return tool.internals.loadWordLists(LANGS);
}

test('the shipped locales are the only languages', () => {
	const tool = tagger({ files: { [LOCALES]: locales(['fr', 'de']) } });
	assert.deepEqual([...tool.internals.knownLanguages()], ['fr', 'de']);
});

test('the word lists must be exactly the languages the setting offers', () => {
	assert.deepEqual(
		[...loadLists(['en', 'de'], ['de', 'en'])],
		[
			['en', 'E'],
			['de', 'D']
		]
	);
	assert.doesNotThrow(() => loadLists(['de', 'en'], ['en', 'de']));
	const differ = (offered, words) => ({
		message: `hotstrings.typed_languages offers ${offered} but the word lists are ${words}`
	});
	assert.throws(() => loadLists(['de', 'en'], ['deen']), differ('deen', 'de, en'));
	assert.throws(() => loadLists(['en'], undefined), differ('', 'en'));
	assert.throws(() => loadLists(['xx'], ['xx']), {
		message: 'sources.json: xx is not a shipped locale'
	});
	assert.throws(() => loadLists(['en', 'en'], ['en']), {
		message: 'sources.json: two lists for en'
	});
});

test('a manifest without the setting offers nothing', () => {
	const tool = tagger({
		files: {
			[WORD_SOURCES]: sourcesOf('en'),
			[MANIFEST]: '[[features.hotstrings]]\nid = "other"'
		},
		lists: { en: 'E' }
	});
	assert.throws(() => tool.internals.loadWordLists(LANGS), {
		message: 'hotstrings.typed_languages offers  but the word lists are en'
	});
	assert.throws(() => loadLists(['en'], ['de', 'fr']), {
		message: 'hotstrings.typed_languages offers de, fr but the word lists are en'
	});
});

test('a section header is a whole line holding the whole name', () => {
	const source = [
		'[[long_name]]',
		'# see [[other]]',
		'"diner" = { output = "x", is_word = true }'
	].join('\n');
	const seen = [];
	const result = api.tagText(source, 'fr', EN, LANGS, 'f', (name) => seen.push(name) && false);
	assert.deepEqual(seen, ['long_name']);
	assert.equal(result.problems.length, 1);
});

test('the recommended sections are those enabled by the manifest', () => {
	const manifest = [
		'[[features.hotstrings]]',
		'id = "typed_languages"',
		'enum_values = ["en"]',
		'[[features.hotstrings]]',
		'default = 5',
		'grp = [',
		'  { id = "on", recommended = { enabled = true } },',
		'  { id = "off", recommended = { enabled = false } },',
		'  { id = "text", recommended = { enabled = "true" } },',
		'  { id = "none" },',
		']'
	].join('\n');
	const tool = tagger({ files: { [MANIFEST]: manifest } });
	assert.deepEqual([...tool.exports.recommendedSections()], ['grp.on']);
});

/**
 * A catalogue with two common files, two packs and two extensions.
 * @returns {{files: object, dirs: object}} Tree.
 */
function catalogueTree() {
	const index = [
		'[languages]',
		'order = ["french", "english"]',
		'french = { locale = "fr" }',
		'english = { locale = "en" }'
	].join('\n');
	const binding = (category, section) =>
		`{ category = "${category}", feature_section = "hotstrings.${section}" }`;
	const files = {
		[path.join(CAT, '_index.toml')]: index,
		[path.join(REGISTRY, 'ext_a/manifest.toml')]: [
			'[extension.hotstring_bindings]',
			`z = ${binding('english_x', 'zed')}`,
			`a = ${binding('frenchx', 'ay')}`,
			`gone = ${binding('french_x', 'no')}`
		].join('\n'),
		[path.join(REGISTRY, 'ext_b/manifest.toml')]:
			`[extension.hotstring_bindings]\nb = ${binding('french_x', 'bee')}`,
		[path.join(REGISTRY, 'ext_c/manifest.toml')]: '[extension]',
		[path.join(REGISTRY, 'ext_d/manifest.toml')]: 'x = 1',
		[path.join(REGISTRY, 'ext_a/hotstrings/a.toml')]: '',
		[path.join(REGISTRY, 'ext_a/hotstrings/z.toml')]: '',
		[path.join(REGISTRY, 'ext_b/hotstrings/b.toml')]: ''
	};
	const dirs = {
		[CAT]: ['zeta.toml', 'notes.md', 'magickey.toml', 'defaults.toml', '_index.toml', 'alpha.toml'],
		[path.join(PACKS, 'french')]: ['z.toml', 'a.toml', 'readme.txt'],
		[path.join(PACKS, 'english')]: ['rolls.toml'],
		[REGISTRY]: ['ext_d', 'ext_c', 'ext_b', 'ext_a', 'no_manifest']
	};
	return { files, dirs };
}

test('the catalogue files are listed in a stable order with their language and group', () => {
	const tool = tagger(catalogueTree());
	const row = (file, language, group) => ({ file, language, group });
	assert.deepEqual(tool.exports.catalogueFiles(), [
		row(path.join(CAT, 'alpha.toml'), null, 'alpha'),
		row(path.join(CAT, 'magickey.toml'), null, 'magic_key'),
		row(path.join(CAT, 'zeta.toml'), null, 'zeta'),
		row(path.join(PACKS, 'french/a.toml'), 'fr', 'french_a'),
		row(path.join(PACKS, 'french/z.toml'), 'fr', 'french_z'),
		row(path.join(PACKS, 'english/rolls.toml'), 'en', 'english_rolls'),
		row(path.join(REGISTRY, 'ext_a/hotstrings/a.toml'), null, 'ay'),
		row(path.join(REGISTRY, 'ext_a/hotstrings/z.toml'), 'en', 'zed'),
		row(path.join(REGISTRY, 'ext_b/hotstrings/b.toml'), 'fr', 'bee')
	]);
});

test('an index without language packs lists the common files only', () => {
	for (const index of ['x = 1', '[languages]']) {
		const tool = tagger({
			files: { [path.join(CAT, '_index.toml')]: index },
			dirs: { [CAT]: ['a.toml'], [REGISTRY]: [] }
		});
		assert.deepEqual(tool.exports.catalogueFiles(), [
			{ file: path.join(CAT, 'a.toml'), language: null, group: 'a' }
		]);
	}
});

const FILE_A = path.join(CAT, 'a.toml');
const FILE_B = path.join(CAT, 'b.toml');
/**
 * A whole tree for a run: two common files.
 * @param {string} a Lines of the first.
 * @param {string} b Lines of the second.
 * @returns {object} World.
 */
function world(a, b) {
	return {
		files: {
			[LOCALES]: locales(['de', 'en']),
			[WORD_SOURCES]: sourcesOf('en', 'de'),
			[MANIFEST]: [
				'[[features.hotstrings]]',
				'id = "typed_languages"',
				'enum_values = ["de", "en"]',
				'a = [ { id = "s", recommended = { enabled = true } } ]'
			].join('\n'),
			[path.join(CAT, '_index.toml')]: '',
			[FILE_A]: a,
			[FILE_B]: b
		},
		dirs: { [CAT]: ['a.toml', 'b.toml'], [REGISTRY]: [] },
		lists: {
			en: listOf(['diner', 'ram'], { forms: FORMS, common: new Map() }),
			de: listOf(['diner'])
		}
	};
}
const BARE = '[[s]]\n"diner" = { output = "x", is_word = true }\n';
const DONE = '[[s]]\n"diner" = { output = "x", is_word = true, conflicts = ["de", "en"] }\n';
const RAM = '[[s]]\n"ram" = { output = "RAM", is_word = true }\n';

test('a check reports without writing, a write rewrites only stale files', () => {
	const check = tagger(world(BARE, DONE));
	const result = check.exports.run({ check: true });
	assert.deepEqual(result.problems, ['cat/a.toml:2: diner should be tagged ["de","en"]']);
	assert.deepEqual(
		[...result.tags],
		[
			['de', 2],
			['en', 2]
		]
	);
	assert.equal(result.files, 2);
	assert.deepEqual(check.fs.calls.writes, []);
	const write = tagger(world(BARE, DONE));
	write.exports.run({ check: false });
	assert.deepEqual(write.fs.calls.writes, [{ file: FILE_A, data: DONE, encoding: 'utf8' }]);
});

test('a run turns capitals on only in a recommended group section', () => {
	const tool = tagger(world(RAM, RAM));
	assert.deepEqual(tool.exports.run({ check: true }).problems, [
		'cat/a.toml:2: ram should be tagged ["en"]'
	]);
});

/**
 * Runs the command.
 * @param {string} a First file.
 * @param {string} b Second file.
 * @param {string[]} args Arguments.
 * @returns {object} The loaded tool.
 */
const command = (a, b, args) =>
	tagger({ ...world(a, b), main: true, argv: ['node', 'tool', ...args] });

test('the command tags the files then reports the counts', () => {
	const tool = command(BARE, '', []);
	assert.deepEqual(tool.out, ['Tagged 2 hotstring files; entries tagged per language: de 1, en 1']);
	assert.deepEqual(tool.err, []);
	assert.equal(tool.exit, undefined);
	assert.equal(tool.fs.store.get(FILE_A), DONE);
});

test('a current check says so, with none when nothing is tagged', () => {
	const tool = command('', '', ['--check']);
	assert.deepEqual(tool.out, ['Checked 2 hotstring files; entries tagged per language: none']);
	assert.equal(tool.exit, undefined);
});

test('the counts are listed by language code', () => {
	const tool = command(RAM, DONE, ['--check']);
	assert.equal(tool.exit, 1);
	const sorted = command(RAM.replace(' }', ', conflicts = ["en"] }'), DONE, ['--check']);
	assert.deepEqual(sorted.out, [
		'Checked 2 hotstring files; entries tagged per language: de 1, en 2'
	]);
});

test('a stale check fails and writes nothing, listing at most fifty entries', () => {
	const many = (n) => [
		'[[s]]',
		...Array.from({ length: n }, (_, i) => `"q${i}" = { output = "x", conflicts = ["en"] }`)
	];
	for (const [count, more] of [
		[1, []],
		[50, []],
		[51, ['  … and 1 more']]
	]) {
		const tool = command(many(count).join('\n'), '', ['--check']);
		assert.equal(tool.exit, 1);
		assert.deepEqual(tool.out, []);
		assert.deepEqual(tool.fs.calls.writes, []);
		assert.equal(tool.err[0], '  cat/a.toml:2: q0 should be tagged []');
		assert.deepEqual(tool.err.slice(Math.min(count, 50)), [
			...more,
			`\n${count} stale hotstring conflict tags. Run: node tools/build/tag-hotstring-conflicts.cjs`
		]);
	}
});

test('an import does not run the command', () => {
	const tool = tagger(world(BARE, ''));
	assert.deepEqual(tool.out, []);
	assert.deepEqual(tool.fs.calls.reads, []);
});
