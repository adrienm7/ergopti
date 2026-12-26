// tools/test/tools-codegen/h-l/i18n-missing.test.cjs

/**
 * ==============================================================================
 * MODULE: Missing Translations Report Behaviour
 * DESCRIPTION:
 * The translators' work list and its command line: the categories, the
 * allowlist, the output of each option and the exit status. A copy of the tool
 * reads small catalogues in a temporary tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools}')}/locale/i18n-missing.cjs`;
const tree = makeTree([SCRIPT, `${repoPath('{tools}')}/maintainer/scaffold-lib.cjs`]);
test.after(() => tree.remove());
const report = tree.require(SCRIPT);
const repoPaths = tree.require(`${repoPath('{tools.lib}')}/repo-paths.cjs`);
const ALLOWLIST = repoPaths.rel(
	'tools.lint',
	'baselines/locale-identical-to-english-allowlist.json'
);

const english = {
	'_meta.name': 'English',
	'a.one': 'One "x"',
	'a.two': 'Two',
	'a.three': '{@layout}'
};

function setup(locales, entries = {}) {
	for (const [code, strings] of Object.entries(locales))
		tree.write(`${report.LOCALES_REL}/${code}.json`, strings);
	tree.write(ALLOWLIST, { entries });
}

const INCOMPLETE = {
	en: english,
	de: { '_meta.name': 'English', 'a.one': '', 'a.two': 'Two' },
	fr: { '_meta.name': 'Français', 'a.one': 'Un', 'a.two': 'Deux', 'a.three': 'x' }
};
const COMPLETE = {
	en: english,
	de: { 'a.one': 'Eins', 'a.two': 'Zwei', 'a.three': 'x' },
	fr: INCOMPLETE.fr
};

const map = (object) => new Map(Object.entries(object));

test('each locale lists absent, empty and untranslated keys, never metadata or English', () => {
	const found = report.missingTranslations(map(INCOMPLETE), {});
	assert.deepEqual(found, {
		de: { absent: ['a.three'], empty: ['a.one'], untranslated: ['a.two'] },
		fr: { absent: [], empty: [], untranslated: [] }
	});
	assert.deepEqual(report.CATEGORIES, ['absent', 'empty', 'untranslated']);
});

test('the allowlist covers only the locales it names, or all with a star', () => {
	const untranslated = (entry) =>
		report.missingTranslations(map(INCOMPLETE), { 'a.two': entry }).de.untranslated;
	assert.deepEqual(untranslated({ locales: '*' }), []);
	assert.deepEqual(untranslated({ locales: ['de'] }), []);
	assert.deepEqual(untranslated({ locales: ['fr'] }), ['a.two']);
});

test('an entry whose translation is pending is still work', () => {
	const entry = { locales: ['de'], reason: 'pending-translation' };
	assert.deepEqual(
		report.missingTranslations(map(INCOMPLETE), { 'a.two': entry }).de.untranslated,
		['a.two']
	);
});

test('a catalogue set without English is refused', () => {
	assert.throws(() => report.missingTranslations(map({ fr: {} }), {}), /no en catalogue/);
});

test('the sources are the locale JSON files with product names filled, and the allowlist', () => {
	setup(INCOMPLETE, { 'a.two': { locales: '*' } });
	tree.write(`${report.LOCALES_REL}/notes.txt`, 'not a catalogue');
	const { catalogues, allow } = report.readSources(tree.root);
	assert.deepEqual([...catalogues.keys()], ['de', 'en', 'fr']);
	assert.doesNotMatch(catalogues.get('en')['a.three'], /\{@/);
	assert.deepEqual(allow, { 'a.two': { locales: '*' } });
});

test('without option a table counts each locale and says how much is left', () => {
	setup(INCOMPLETE);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		run.stdout,
		[
			'locale        absent         empty  untranslated',
			'de                 1             1             1',
			'fr                 0             0             0',
			'i18n:missing: 3 value(s) left; --locale <code> lists them.',
			''
		].join('\n')
	);
});

test('a complete catalogue says so and passes --strict', () => {
	setup(COMPLETE);
	const run = tree.run(SCRIPT, ['--strict']);
	assert.equal(run.status, 0);
	assert.match(run.stdout, /i18n:missing: every locale is complete\.\n$/);
});

test('--strict fails only when work is left', () => {
	setup(INCOMPLETE);
	assert.equal(tree.run(SCRIPT, ['--strict']).status, 1);
});

test('--locale lists each key with its category and English text', () => {
	setup(INCOMPLETE);
	const run = tree.run(SCRIPT, ['--locale', 'de']);
	assert.equal(run.status, 0);
	const filled = report.readSources(tree.root).catalogues.get('en')['a.three'];
	assert.equal(
		run.stdout,
		`absent\ta.three\t${JSON.stringify(filled)}\nempty\ta.one\t"One \\"x\\""\n` +
			'untranslated\ta.two\t"Two"\n'
	);
});

test('an unknown or missing locale code exits 2 and names the known ones', () => {
	setup(INCOMPLETE);
	for (const args of [['--locale', 'xx'], ['--locale'], ['--locale', 'en']]) {
		const run = tree.run(SCRIPT, args);
		assert.equal(run.status, 2, args.join(' '));
		assert.match(run.stderr, /unknown locale « .* » \(de fr\)/);
		assert.equal(run.stdout, '');
	}
});

test('--json prints the whole report', () => {
	setup(INCOMPLETE);
	const run = tree.run(SCRIPT, ['--json']);
	assert.deepEqual(JSON.parse(run.stdout), report.missingTranslations(map(INCOMPLETE), {}));
});
