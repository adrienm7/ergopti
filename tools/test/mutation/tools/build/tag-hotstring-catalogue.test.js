// tools/test/mutation/tools/build/tag-hotstring-catalogue.test.js

/**
 * ==============================================================================
 * MODULE: Hotstring Conflict Tagger Catalogue Suite
 * DESCRIPTION:
 * Pins which word lists and sections the conflict tagger reads, the files it walks
 * and what the command prints.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import {
	LOCALES,
	MANIFEST,
	REGISTRY,
	CAT,
	PACKS,
	WORD_SOURCES,
	listOf,
	FORMS,
	tagger,
	LANGS,
	EN
} from './lib/tag-world.js';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { exports: api } = tagger();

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

test('an extension is for every language when the index has no pack', () => {
	const { files, dirs } = catalogueTree();
	const tool = tagger({
		files: { ...files, [path.join(CAT, '_index.toml')]: '[languages]' },
		dirs
	});
	const extensions = tool.exports.catalogueFiles().filter(({ file }) => file.startsWith(REGISTRY));
	assert.deepEqual(
		extensions.map(({ language, group }) => [language, group]),
		[
			[null, 'ay'],
			[null, 'zed'],
			[null, 'bee']
		]
	);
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
			`\n${count} stale hotstring conflict tags. Run: node ${repoPaths.rel('tools.build', 'generators/tag-hotstring-conflicts.cjs')}`
		]);
	}
});

test('an import does not run the command', () => {
	const tool = tagger(world(BARE, ''));
	assert.deepEqual(tool.out, []);
	assert.deepEqual(tool.fs.calls.reads, []);
});
