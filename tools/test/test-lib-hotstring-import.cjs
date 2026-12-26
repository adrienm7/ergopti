// tools/test/test-lib-hotstring-import.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Entries Test
 * DESCRIPTION:
 * Reads a planted file and a planted folder into the entries of one source, and
 * loads the import library with and without the remap readers.
 *
 * ROOT CAUSE ENCODED:
 * An importer reads what these entries name. A hidden file left out, or a path
 * written with the host's separator, imports nothing on one system only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const library = require('../lib/hotstrings/hotstring-import.cjs');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-entries-'));
try {
	const source = path.join(root, 'phrases');
	for (const [file, bytes] of Object.entries({
		'b.txt': [0xff, 0x00, 0x41],
		'a/z.txt': [1],
		'a/.y.json': [2],
		'a/deep/x': [3],
		'.hidden': []
	})) {
		fs.mkdirSync(path.join(source, path.dirname(file)), { recursive: true });
		fs.writeFileSync(path.join(source, file), Buffer.from(bytes));
	}
	const plain = ({ name, entries }) => [
		name,
		entries.map((entry) => [entry.path, [...entry.bytes]])
	];
	const read = fs.readdirSync;
	// The order of a listing is the file system's: the entries have their own.
	fs.readdirSync = (...args) => read(...args).reverse();
	try {
		assert.deepEqual(plain(library.readEntries(source)), [
			'phrases',
			[
				['.hidden', []],
				['a/.y.json', [2]],
				['a/deep/x', [3]],
				['a/z.txt', [1]],
				['b.txt', [0xff, 0x00, 0x41]]
			]
		]);
	} finally {
		fs.readdirSync = read;
	}
	const single = library.readEntries(path.join(source, 'b.txt'));
	assert.deepEqual(plain(single), ['b.txt', [['b.txt', [0xff, 0x00, 0x41]]]]);
	for (const { bytes } of [...single.entries, ...library.readEntries(source).entries])
		assert.equal(bytes.constructor, Uint8Array, 'a page has byte arrays, not Node buffers');
	if (process.platform !== 'win32') {
		fs.symlinkSync(path.join(root, 'nowhere'), path.join(source, 'link'));
		assert.equal(library.readEntries(source).entries.length, 5, 'a link is not followed');
	}
	assert.throws(() => library.readEntries(path.join(root, 'absent')), { code: 'ENOENT' });
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

const scripts = library.scripts();
assert.equal(new Set(scripts).size, scripts.length, 'no script is loaded twice');
for (const script of scripts)
	assert.ok(fs.statSync(path.join(library.UI, script)).isFile(), script);
for (const folder of [
	'hotstring_import/adapters/parts',
	'hotstring_import/adapters',
	'remap_import/adapters'
]) {
	const listed = scripts.filter((script) => path.posix.dirname(script) === folder);
	const present = fs
		.readdirSync(path.join(library.UI, folder))
		.filter((name) => /\.js$/.test(name));
	assert.deepEqual(
		listed,
		present.sort().map((name) => `${folder}/${name}`),
		folder
	);
}
const alone = library.load();
const { Import, Remap, catalog } = library.loadAll();
assert.ok(Object.keys(alone).length > 0);
assert.deepEqual(Object.keys(Import), Object.keys(alone), 'both load the same library');
assert.equal(typeof Remap.catalogue, 'function');
assert.ok(Object.keys(catalog).length > 0, 'the remap rules are read');
console.log('[OK] hotstring import entries: every file of a source, in one order, as bytes.');
