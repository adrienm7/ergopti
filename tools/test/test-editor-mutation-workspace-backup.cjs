// tools/test/test-editor-mutation-workspace-backup.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Workspace Backup Archive Tests
 * DESCRIPTION:
 * Runs the package's workspace.js in this realm and checks
 * the backup archive and the ZIP reader, on archives written field by field.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const zlib = require('node:zlib');
const { W, Zip, refusal, badBackup } = require('./lib/editor-mutation-workspace-fixtures.cjs');
const {
	localRecord,
	centralRecord,
	endRecord,
	entry,
	archive
} = require('./lib/editor-mutation-workspace-zip.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor workspace backup tests');

// =====================================
// =====================================
// ======= 1/ The backup archive =======
// =====================================
// =====================================

const read = (bytes) => W.readArchive(bytes);

test('the backup holds one file per tab, a repeated id numbered', async () => {
	const out = W.backup([
		{ id: 'a-2', text: 'first' },
		{ id: 'a', text: 'second' },
		{ id: 'a', text: 'é third' },
		{ id: 'b', text: 'fourth' },
		{ id: 'a', text: 'fifth' }
	]);
	assert.equal(out.filename, 'ergopti-studio-layouts.zip');
	assert.deepEqual(await read(out.bytes), [
		{ name: 'a-2.toml', text: 'first' },
		{ name: 'a.toml', text: 'second' },
		{ name: 'a-3.toml', text: 'é third' },
		{ name: 'b.toml', text: 'fourth' },
		{ name: 'a-4.toml', text: 'fifth' }
	]);
});

test('stored and deflated layouts are read in archive order, others skipped', async () => {
	const bytes = archive([
		entry('folder/', ''),
		entry('x.toml/', ''),
		entry('notes.txt', 'no'),
		// Neither a skipped entry's flags nor its method matter.
		entry('secret.bin', 'no', { flags: 1, method: 12 }),
		entry('deep/dir/one.toml', 'é = 1\n'.repeat(50), {
			method: 8,
			extra: Buffer.from('central extra'),
			comment: Buffer.from('a comment'),
			localExtra: Buffer.from('xx'),
			localName: Buffer.from('other-length-name')
		}),
		// Bit 11 declares a UTF-8 name: it is not the encryption bit.
		entry('Été.KeyLayout', '\uFEFF<keyboard/>', { flags: 0x0800 })
	]);
	assert.deepEqual(await read(bytes), [
		{ name: 'one.toml', text: 'é = 1\n'.repeat(50) },
		{ name: 'Été.KeyLayout', text: '<keyboard/>' }
	]);
});

test('an archive inside a larger buffer is read from its own bytes', async () => {
	const zip = archive([entry('a.toml', 'a')]);
	const around = new Uint8Array(zip.length + 20);
	around.set(zip, 7);
	assert.deepEqual(await read(around.subarray(7, 7 + zip.length)), [{ name: 'a.toml', text: 'a' }]);
});

test('the end record is the last one, behind a comment of at most 65535 bytes', async () => {
	assert.deepEqual(await read(archive([])), []);
	// A layout that holds the end signature does not end the archive.
	const tricky = 'PK\u0005\u0006' + ' '.repeat(30);
	assert.deepEqual(await read(archive([entry('a.toml', tricky)])), [
		{ name: 'a.toml', text: tricky }
	]);
	const comment = Buffer.alloc(65535, 0x20);
	assert.deepEqual(await read(archive([entry('a.toml', 'a')], { comment })), [
		{ name: 'a.toml', text: 'a' }
	]);
	const overlong = new Uint8Array(
		Buffer.concat([Buffer.from(archive([], { comment })), Buffer.from(' ')])
	);
	await assert.rejects(read(overlong), badBackup('end_of_central_directory'));
	for (const bytes of [new Uint8Array(0), new Uint8Array(10), new Uint8Array(100)])
		await assert.rejects(read(bytes), badBackup('end_of_central_directory'));
});

test('a central directory that does not read is refused', async () => {
	const one = [entry('a.toml', 'a')];
	await assert.rejects(read(archive(one, { count: 2 })), badBackup('central[1]'));
	await assert.rejects(read(archive(one, { offset: 100000 })), badBackup('central[0]'));
	// An offset that leaves less than a record before the end of the file.
	const near = archive(one).length - 2;
	await assert.rejects(read(archive(one, { offset: near })), badBackup('central[0]'));
	await assert.rejects(
		read(archive([entry('a.toml', 'a', { signature: 0x02014b51 })])),
		badBackup('central[0]')
	);
	const latin1 = entry('a.toml', 'a', { name: Buffer.from([0xe9, 0x2e, 0x74]) });
	await assert.rejects(read(archive([latin1])), badBackup('central[0].name'));
});

test('a layout that does not read is refused by its name', async () => {
	const bad = async (over, text = 'abc') =>
		assert.rejects(
			read(archive([entry('d/a.toml', text, over)])),
			badBackup('d/a.toml'),
			JSON.stringify(over)
		);
	await bad({ flags: 1 });
	await bad({ local: 100000 });
	// Too near the end of the file to hold a local header.
	await bad({ local: archive([entry('d/a.toml', 'abc')]).length - 2 });
	await bad({ localSignature: 0x04034b51 });
	await bad({ packed: 100000 });
	await bad({ size: 4 });
	await bad({ crc: 1 });
	// A method the reader does not know, even over a readable deflate stream.
	await bad({ method: 12 });
});

/** An archive whose end record comes first, with what it points to in its comment. */
function trailing(count, offset, tail) {
	return new Uint8Array(endRecord(count, offset, tail));
}

test('records are read up to the last byte of the file', async () => {
	// A nameless central record as the last bytes: nothing to open.
	const nameless = entry('', '');
	assert.deepEqual(await read(trailing(1, 22, centralRecord(nameless, 0))), []);
	// An empty layout whose local header ends the file.
	const empty = entry('a.toml', '', { localName: Buffer.alloc(0) });
	const central = centralRecord(empty, 0);
	const local = localRecord(empty);
	const at = 22 + central.length;
	const bytes = trailing(1, 22, Buffer.concat([centralRecord(empty, at), local]));
	assert.deepEqual(await read(bytes), [{ name: 'a.toml', text: '' }]);
});

test('data declared past the end of the file is refused, however well it checks', async () => {
	const item = entry('a.toml', 'abc', { packed: 8 });
	const length = centralRecord(item, 0).length;
	const tail = Buffer.concat([
		centralRecord(item, 22 + length),
		localRecord(item),
		Buffer.from('abc')
	]);
	await assert.rejects(read(trailing(1, 22, tail)), badBackup('a.toml'));
});

test('a browser without a decompressor refuses a deflated layout only', async () => {
	const { DecompressionStream } = globalThis;
	const deflated = archive([entry('a.toml', 'aaaa', { method: 8 })]);
	const plain = archive([entry('a.toml', 'aaaa')]);
	try {
		delete globalThis.DecompressionStream;
		await assert.rejects(read(deflated), refusal('backup_deflate_unsupported', 'a.toml'));
		assert.deepEqual(await read(plain), [{ name: 'a.toml', text: 'aaaa' }]);
	} finally {
		globalThis.DecompressionStream = DecompressionStream;
	}
});

test('the CRC the fixtures use is the one the editor writes', () => {
	assert.equal(Zip.crc32(Buffer.from('abc')), zlib.crc32('abc'));
});

// =========================
// =========================

run();
