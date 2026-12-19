// packages/layout/layouts/tests/common/unit/catalog.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Catalogue Tests
 * DESCRIPTION:
 * Checks the shape of the layout data this package publishes, from the
 * package folder alone:
 * 1. index.json names exactly the layout folders of catalog/common, and each
 *    file an entry lists exists with the size it records;
 * 2. every layout folder holds its .keylayout and its meta.toml;
 * 3. every Ergopti source and every KLA export parses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { parse: parseToml } = require('smol-toml');

const PACKAGE_DIR = path.resolve(__dirname, '..', '..', '..');
const COMMON = path.join(PACKAGE_DIR, 'catalog', 'common');
const WEB = path.join(PACKAGE_DIR, 'catalog', 'platforms', 'web');

const index = JSON.parse(fs.readFileSync(path.join(COMMON, 'index.json'), 'utf8'));
const folders = fs
	.readdirSync(COMMON, { withFileTypes: true })
	.filter((entry) => entry.isDirectory())
	.map((entry) => entry.name)
	.sort();

test('index.json names exactly the layout folders', () => {
	assert.deepEqual(index.layouts.map((layout) => layout.id).sort(), folders);
	for (const layout of index.layouts) {
		const file = path.join(COMMON, layout.file);
		assert.ok(fs.existsSync(file), `${layout.id}: ${layout.file} is missing`);
		assert.equal(fs.statSync(file).size, layout.size, `${layout.id}: size differs`);
		for (const entry of layout.extension?.files || []) {
			const listed = path.join(COMMON, entry.file);
			assert.ok(fs.existsSync(listed), `${layout.id}: ${entry.file} is missing`);
			assert.equal(fs.statSync(listed).size, entry.size, `${entry.file}: size differs`);
		}
	}
});

test('every layout folder holds its .keylayout and meta.toml', () => {
	for (const id of folders) {
		assert.ok(fs.existsSync(path.join(COMMON, id, `${id}.keylayout`)), `${id}: no .keylayout`);
		parseToml(fs.readFileSync(path.join(COMMON, id, 'meta.toml'), 'utf8'));
	}
});

test('every Ergopti source parses as TOML', () => {
	const sources = folders.flatMap((id) => {
		const dir = path.join(COMMON, id, 'sources');
		return fs.existsSync(dir) ? fs.readdirSync(dir).map((name) => path.join(dir, name)) : [];
	});
	assert.ok(sources.length >= 3, `only ${sources.length} sources found`);
	for (const file of sources) {
		assert.ok(file.endsWith('.toml'), `${file} is not a .toml source`);
		parseToml(fs.readFileSync(file, 'utf8'));
	}
});

test('every KLA export the site serves parses as JSON', () => {
	const files = ['kla_iso', 'kla_ergodox'].flatMap((board) =>
		fs
			.readdirSync(path.join(WEB, board), { recursive: true })
			.filter((name) => name.endsWith('.json'))
			.map((name) => path.join(WEB, board, name))
	);
	assert.ok(files.length >= 40, `only ${files.length} KLA exports found`);
	for (const file of files) JSON.parse(fs.readFileSync(file, 'utf8'));
});
