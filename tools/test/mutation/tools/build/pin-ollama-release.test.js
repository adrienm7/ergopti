// tools/test/mutation/tools/build/pin-ollama-release.test.js

/**
 * ==============================================================================
 * MODULE: Ollama Release Pin Tool Unit Tests
 * DESCRIPTION:
 * pin-ollama-release.cjs on tiny zip and tar archives built in the test: the
 * zip directory reader, the tar counter, the measure, the pin comparison and
 * the command line. Nothing is downloaded.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import zlib from 'node:zlib';
import harness from './lib/linux-release-harness.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const require = createRequire(import.meta.url);
const { BUILD, load, tmp } = harness;
const pinTool = require(path.join(BUILD, 'macos/managed-ollama/pin-ollama-release.cjs'));

const sha = (bytes) => createHash('sha256').update(bytes).digest('hex');

// ===================================
// ======= 1/ Zip fixtures ===========
// ===================================

/**
 * A zip holding only a central directory and its end record.
 * @param {{name: string, size: number, extra?: number, note?: number}[]} entries
 * @param {{prefix?: number, comment?: number, patch?: (end: Buffer) => void,
 *   patchDirectory?: (directory: Buffer) => Buffer}} [options]
 */
function zip(entries, { prefix = 4, comment = 0, patch, patchDirectory } = {}) {
	let directory = Buffer.concat(
		entries.map(({ name, size, extra = 0, note = 0 }) => {
			const head = Buffer.alloc(46);
			head.writeUInt32LE(0x02014b50, 0);
			head.writeUInt32LE(size, 24);
			head.writeUInt16LE(Buffer.byteLength(name), 28);
			head.writeUInt16LE(extra, 30);
			head.writeUInt16LE(note, 32);
			return Buffer.concat([head, Buffer.from(name), Buffer.alloc(extra + note, 0x2f)]);
		})
	);
	if (patchDirectory) directory = patchDirectory(directory);
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(entries.length, 10);
	end.writeUInt32LE(directory.length, 12);
	end.writeUInt32LE(prefix, 16);
	end.writeUInt16LE(comment, 20);
	patch?.(end);
	return Buffer.concat([Buffer.alloc(prefix, 1), directory, end, Buffer.alloc(comment, 0x63)]);
}

const ENTRIES = [
	{ name: 'dir/', size: 99 },
	{ name: 'dir/a', size: 1000, extra: 7, note: 3 },
	{ name: 'b', size: 5 }
];

const zipBytes = (t, bytes) =>
	pinTool.zipUnpackedBytes(path.join(tmp(t, { 'a.zip': bytes }), 'a.zip'));

test('a zip sums the sizes of its files, not its folders', (t) => {
	assert.equal(zipBytes(t, zip(ENTRIES)), 1005);
	assert.equal(zipBytes(t, zip([])), 0);
});

test('the end record is found behind the longest comment in a large file', (t) => {
	assert.equal(zipBytes(t, zip(ENTRIES, { comment: 65535, prefix: 70000 })), 1005);
	assert.equal(zipBytes(t, zip(ENTRIES, { comment: 3, prefix: 70000 })), 1005);
	// A record just at the start of the file.
	assert.equal(zipBytes(t, zip([], { prefix: 0 })), 0);
});

test('a file without an end record is refused', (t) => {
	for (const bytes of [Buffer.alloc(100), Buffer.alloc(10), Buffer.alloc(0)])
		assert.throws(() => zipBytes(t, bytes), {
			message: 'The zip archive has no end of central directory.'
		});
});

test('zip64 markers are refused', (t) => {
	const message = 'A zip64 archive is refused: its sizes are not in the central directory.';
	for (const patch of [
		(end) => end.writeUInt16LE(0xffff, 10),
		(end) => end.writeUInt32LE(0xffffffff, 12),
		(end) => end.writeUInt32LE(0xffffffff, 16)
	])
		assert.throws(() => zipBytes(t, zip(ENTRIES, { patch })), { message });
	assert.throws(() => zipBytes(t, zip([{ name: 'a', size: 0xffffffff }])), {
		message: 'A zip64 entry is refused.'
	});
});

test('a directory reaching past its end record is refused', (t) => {
	for (const prefix of [4, 70000])
		assert.throws(
			() =>
				zipBytes(t, zip(ENTRIES, { prefix, patch: (end) => end.writeUInt32LE(prefix + 1, 16) })),
			{ message: 'The zip central directory overruns its archive.' }
		);
});

test('a malformed directory is refused at the failing entry', (t) => {
	const malformed = (index) => ({
		message: `The zip central directory entry ${index} is malformed.`
	});
	const signature = (d) => (d.writeUInt32LE(0, 0), d);
	assert.throws(() => zipBytes(t, zip(ENTRIES, { patchDirectory: signature })), malformed(0));
	const count = (end) => end.writeUInt16LE(4, 10);
	assert.throws(() => zipBytes(t, zip(ENTRIES, { patch: count })), malformed(3));
	const cut = (d) => d.subarray(0, 45);
	assert.throws(() => zipBytes(t, zip([ENTRIES[2]], { patchDirectory: cut })), malformed(0));
	// Forty-six bytes are a whole entry without a name.
	assert.equal(zipBytes(t, zip([{ name: '', size: 8 }])), 8);
	const fewer = (end) => end.writeUInt16LE(2, 10);
	assert.throws(() => zipBytes(t, zip(ENTRIES, { patch: fewer })), {
		message: 'The zip central directory size disagrees with its entries.'
	});
});

/** The tool with a fake filesystem. */
const withFs = (overrides) =>
	load('macos/managed-ollama/pin-ollama-release.cjs', {
		main: false,
		fakes: { 'node:fs': { ...fs, ...overrides } }
	}).exports;

test('short reads are continued and the file is closed', (t) => {
	const file = path.join(tmp(t, { 'a.zip': zip(ENTRIES) }), 'a.zip');
	let closed = 0;
	const tool = withFs({
		readSync: (fd, data, offset, length, position) =>
			fs.readSync(fd, data, offset, Math.min(length, 7), position),
		closeSync: (fd) => (closed++, fs.closeSync(fd))
	});
	assert.equal(tool.zipUnpackedBytes(file), 1005);
	assert.equal(closed, 1);
});

test('a range past the real end is refused', (t) => {
	const file = path.join(tmp(t, { 'a.zip': zip(ENTRIES) }), 'a.zip');
	const tool = withFs({ fstatSync: (fd) => ({ size: fs.fstatSync(fd).size + 1 }) });
	assert.throws(() => tool.zipUnpackedBytes(file), {
		message: 'The archive ended before a range it declares.'
	});
});

// ===================================
// ======= 2/ Tar fixtures ===========
// ===================================

/**
 * One tar header.
 * @param {string} type Type flag.
 * @param {number|Buffer} size Size, or the raw 12-byte field.
 * @param {(header: Buffer) => void} [patch] Runs after the checksum.
 */
function header(type, size, patch) {
	const block = Buffer.alloc(512);
	block.write('name', 0);
	if (Buffer.isBuffer(size)) size.copy(block, 124);
	else block.write(`${size.toString(8).padStart(11, '0')}\0`, 124);
	if (type) block.write(type, 156);
	block.fill(' ', 148, 156);
	const sum = block.reduce((total, byte) => total + byte, 0);
	block.write(`${sum.toString(8).padStart(6, '0')}\0 `, 148);
	patch?.(block);
	return block;
}

const data = (bytes) => {
	const block = Buffer.alloc(Math.ceil(bytes.length / 512) * 512);
	bytes.copy(block);
	return block;
};
const file = (size, type = '0') => [header(type, size), data(Buffer.alloc(size, 7))];
const END = Buffer.alloc(1024);
const record = (key, value) => {
	const body = ` ${key}=${value}\n`;
	let length = body.length + 1;
	while (String(length).length + body.length !== length) length++;
	return `${length}${body}`;
};
const pax = (type, ...records) => {
	const body = Buffer.from(records.join(''));
	return [header(type, body.length), data(body)];
};

/** Counts a tar given as blocks, optionally in small chunks. */
function count(blocks, chunk = Infinity) {
	const counter = new pinTool.TarCounter();
	const bytes = Buffer.concat(blocks.flat());
	for (let at = 0; at < bytes.length; at += chunk) counter.push(bytes.subarray(at, at + chunk));
	return counter.result();
}

test('regular and contiguous files are summed, in chunks of any size', () => {
	const blocks = [file(600), file(5, '\0'), file(512, '7'), file(0), END];
	for (const chunk of [Infinity, 1, 511, 512, 513, 700])
		assert.equal(count(blocks, chunk), 1117, `chunk ${chunk}`);
});

test('folders and links hold no data blocks', () => {
	const blocks = [header('5', 4096), header('2', 10), header('1', 512), file(3), END];
	assert.equal(count(blocks), 3);
});

test('a pax size replaces the next header size only', () => {
	const body = Buffer.alloc(1000, 1);
	const big = [header('0', 0), data(body)];
	assert.equal(
		count([pax('x', record('path', 'p'), record('size', 1000)), big, file(3), END]),
		1003
	);
	assert.equal(count([pax('x', record('size', 1000)), big, file(3), END], 100), 1003);
	// The override is spent even on a folder.
	assert.equal(count([pax('x', record('size', 1000)), header('5', 0), file(3), END]), 3);
});

test('a pax size zero and a record without size', () => {
	assert.equal(count([pax('x', record('size', 0)), header('0', 512), file(3), END]), 3);
	assert.equal(count([pax('x', record('path', 'abc')), file(3), END]), 3);
	assert.equal(count([pax('x', record('comment', 'a=b')), file(3), END]), 3);
});

test('a record ends before the next one, and an empty key is a record', () => {
	const big = [header('0', 0), data(Buffer.alloc(1000, 1))];
	const records = pax('x', record('size', 1000), record('path', 'p'));
	assert.equal(count([records, big, END]), 1000);
	assert.equal(count([pax('x', record('', 'v')), file(3), END]), 3);
});

test('an empty extended header cancels the previous one before the next file', () => {
	const blocks = [pax('x', record('size', 9)), header('x', 0), file(4), END];
	assert.equal(count(blocks), 4);
});

test('a global size holds for every later file, an extended one wins', () => {
	const two = [header('0', 0), data(Buffer.alloc(2, 1))];
	const nine = [header('0', 0), data(Buffer.alloc(9, 1))];
	assert.equal(count([pax('g', record('size', 2)), two, two, END]), 4);
	assert.equal(count([pax('g', record('size', 2)), pax('x', record('size', 9)), nine, END]), 9);
});

test('long name and link blocks are skipped with their data', () => {
	const long = Buffer.from('not a pax record');
	for (const type of ['L', 'K'])
		assert.equal(count([header(type, long.length), data(long), file(4), END], 200), 4);
});

test('an empty extended header is applied at once', () => {
	assert.equal(count([header('x', 0), file(4), END]), 4);
	assert.equal(count([header('L', 0), file(4), END]), 4);
});

test('the first zero block ends the stream', () => {
	assert.equal(count([file(4), Buffer.alloc(512), header('0', 9, (b) => (b[148] = 0x39))]), 4);
	assert.throws(() => count([file(4)]), {
		message: 'The tar stream ended before its end marker.'
	});
	assert.throws(() => count([header('0', 600), Buffer.alloc(512, 1)]), {
		message: 'The tar stream ended before its end marker.'
	});
});

test('a wrong header checksum is refused', () => {
	assert.throws(() => count([header('0', 1, (b) => (b[0] ^= 1))]), {
		message: 'A tar header checksum is wrong.'
	});
});

test('numeric fields are octal up to a NUL or space, or base-256', () => {
	const sized = (text, length) => [
		header('0', Buffer.from(text.padEnd(12, '\0'), 'latin1')),
		data(Buffer.alloc(length, 1)),
		END
	];
	assert.equal(count(sized('     12 ', 10)), 10);
	assert.equal(count(sized('12\0zz\nzz', 10)), 10);
	assert.equal(count(sized('', 0)), 0);
	for (const bad of ['18', 'x12', '12x'])
		assert.throws(() => count(sized(bad, 0)), { message: 'A tar numeric field is malformed.' });
	const binary = Buffer.alloc(12);
	binary[0] = 0x80;
	binary.writeUInt16BE(0x0102, 10);
	assert.equal(count([header('0', binary), data(Buffer.alloc(258, 1)), END]), 258);
	const huge = Buffer.alloc(12, 0xff);
	assert.throws(() => count([header('0', huge)]), {
		message: 'A tar size exceeds a safe integer.'
	});
});

test('malformed pax records are refused', () => {
	const body = (text) => [...pax('x', text), END];
	for (const [text, message] of [
		['11', 'A pax record has no length.'],
		[' a=b\n', 'A pax record length is malformed.'],
		['z a=b\n', 'A pax record length is malformed.'],
		['1.5 a=b\n', 'A pax record length is malformed.'],
		['0 a=b\n', 'A pax record length is malformed.'],
		['-6 a=b\n', 'A pax record length is malformed.'],
		['7 a=b\n', 'A pax record length is malformed.'],
		['6 ab1\n', 'A pax record has no value.'],
		[record('size', '1.5'), 'A pax size is malformed.'],
		[record('size', 'x'), 'A pax size is malformed.']
	])
		assert.throws(() => count(body(text)), { message }, text);
});

// ===================================
// ======= 3/ Measure and pin ========
// ===================================

const TAR = Buffer.concat([...file(700), END]);
const GZ = zlib.gzipSync(TAR);
const ZIP = zip(ENTRIES);
const measured = (bytes, unpacked) => ({
	sha256: sha(bytes),
	bytes: bytes.length,
	unpacked_bytes: unpacked
});

test('each archive format is measured by its pinned name', async (t) => {
	const zstd = zlib.zstdCompressSync(TAR);
	const dir = tmp(t, { 'a.tgz': GZ, 'b.tar.gz': GZ, 'c.tar.zst': zstd, 'd.zip': ZIP, raw: GZ });
	const at = (name) => path.join(dir, name);
	assert.deepEqual(await pinTool.measureArchive(at('a.tgz')), measured(GZ, 700));
	assert.deepEqual(await pinTool.measureArchive(at('b.tar.gz')), measured(GZ, 700));
	assert.deepEqual(await pinTool.measureArchive(at('c.tar.zst')), measured(zstd, 700));
	assert.deepEqual(await pinTool.measureArchive(at('d.zip')), measured(ZIP, 1005));
	assert.deepEqual(await pinTool.measureArchive(at('raw'), 'x.tgz'), measured(GZ, 700));
	// A file that outlives the test: the refused stream is opened and never read.
	for (const name of ['x.tar', 'x.tgz.bak', 'xtgz', 'x.tar.zst.bak', 'xtar.zst'])
		await assert.rejects(pinTool.measureArchive(path.join(BUILD, 'linux/PKGBUILD'), name), {
			message: `No listing reader for ${name}.`
		});
});

test('a Node without zstd is named', async () => {
	const tool = load('macos/managed-ollama/pin-ollama-release.cjs', {
		main: false,
		fakes: { 'node:zlib': { createGunzip: zlib.createGunzip } }
	}).exports;
	await assert.rejects(tool.measureArchive(path.join(BUILD, 'linux/PKGBUILD'), 'c.tar.zst'), {
		message: 'This Node has no zstd decompressor; use Node 22.15 or later.'
	});
});

/** A catalogue pinning a zip and a tar, and the folder holding both. */
function pinned(t, zipPin = measured(ZIP, 1005), gzPin = measured(GZ, 700)) {
	const release = {
		version: '1',
		assets: {
			win: { filename: 'w.zip', note: 'n', ...zipPin },
			mac: { filename: 'm.tgz', ...gzPin }
		}
	};
	const text = JSON.stringify(release);
	const dir = tmp(t, { 'w.zip': ZIP, 'm.tgz': GZ, 'pin.json': text });
	const catalogue = path.join(dir, 'pin.json');
	const read = () => fs.readFileSync(catalogue, 'utf8');
	return { dir, catalogue, text, read, release };
}

const WRONG = { sha256: 'x', bytes: 1, unpacked_bytes: 2 };
const lines = (id, bytes, unpacked) => [
	`${id}.sha256: pinned x, measured ${sha(bytes)}`,
	`${id}.bytes: pinned 1, measured ${bytes.length}`,
	`${id}.unpacked_bytes: pinned 2, measured ${unpacked}`
];

test('a matching pin has no difference and is not rewritten', async (t) => {
	const w = pinned(t);
	for (const write of [false, true])
		assert.deepEqual(await pinTool.pin({ catalogue: w.catalogue, archives: w.dir, write }), []);
	assert.equal(w.read(), w.text);
});

test('differences are listed and only written on request', async (t) => {
	const w = pinned(t, WRONG);
	const options = { catalogue: w.catalogue, archives: w.dir };
	assert.deepEqual(await pinTool.pin({ ...options, write: false }), lines('win', ZIP, 1005));
	assert.equal(w.read(), w.text);
	assert.deepEqual(await pinTool.pin({ ...options, write: true }), lines('win', ZIP, 1005));
	w.release.assets.win = { filename: 'w.zip', note: 'n', ...measured(ZIP, 1005) };
	assert.equal(w.read(), `${JSON.stringify(w.release, null, '\t')}\n`);
});

/** Runs the command line until it reports its end. */
async function cli(argv, fakes = {}) {
	const got = load('macos/managed-ollama/pin-ollama-release.cjs', { argv, fakes });
	const done = () =>
		got.exits.length > 0 || got.log.some((line) => /matches the|^Pinned/.test(line));
	for (let turn = 0; !done(); turn++) {
		assert.ok(turn < 500, 'the command never finished');
		await new Promise((resolve) => setTimeout(resolve, 2));
	}
	return got;
}

test('a check of a matching pin reports it', async (t) => {
	const w = pinned(t);
	for (const flags of [[], ['--check']]) {
		const got = await cli(['--archives', w.dir, '--catalogue', w.catalogue, ...flags]);
		assert.deepEqual(got.log, ['The pin matches the archives.']);
		assert.deepEqual([got.err, got.exits], [[], []]);
	}
});

test('a check of a differing pin lists and fails', async (t) => {
	const w = pinned(t, WRONG);
	const got = await cli(['--catalogue', w.catalogue, '--archives', w.dir]);
	assert.deepEqual(got.log, lines('win', ZIP, 1005));
	assert.deepEqual(got.err, ['3 pinned field(s) differ from the archives.']);
	assert.deepEqual(got.exits, [1]);
	assert.equal(w.read(), w.text);
});

test('a write rewrites the pin and counts the fields', async (t) => {
	const w = pinned(t, WRONG);
	const got = await cli(['--write', '--archives', w.dir, '--catalogue', w.catalogue]);
	assert.deepEqual(got.log, [...lines('win', ZIP, 1005), 'Pinned 3 field(s).']);
	assert.deepEqual([got.err, got.exits], [[], []]);
	assert.notEqual(w.read(), w.text);
});

test('the archives folder is required and the two modes exclude each other', async () => {
	for (const [argv, message] of [
		[[], '--archives <folder> is required.'],
		[['--archives'], '--archives <folder> is required.'],
		[['x', 'y'], '--archives <folder> is required.'],
		[['--archives', 'd', '--write', '--check'], '--check and --write exclude each other.']
	]) {
		const got = await cli(argv);
		assert.deepEqual(got.err, [message]);
		assert.deepEqual(got.exits, [1]);
	}
});

test('the shared catalogue is read by default', async () => {
	const catalogue = repoPaths.abs('ai', 'data', 'ollama_release.json');
	const read = [];
	const got = await cli(['--archives', 'd'], {
		'node:fs': {
			...fs,
			readFileSync: (name, encoding) => {
				read.push([name, encoding]);
				return '{"assets":{}}';
			}
		}
	});
	assert.deepEqual(read, [[catalogue, 'utf8']]);
	assert.deepEqual(got.log, ['The pin matches the archives.']);
});

test('requiring the module runs no command', async () => {
	const got = load('macos/managed-ollama/pin-ollama-release.cjs', { argv: [], main: false });
	await new Promise((resolve) => setImmediate(resolve));
	assert.deepEqual([got.err, got.exits], [[], []]);
});

test('an archive of an unknown format is refused before it is opened', async () => {
	const opened = [];
	const tool = withFs({
		createReadStream: (file, ...rest) => {
			opened.push(file);
			return fs.createReadStream(file, ...rest);
		}
	});
	await assert.rejects(tool.measureArchive(path.join(BUILD, 'linux/PKGBUILD'), 'x.tar'), {
		message: 'No listing reader for x.tar.'
	});
	assert.deepEqual(opened, []);
});
