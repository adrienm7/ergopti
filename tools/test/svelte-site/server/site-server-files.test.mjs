// tools/test/svelte-site/server/site-server-files.test.mjs

/**
 * ==============================================================================
 * MODULE: Driver Files And Hotstring Catalogue Behaviour
 * DESCRIPTION:
 * Runs lib/server/driver-files.server.js and hotstring-catalogue.server.js over
 * a repository of a few files, written in a temporary folder.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const NBSP = '\u00a0';
const root = realpathSync(mkdtempSync(join(tmpdir(), 'site-files-')));
const home = process.cwd();
process.on('exit', () => rmSync(root, { recursive: true, force: true }));

const write = (path, text) => {
	mkdirSync(dirname(join(root, path)), { recursive: true });
	writeFileSync(join(root, path), text);
};
const shared = 'ergoptia.shared';
const catalogue = (file, text) => write(`${shared}/hotstrings/data/catalogue/${file}`, text);
const locale = (code, texts) =>
	write(`${shared}/core/i18n/data/locales/${code}.json`, JSON.stringify(texts));

write(
	'package.json',
	JSON.stringify({ imports: { '#paths': './paths.cjs', '#products': './products.cjs' } })
);
write('paths.cjs', "exports.abs = (...parts) => require('node:path').join(__dirname, ...parts);\n");
write(
	'products.cjs',
	'exports.fillCatalogue = (texts) => Object.fromEntries(Object.entries(texts)' +
		".map(([key, text]) => [key, text.replaceAll('{@app}', 'App')]));\n"
);
locale('en', { a: 'Other', b: 'Not on {@app} : é' });
locale('fr', { a: 'Autre', b: 'Pas sur {@app} : é' });
locale('de', { b: 'Nicht auf {@app} : é' });

process.chdir(root);
const files = await loadServerModule('driver-files.server.js');
const hotstrings = await loadServerModule('hotstring-catalogue.server.js', {
	'./driver-files.server.js': { repoPaths: files.repoPaths }
});
process.chdir(home);

test('readJson reads UTF-8 and fails on malformed input', () => {
	write('data.json', '{"é": [1]}');
	assert.deepEqual(files.readJson(join(root, 'data.json')), { é: [1] });
	write('bad.json', '{');
	assert.throws(() => files.readJson(join(root, 'bad.json')), SyntaxError);
});

test('readLocale fills the product names and sets French spaces only', () => {
	assert.equal(files.readLocale('en').b, 'Not on App : é');
	assert.equal(files.readLocale('fr').b, `Pas sur App${NBSP}: é`);
	assert.equal(files.readLocale('de').b, 'Nicht auf App : é');
});

test('appText finds a text by its English words', () => {
	assert.equal(files.appText('Anything'), 'Anything');
	assert.equal(files.appText('Anything', 'en'), 'Anything');
	assert.equal(files.appText('Not on App : é', 'fr'), `Pas sur App${NBSP}: é`);
	assert.equal(files.appText('Not on App : é', 'de'), 'Nicht auf App : é');
	assert.throws(() => files.appText('Missing', 'fr'), {
		message: 'site: the app has no text « Missing »'
	});
});

const meta = (order, sections = '') =>
	`[_meta]\nsections_order = ${JSON.stringify(order)}\n${sections}`;
const title = (id, fr, en) => `[_meta.sections.${id}]\nfr = "${fr}"\n${en ? `en = "${en}"\n` : ''}`;
const entries = (id, ...pairs) =>
	pairs.map(([trigger, output]) => `[[${id}]]\n"${trigger}" = { output = "${output}" }\n`).join('');

const INDEX = [
	'[languages]',
	'order = ["fr", "en", "de", "xx"]',
	'[languages.fr]',
	'locale = "fr_FR"',
	'categories_order = ["autocorrection", "magickey"]',
	'[languages.en]',
	'locale = "en_US"',
	'categories_order = ["magickey"]',
	'[languages.de]',
	'locale = "de_DE"'
].join('\n');

test('every family, the neutral file then its language packs', () => {
	assert.equal(hotstrings.HOTSTRINGS_ROOT, join(root, shared, 'hotstrings/data/catalogue'));
	catalogue('_index.toml', INDEX);
	catalogue(
		'autocorrection.toml',
		meta(
			['two', '-', 'elsewhere', 'one'],
			title('one', 'Un : é', 'One') + title('two', 'Deux : é')
		) +
			entries('one', ['a', 'A'], ['b', 'B']) +
			entries('two', ['é', 'É'])
	);
	catalogue('fr/autocorrection.toml', meta([]));
	catalogue('magickey.toml', '');
	catalogue('fr/magickey.toml', meta(['s'], title('s', 'S', 'S')) + entries('s', ['x★', '']));
	catalogue('en/magickey.toml', meta([]));
	const family = (id, category, pack, lang, count, sections) => ({
		id,
		category,
		pack,
		lang,
		count,
		sections
	});
	assert.deepEqual(hotstrings.hotstringFamilies(), [
		family('autocorrection', 'autocorrection', null, null, 3, [
			{
				id: 'two',
				label: `Deux${NBSP}: é`,
				labelEn: 'Deux : é',
				lang: null,
				entries: [['é', 'É']]
			},
			{
				id: 'one',
				label: `Un${NBSP}: é`,
				labelEn: 'One',
				lang: null,
				entries: [
					['a', 'A'],
					['b', 'B']
				]
			}
		]),
		family('fr-autocorrection', 'autocorrection', 'fr', 'fr_FR', 0, []),
		family('magickey', 'magickey', null, null, 0, []),
		family('fr-magickey', 'magickey', 'fr', 'fr_FR', 1, [
			{ id: 's', label: 'S', labelEn: 'S', lang: 'fr_FR', entries: [['x★', '']] }
		]),
		family('en-magickey', 'magickey', 'en', 'en_US', 0, [])
	]);
});

test('an index without languages lists the neutral files alone', () => {
	catalogue('_index.toml', '');
	assert.deepEqual(
		hotstrings.hotstringFamilies().map(({ id }) => id),
		['autocorrection', 'magickey']
	);
});

test('a file the page would print with a gap stops the build', () => {
	catalogue('_index.toml', '');
	const refuses = (text, message) => {
		catalogue('autocorrection.toml', text);
		assert.throws(() => hotstrings.hotstringFamilies(), { message });
	};
	const missing = 'autocorrection.toml: sections missing from sections_order: ';
	refuses(entries('one', ['a', 'A']) + entries('two', ['a', 'A']), `${missing}one, two`);
	refuses(meta(['-']) + entries('"-"', ['a', 'A']), `${missing}-`);
	const noTitle = 'autocorrection.toml: section one has no French title';
	refuses(meta(['one']) + entries('one', ['a', 'A']), noTitle);
	refuses(meta(['one'], title('other', 'x')) + entries('one', ['a', 'A']), noTitle);
	refuses(meta(['one'], '[_meta.sections.one]\nen = "x"\n') + entries('one', ['a', 'A']), noTitle);
	const noOutput = 'autocorrection.toml: one entry t has no output';
	for (const entry of ['{ output = 1 }', '{}', '"text"'])
		refuses(meta(['one'], title('one', 'x')) + `[[one]]\nt = ${entry}\n`, noOutput);
});
