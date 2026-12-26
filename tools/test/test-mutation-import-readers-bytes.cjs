// tools/test/test-mutation-import-readers-bytes.cjs

/**
 * ==============================================================================
 * MODULE: Import Byte Decoding Test
 * DESCRIPTION:
 * Hands the import library the bytes each tool writes and reads the text a
 * reader gets: UTF-8 with or without its mark, UTF-16 both orders,
 * Windows-1252, and archives.
 *
 * ROOT CAUSE ENCODED:
 * A wrong decoder turns every accent of an export into another character, and
 * nothing fails: the user finds it when the hotstring types it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadReaders, plain } = require('./support/mutation-import-readers.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const { shared } = require('../lib/paths.cjs');

const fflate = loadCjsModule(shared('ui', 'vendor', 'fflate.umd.js'));
const { parts, Import } = loadReaders();
const decode = (bytes) => plain(Import.decodeText(new Uint8Array(bytes)));
const reads = (bytes, text, replaced = false) =>
	assert.deepEqual(decode(bytes), { text, replaced }, `[${bytes}]`);

// ====================================
// ======= 1/ Encodings ===============
// ====================================

reads([], '');
reads([0x41, 0xc3, 0xa9], 'Aé');
reads([0xef, 0xbb, 0xbf, 0x41], 'A');
reads([0xef, 0xbb, 0xbf], '');
reads([0xff, 0xfe, 0x41, 0x00, 0xe9, 0x00], 'Aé');
reads([0xff, 0xfe], '');
reads([0xfe, 0xff, 0x00, 0x41, 0x00, 0xe9], 'Aé');
reads([0xfe, 0xff], '');
reads([0x41, 0xe9, 0x20, 0x80], 'Aé €', true);
reads([0xef, 0xbb, 0xbf, 0xe9], 'é', true);

// A mark is only a mark when every byte of it is there, at the start.
for (const bytes of [[0xff], [0xfe], [0xef], [0xef, 0xbb]]) {
	const text = new TextDecoder('windows-1252').decode(new Uint8Array(bytes));
	reads(bytes, text, true);
}
reads([0xff, 0x41], 'ÿA', true);
reads([0x41, 0xfe], 'Aþ', true);
reads([0xfe, 0x41], 'þA', true);
reads([0x41, 0xff], 'Aÿ', true);
reads([0xef, 0x41, 0xbf, 0x42], 'ïA¿B', true);
reads([0x41, 0xbb, 0xbf, 0x42], 'A»¿B', true);
reads([0xef, 0xbb, 0x41, 0x42], 'ï»AB', true);
// U+F000 to U+FFFF start with the byte EF and are no mark.
reads([0xef, 0xbc, 0x81], '！');
reads([0xef, 0xbb, 0xbc], '\ufefc');

// ====================================
// ======= 2/ Files of a source =======
// ====================================

const latin = new Uint8Array([0x63, 0x61, 0x66, 0xe9]);
const source = Import.makeSource('export.CSV', [{ path: 'export.CSV', bytes: latin }]);
const [file] = source.files;
assert.deepEqual(plain([source.name, file.name, file.extension, file.replaced, file.text]), [
	'export.CSV',
	'export.CSV',
	'csv',
	true,
	'café'
]);
const nested = Import.makeSource('folder', [
	{ path: 'a.b/.hidden', bytes: latin },
	{ path: 'a.b/noext', bytes: new Uint8Array([0x41]) }
]).files;
assert.deepEqual(
	plain(nested.map((entry) => [entry.name, entry.extension, entry.text, entry.replaced])),
	[
		['.hidden', '', 'café', true],
		['noext', '', 'A', false]
	]
);

// ====================================
// ======= 3/ Archives ================
// ====================================

assert.equal(parts.isZip(new Uint8Array([0x50, 0x4b, 0x03, 0x04, 9])), true);
for (const bytes of [[], [0x50, 0x4b], [0x50, 0x4b, 0x03, 0x05], [0x50, 0x4b, 0x05, 0x06]])
	assert.equal(parts.isZip(new Uint8Array(bytes)), false, `[${bytes}]`);

const archive = fflate.zipSync({
	'z.txt': new Uint8Array([0x7a]),
	'dir/': new Uint8Array(),
	'__MACOSX/z.txt': new Uint8Array([0]),
	'dir/a.txt': new Uint8Array([0x61])
});
const unzipped = Import.makeSource('pack.zip', [{ path: 'pack.zip', bytes: archive }]);
assert.deepEqual(
	plain(unzipped.files.map((entry) => [entry.path, entry.text])),
	[
		['dir/a.txt', 'a'],
		['z.txt', 'z']
	],
	'folders and the resource copies of macOS are not files of the export'
);
assert.throws(
	() => Import.makeSource('cut.zip', [{ path: 'cut.zip', bytes: archive.slice(0, 40) }]),
	'a truncated archive is refused'
);
const two = Import.makeSource('folder', [
	{ path: 'pack.zip', bytes: archive },
	{ path: 'b.txt', bytes: latin }
]);
assert.deepEqual(
	plain(two.files.map((entry) => entry.path)),
	['pack.zip', 'b.txt'],
	'an archive inside a folder is not opened'
);

console.log('ok - import byte decoding');
