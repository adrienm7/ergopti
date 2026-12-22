// packages/features/hotstrings/tests/web/unit/catalogue.test.js

/**
 * The browser projection of the shipped catalogue: the committed files are
 * what the generator writes now (drift), every section keeps the default and
 * recommended state of its feature manifest row, and the adapter maps the
 * drivers' flags onto @ergopti/hotstrings-web's Hotstring and fails fast.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { parse } from 'smol-toml';
import {
	catalogueHotstrings,
	checkIndex,
	defaultSelection,
	familiesToLoad,
	familySections,
	loadCatalogue,
	matcherOptions
} from '../../../src/web/index.js';
import { CATALOGUE_DIR, MANIFEST_PATH, generator, readCatalogueFile } from './repo.js';

const INDEX = readCatalogueFile('index.json');
const familyFile = (id) => readCatalogueFile(INDEX.families.find((f) => f.id === id).file);

test('the committed projection is what the generator writes (npm run gen)', () => {
	const files = generator.build();
	const committed = fs.readdirSync(CATALOGUE_DIR).filter((name) => name.endsWith('.json'));
	assert.deepEqual(committed.sort(), [...files.keys()].sort());
	for (const [name, content] of files)
		assert.equal(fs.readFileSync(path.join(CATALOGUE_DIR, name), 'utf8'), content, name);
});

test('each family file is as large as the index says', () => {
	for (const family of INDEX.families)
		assert.equal(fs.statSync(path.join(CATALOGUE_DIR, family.file)).size, family.bytes, family.id);
});

test('every section keeps the state of its manifest row, read apart from the generator', () => {
	const rows = new Map();
	for (const row of parse(fs.readFileSync(MANIFEST_PATH, 'utf8')).features.hotstrings)
		for (const [group, list] of Object.entries(row))
			if (Array.isArray(list)) for (const entry of list) rows.set(`${group}.${entry.id}`, entry);
	let sections = 0;
	for (const family of INDEX.families)
		for (const section of family.sections) {
			const row = rows.get(`${family.id}.${section.id}`);
			assert.ok(row, `${family.id}.${section.id} has a manifest row`);
			assert.equal(section.defaultEnabled, row.default.enabled, section.id);
			assert.equal(section.recommended, row.recommended.enabled, section.id);
			sections += 1;
		}
	assert.ok(sections > 0);
});

test('the default and recommended selections follow the family and section switches', () => {
	for (const mode of ['default', 'recommended']) {
		const field = mode === 'default' ? 'defaultEnabled' : 'recommended';
		const expected = INDEX.families.flatMap((f) =>
			f[field] ? f.sections.filter((s) => s[field]).map((s) => `${f.id}.${s.id}`) : []
		);
		assert.deepEqual([...defaultSelection(INDEX, mode)], expected, mode);
	}
	assert.ok(defaultSelection(INDEX, 'recommended').size > 0);
	assert.throws(() => defaultSelection(INDEX, 'all'), RangeError);
});

test('the matcher options are the drivers’ default end characters and magic key', () => {
	const options = matcherOptions(INDEX);
	assert.equal(options.magicKey, INDEX.marker);
	for (const terminator of INDEX.terminators)
		for (const char of terminator.chars) {
			assert.ok(options.terminators.includes(char), JSON.stringify(char));
			assert.equal(options.consumed.includes(char), terminator.consume, JSON.stringify(char));
		}
});

test('every shipped rule maps onto a Hotstring with the drivers’ flags', () => {
	const { flags } = INDEX;
	for (const family of INDEX.families) {
		const document = familyFile(family.id);
		const list = catalogueHotstrings(
			INDEX,
			{ [family.id]: document },
			familySections(INDEX, family.id)
		);
		const rows = family.sections.flatMap((s) => document.sections[s.id]);
		assert.equal(list.length, rows.length, family.id);
		list.forEach((hotstring, i) => {
			const [trigger, , bits] = rows[i];
			assert.equal(hotstring.trigger, trigger);
			assert.equal(hotstring.expand, bits & flags.auto ? 'immediate' : 'terminator');
			assert.equal(hotstring.wordStart, (bits & flags.word) !== 0);
			assert.equal(hotstring.caseSensitive, (bits & flags.strict) !== 0);
			const literal = (bits & flags.caseSensitive) !== 0 && (bits & flags.strict) === 0;
			assert.equal(hotstring.conformCase === false, literal);
			assert.equal(hotstring.finalResult === true, (bits & flags.final) !== 0);
			assert.equal(hotstring.terminator, 'echo');
			assert.equal(hotstring.tags[0], family.id);
			assert.ok(Number.isFinite(hotstring.priority));
		});
	}
});

test('a {U+XXXX} output becomes its character', () => {
	const tokenised = INDEX.families.flatMap((family) => {
		const document = familyFile(family.id);
		return family.sections.flatMap((s) =>
			document.sections[s.id]
				.filter((row) => /\{U\+[0-9A-F]+\}/i.test(row[1]))
				.map((row) => ({ family, section: s.id, row }))
		);
	});
	for (const { family, section, row } of tokenised) {
		const [hotstring] = catalogueHotstrings(INDEX, { [family.id]: familyFile(family.id) }, [
			`${family.id}.${section}`
		]).filter((h) => h.trigger === row[0]);
		assert.doesNotMatch(hotstring.output, /\{U\+/i, row[0]);
	}
});

test('loadCatalogue fetches only the families the selection needs', async () => {
	const selection = ['english_magickey.abbreviations'];
	assert.deepEqual(
		familiesToLoad(INDEX, selection).map((f) => f.id),
		['english_magickey']
	);
	const asked = [];
	const list = await loadCatalogue(INDEX, selection, async (file) => {
		asked.push(file);
		return readCatalogueFile(file);
	});
	assert.deepEqual(asked, ['english_magickey.json']);
	assert.ok(list.length > 0 && list.every((h) => h.tags[1] === selection[0]));
});

test('invalid input fails fast', async () => {
	assert.throws(() => checkIndex({ format: 0 }), TypeError);
	assert.throws(() => familiesToLoad(INDEX, ['nope.section']), RangeError);
	assert.throws(() => familiesToLoad(INDEX, ['autocorrection.nope']), RangeError);
	assert.throws(() => familiesToLoad(INDEX, ['autocorrection']), RangeError);
	assert.throws(
		() => catalogueHotstrings(INDEX, {}, ['english_magickey.abbreviations']),
		RangeError
	);
	const stale = { ...familyFile('english_magickey'), sections: { abbreviations: [] } };
	assert.throws(
		() =>
			catalogueHotstrings(INDEX, { english_magickey: stale }, ['english_magickey.abbreviations']),
		TypeError
	);
	await assert.rejects(loadCatalogue(INDEX, [], null), TypeError);
});
