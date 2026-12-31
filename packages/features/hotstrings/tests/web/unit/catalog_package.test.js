// packages/features/hotstrings/tests/web/unit/catalog_package.test.js

/**
 * ==============================================================================
 * MODULE: Hotstring Catalog Package Tests
 * DESCRIPTION:
 * What @ergopti/hotstrings-catalog gives to a program that is none of Ergopti's
 * engines: every shipped section with the license it is under, and hotstrings as
 * plain text. The packed package itself is installed by test-package-tarballs.cjs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createCatalog } from '../../../src/node/catalog.js';
import { readCatalogueFile, repoPaths } from './repo.js';

const { parse } = createRequire(import.meta.url)('smol-toml');
const PACKAGE = fileURLToPath(new URL('../../../', import.meta.url));
const NODE_ENTRY = fileURLToPath(new URL('../../../src/node/', import.meta.url));
const readJson = (folder, file) => JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8'));

const { sections: licenses } = readJson(NODE_ENTRY, 'section_licenses.json');
const catalog = createCatalog({ root: path.join(PACKAGE, 'catalog'), parse, licenses });

/**
 * Opens a catalog of one family, planted in a temporary folder.
 * @param {object} t The test, which removes the folder.
 * @param {string} entries The TOML of its only section.
 * @returns {ReturnType<typeof createCatalog>}
 */
function plant(t, entries) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-catalog-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const folder = path.join(root, 'common', 'catalogue');
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(folder, '_index.toml'),
		'[menu]\ncategories_order = ["words"]\n[languages]\norder = []\n'
	);
	fs.writeFileSync(
		path.join(folder, 'words.toml'),
		`[_meta]\nsections_order = ["elsewhere", "here"]\n[[here]]\n${entries}\n`
	);
	return createCatalog({ root, parse, licenses: {} });
}

test('every section the browser gets from the catalog is listed, with as many hotstrings', () => {
	const index = readCatalogueFile('index.json');
	const counts = new Map(
		index.families.flatMap(({ id, sections }) =>
			sections.map((section) => [`${id}.${section.id}`, section.count])
		)
	);
	const listed = catalog.listSections();
	assert.ok(listed.length > 30);
	for (const { id, count } of listed) {
		assert.equal(count, counts.get(id), id);
		assert.equal(catalog.readSection(id).length, count, id);
	}
});

test('a section built from data of others says so, and no record is left without its section', () => {
	const listed = new Map(catalog.listSections().map((info) => [info.id, info]));
	for (const [id, { license, credit, url }] of Object.entries(licenses)) {
		assert.ok(listed.has(id), `${id} is in no catalog file`);
		assert.deepEqual(
			[listed.get(id).license, listed.get(id).credit, listed.get(id).url],
			[license, credit, url]
		);
	}
	const { license, credit, url } = listed.get('french_autocorrection.typos');
	assert.deepEqual([license, credit, url], ['MIT', 'Ergopti', null]);
});

test('each package names the licenses of what it ships, and its notice credits every source', () => {
	const notice = fs.readFileSync(path.join(NODE_ENTRY, 'NOTICE.txt'), 'utf8');
	for (const [id, { url }] of Object.entries(licenses)) {
		assert.ok(notice.includes(id), `NOTICE.txt does not name ${id}`);
		assert.ok(notice.includes(url.replace('https://', '')), `NOTICE.txt does not name ${url}`);
	}
	const spdx = new Set(['MIT', ...Object.values(licenses).map(({ license }) => license)]);
	const named = (file) => new Set(readJson(PACKAGE, file).license.split(' AND '));
	assert.deepEqual(named('package.json'), spdx);
	// The catalog also carries the TOML parser it reads its files with.
	assert.deepEqual(named('catalog/package.json'), new Set([...spdx, 'BSD-3-Clause']));
});

test('a language lists its own sections, null those of every language', () => {
	const french = catalog.listSections('fr');
	assert.ok(french.length > 10);
	assert.ok(french.every(({ language, title }) => language === 'fr' && title.fr && title.en));
	assert.ok(catalog.listSections(null).every(({ language }) => language === null));
	assert.throws(() => catalog.listSections('tlh'), /no section in « tlh »/);
	assert.throws(() => catalog.readSection('nothing'), /unknown section « nothing »/);
});

test('a hotstring is plain text and says when it fires', (t) => {
	const planted = plant(
		t,
		[
			'"a" = { output = "{U+2011}{{}x{}}", is_word = true, auto_expand = false, is_case_sensitive = false, conflicts = ["de"] }',
			'"B" = { output = "b", is_word = false, auto_expand = true, is_case_sensitive = true }',
			'"C" = { output = "c", is_word = false, auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true }'
		].join('\n')
	);
	// « elsewhere » is a rule a layout brings: it is ordered here and has no entry.
	assert.deepEqual(
		planted.listSections().map(({ id, count, title }) => [id, count, title]),
		[['words.here', 3, {}]]
	);
	const never = { conflicts: [] };
	assert.deepEqual(planted.readSection('words.here'), [
		{
			trigger: 'a',
			output: '\u2011{x}',
			wordStart: true,
			immediate: false,
			caseSensitive: false,
			conformCase: true,
			conflicts: ['de']
		},
		{
			trigger: 'B',
			output: 'b',
			wordStart: false,
			immediate: true,
			caseSensitive: false,
			conformCase: false,
			...never
		},
		{
			trigger: 'C',
			output: 'c',
			wordStart: false,
			immediate: true,
			caseSensitive: true,
			conformCase: false,
			...never
		}
	]);
});

test('an output that presses a key is refused, never given as text', (t) => {
	for (const output of ['a{Enter}', '{left 2}', String.raw`a\nb`]) {
		const entry = `"k" = { output = "${output}", is_word = true, auto_expand = true, is_case_sensitive = false }`;
		assert.throws(() => plant(t, entry).readSection('words.here'), /words\.here presses a key/);
	}
});

/** Lays the catalog out as the packer does: its files, then those its package.json includes. */
function install(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'installed-catalog-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const source = path.join(PACKAGE, 'catalog');
	fs.cpSync(source, root, { recursive: true });
	const { include } = readJson(source, 'package.json').publishConfig;
	for (const [target, owned] of Object.entries(include)) {
		const [, id, rest] = /^\{([^}]+)\}\/(.+)$/.exec(owned) ?? [];
		const from = id ? repoPaths.abs(id, ...rest.split('/')) : path.join(source, owned);
		fs.mkdirSync(path.dirname(path.join(root, target)), { recursive: true });
		fs.copyFileSync(from, path.join(root, target));
	}
	const { exports } = readJson(source, 'package.json').publishConfig;
	return import(pathToFileURL(path.join(root, exports['.'].default)).href);
}

test('the installed entry reads the files beside it as the repository does', async (t) => {
	const installed = await install(t);
	assert.deepEqual(installed.listSections(), catalog.listSections());
	assert.deepEqual(installed.listSections('fr'), catalog.listSections('fr'));
	const [{ id }] = catalog.listSections('fr');
	assert.deepEqual(installed.readSection(id), catalog.readSection(id));
	assert.throws(() => installed.readSection('nothing'), /unknown section « nothing »/);
});
