// tools/test/mutation/tools/build/check-appimage-update.test.js

/**
 * ==============================================================================
 * MODULE: AppImage Update Information Check Unit Tests
 * DESCRIPTION:
 * check-appimage-update.cjs on small synthetic ELF64 images and .zsync files:
 * every refusal with its exact text and boundary, the block checksums against
 * independently computed values, and the command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';

const require = createRequire(import.meta.url);
const repoPaths = require('#paths');
const products = require('#products');
const { BUILD, ROOT, load } = harness;
const check = require(path.join(BUILD, 'check-appimage-update.cjs'));
const { md4 } = require(repoPaths.abs('tools.lib', 'md4.cjs'));

const APP = products.name('app', 'asset_stem');
const FORMER_APP = products.manifest.products.app.former[0].asset_stem;
const ASSET = `${APP}-x86_64.AppImage`;
const INFO = `gh-releases-zsync|adrienm7|ergopti|latest|${APP}-*x86_64.AppImage.zsync`;
const OLD_INFO = `gh-releases-zsync|adrienm7|ergopti|latest|${FORMER_APP}-*x86_64.AppImage.zsync`;
const NAMES = Buffer.from('\0.upd_info\0.shstrtab\0', 'latin1');

/**
 * A small ELF64 image: header, name table at 64, section payload, then a
 * section table with a null entry, the update section and the name table.
 * @param {object} [spec]
 */
function elf({ info = INFO, names = NAMES, payload, machine = 62, nameAt = 1 } = {}) {
	const body = payload ?? Buffer.from(`${info}\0junk`);
	const namesOffset = 64;
	const bodyOffset = namesOffset + names.length;
	const table = bodyOffset + body.length;
	const image = Buffer.alloc(table + 3 * 64);
	image.writeUInt32BE(0x7f454c46, 0);
	image[4] = 2;
	image[5] = 1;
	image.writeUInt16LE(machine, 0x12);
	image.writeBigUInt64LE(BigInt(table), 0x28);
	image.writeUInt16LE(64, 0x3a);
	image.writeUInt16LE(3, 0x3c);
	image.writeUInt16LE(2, 0x3e);
	names.copy(image, namesOffset);
	body.copy(image, bodyOffset);
	const section = (index, name, offset, size) => {
		const at = table + index * 64;
		image.writeUInt32LE(name, at);
		image.writeBigUInt64LE(BigInt(offset), at + 0x18);
		image.writeBigUInt64LE(BigInt(size), at + 0x20);
	};
	section(1, nameAt, bodyOffset, body.length);
	section(2, 11, namesOffset, names.length);
	return image;
}

/** A copy of an image with a field patched. */
function patched(image, write) {
	const copy = Buffer.from(image);
	write(copy, Number(copy.readBigUInt64LE(0x28)));
	return copy;
}

test('the published contract', () => {
	assert.equal(check.APPIMAGE_ASSET, ASSET);
	assert.equal(check.ZSYNC_ASSET, `${ASSET}.zsync`);
	assert.equal(check.UPDATE_INFORMATION, INFO);
	assert.equal(check.FORMER_UPDATE_INFORMATION, OLD_INFO);
	assert.equal(check.UPDATE_SECTION, '.upd_info');
});

test('update information is five non-empty gh-releases-zsync fields', () => {
	assert.deepEqual(check.parseUpdateInformation('gh-releases-zsync|o|r|latest|p*'), {
		owner: 'o',
		repository: 'r',
		release: 'latest',
		pattern: 'p*'
	});
	for (const text of [
		'gh-releases-zsync|o|r|l',
		'gh-releases-zsync|o|r|l|p|x',
		'zsync|o|r|l|p',
		'gh-releases-zsync|o||l|p'
	])
		assert.throws(() => check.parseUpdateInformation(text), {
			message: `update information is not gh-releases-zsync|owner|repository|release|asset: "${text}"`
		});
});

test('a glob matches the whole name and only "*" is special', () => {
	assert.equal(check.globMatches('a*b', 'axxb'), true);
	assert.equal(check.globMatches('a*b', 'ab'), true);
	assert.equal(check.globMatches('a*b', 'xab'), false);
	assert.equal(check.globMatches('a*b', 'abx'), false);
	assert.equal(check.globMatches('a.b', 'axb'), false);
	for (const literal of ['.', '+', '?', '^', '$', '{', '}', '(', ')', '|', '[', ']', '\\'])
		assert.equal(check.globMatches(`a${literal}{1}`, `a${literal}{1}`), true, literal);
	assert.equal(check.globMatches('a+', 'aa'), false);
	assert.equal(check.globMatches('a|b', 'a'), false);
});

test('the embedded string is read up to its NUL or the section end', () => {
	assert.equal(check.readEmbeddedUpdateInformation(elf()), INFO);
	assert.equal(check.readEmbeddedUpdateInformation(elf({ payload: Buffer.from('abé') })), 'abé');
	assert.equal(check.readEmbeddedUpdateInformation(elf({ payload: Buffer.from('\0x') })), '');
});

test('a file that is not ELF64 little-endian is refused', () => {
	const message = 'the AppImage is not an ELF64 little-endian file';
	const good = elf();
	for (const bad of [
		good.subarray(0, 63),
		patched(good, (b) => (b[0] = 0)),
		patched(good, (b) => (b[4] = 1)),
		patched(good, (b) => (b[5] = 2))
	])
		assert.throws(() => check.readEmbeddedUpdateInformation(bad), { message });
});

test('an image without a usable section table has no update information', () => {
	const header = elf().subarray(0, 64);
	const bare = patched(Buffer.concat([header]), (b) => b.writeBigUInt64LE(0n, 0x28));
	assert.equal(check.readEmbeddedUpdateInformation(bare), null);
	for (const write of [
		(b) => b.writeBigUInt64LE(0n, 0x28),
		(b) => b.writeUInt16LE(63, 0x3a),
		(b) => b.writeUInt16LE(0, 0x3c),
		(b) => b.writeUInt16LE(3, 0x3e),
		(b) => b.writeUInt16LE(4, 0x3e)
	])
		assert.equal(check.readEmbeddedUpdateInformation(patched(elf(), write)), null);
	// Zero entries with a name index of zero is still no table.
	const empty = patched(elf(), (b) => {
		b.writeUInt16LE(0, 0x3c);
		b.writeUInt16LE(0, 0x3e);
	});
	assert.equal(check.readEmbeddedUpdateInformation(empty), null);
	assert.equal(
		check.readEmbeddedUpdateInformation(elf({ names: Buffer.from('\0.other\0.x.\0.shstrtab\0') })),
		null
	);
});

test('a larger section entry size is honoured', () => {
	const image = elf();
	const table = Number(image.readBigUInt64LE(0x28));
	const wide = Buffer.alloc(table + 3 * 80);
	image.copy(wide, 0, 0, table);
	for (let i = 0; i < 3; i++)
		image.copy(wide, table + i * 80, table + i * 64, table + (i + 1) * 64);
	wide.writeUInt16LE(80, 0x3a);
	assert.equal(check.readEmbeddedUpdateInformation(wide), INFO);
});

test('truncated or out of bounds tables are refused at the exact boundary', () => {
	const image = elf();
	const length = image.length;
	const read = (write) => () => check.readEmbeddedUpdateInformation(patched(image, write));
	// The last section header ends exactly at the end of the file.
	assert.throws(() => check.readEmbeddedUpdateInformation(image.subarray(0, length - 1)), {
		message: 'the ELF section table is truncated'
	});
	const namesSize = (size) => (b, table) => b.writeBigUInt64LE(BigInt(size), table + 128 + 0x20);
	assert.throws(read(namesSize(length - 64 + 1)), {
		message: 'the ELF section name table is truncated'
	});
	assert.equal(read(namesSize(length - 64))(), INFO);
	assert.throws(
		read((b, table) => b.writeUInt32LE(NAMES.length, table + 64)),
		{
			message: 'the ELF section name is out of bounds'
		}
	);
	const unterminated = { message: 'the ELF section name is not terminated within its table' };
	// The name table ends just before the NUL that closes ".upd_info".
	assert.throws(read(namesSize(10)), unterminated);
	// A name table with no NUL after the start anywhere in the file.
	const names = Buffer.alloc(64 + 3 * 64 + 4, 0xff);
	image.copy(names, 0, 0, 64);
	names.writeBigUInt64LE(68n, 0x28);
	names.writeUInt16LE(3, 0x3c);
	names.writeUInt16LE(0, 0x3e);
	names.writeUInt32LE(0, 68);
	names.writeBigUInt64LE(64n, 68 + 0x18);
	names.writeBigUInt64LE(4n, 68 + 0x20);
	assert.throws(() => check.readEmbeddedUpdateInformation(names), unterminated);
});

test('an update section past the end is refused, ending at it is not', () => {
	const image = elf();
	const table = Number(image.readBigUInt64LE(0x28));
	const offset = Number(image.readBigUInt64LE(table + 64 + 0x18));
	const sized = (size) =>
		patched(image, (b) => b.writeBigUInt64LE(BigInt(size), table + 64 + 0x20));
	assert.equal(check.readEmbeddedUpdateInformation(sized(image.length - offset)), INFO);
	assert.throws(() => check.readEmbeddedUpdateInformation(sized(image.length - offset + 1)), {
		message: 'the update section is truncated'
	});
});

test('the .zsync header is split at the first ": " of each line', () => {
	const fields = check.parseZsyncHeader(Buffer.from('A: 1: 2\nB: é\n: v\n\nxyz', 'latin1'));
	assert.deepEqual(
		[...fields],
		[
			['A', '1: 2'],
			['B', 'é'],
			['', 'v'],
			['__blocks', '3']
		]
	);
});

test('a .zsync header without an end or with a bad line is refused', () => {
	assert.throws(() => check.parseZsyncHeader(Buffer.from('A: 1\n')), {
		message: 'the .zsync header has no terminating blank line'
	});
	assert.throws(() => check.parseZsyncHeader(Buffer.from('\n\n')), {
		message: 'malformed .zsync header line: ""'
	});
	assert.throws(() => check.parseZsyncHeader(Buffer.from('A: 1\nbroken:2\n\n')), {
		message: 'malformed .zsync header line: "broken:2"'
	});
});

test('block sums are the rolling checksum and MD4 of each padded block', () => {
	const image = Buffer.from([1, 2, 3, 4, 5]);
	const block = (bytes) => md4(Buffer.from(bytes));
	// a is the byte sum, b weights each byte by its distance to the block end.
	const first = Buffer.from([0, 6, 0, 16]);
	const second = Buffer.from([0, 9, 0, 31]);
	const sums = check.zsyncBlockSums(image, 4, 4, 16);
	assert.deepEqual(
		sums,
		Buffer.concat([
			Buffer.from([0, 10, 0, 20]),
			block([1, 2, 3, 4]),
			Buffer.from([0, 5, 0, 20]),
			block([5, 0, 0, 0])
		])
	);
	assert.deepEqual(
		check.zsyncBlockSums(image.subarray(0, 3), 4, 2, 3),
		Buffer.concat([first.subarray(2), block([1, 2, 3, 0]).subarray(0, 3)])
	);
	assert.deepEqual(check.zsyncBlockSums(Buffer.from([4, 5]), 4, 4, 3).subarray(0, 4), second);
	assert.equal(check.zsyncBlockSums(Buffer.alloc(0), 4, 4, 16).length, 0);
});

test('block sums wrap at sixteen bits', () => {
	const image = Buffer.alloc(512, 0xff);
	const weak = check.zsyncBlockSums(image, 512, 4, 3).subarray(0, 4);
	assert.equal(weak.readUInt16BE(0), (512 * 255) % 65536);
	assert.equal(weak.readUInt16BE(2), (((512 * 513) / 2) * 255) % 65536);
});

/**
 * A .zsync describing an image.
 * @param {Buffer} image
 * @param {Record<string, string|null>} [fields] Overrides; null drops a field.
 * @param {Buffer} [blocks] Checksum bytes.
 */
function zsync(image, fields = {}, blocks) {
	const header = {
		Filename: ASSET,
		URL: ASSET,
		Length: String(image.length),
		Blocksize: '256',
		'Hash-Lengths': '1,4,16',
		'SHA-1': createHash('sha1').update(image).digest('hex'),
		...fields
	};
	const text = Object.entries(header)
		.filter(([, value]) => value !== null)
		.map(([name, value]) => `${name}: ${value}\n`)
		.join('');
	return Buffer.concat([
		Buffer.from(`${text}\n`),
		blocks ?? check.zsyncBlockSums(image, 256, 4, 16)
	]);
}

const IMAGE = elf({ payload: Buffer.concat([Buffer.from(`${INFO}\0`), Buffer.alloc(300, 7)]) });

test('a matching pair has no problem', () => {
	assert.deepEqual(check.verify(IMAGE, zsync(IMAGE)), []);
	// Without Hash-Lengths zsync2 assumes 1,4,16.
	assert.deepEqual(check.verify(IMAGE, zsync(IMAGE, { 'Hash-Lengths': null })), []);
});

test('a foreign architecture is reported from twenty bytes on', () => {
	const arm = elf({ machine: 183 });
	assert.deepEqual(check.verify(arm, zsync(arm)), ['the AppImage ELF architecture is not x86-64']);
	const architecture = (image) =>
		check.verify(image, zsync(image)).filter((problem) => problem.includes('architecture'));
	assert.equal(architecture(arm.subarray(0, 20)).length, 1);
	assert.equal(architecture(arm.subarray(0, 19)).length, 0);
});

test('a missing, differing or unreadable update section is reported', () => {
	const other = elf({ info: OLD_INFO });
	assert.deepEqual(check.verify(other, zsync(other)), [
		`embedded update information "${OLD_INFO}" differs from "${INFO}"`
	]);
	const none = elf({ names: Buffer.from('\0.nothing.\0.shstrtab\0') });
	assert.deepEqual(check.verify(none, zsync(none)), ['the AppImage has no .upd_info section']);
	const text = Buffer.alloc(64);
	text.writeUInt16LE(62, 0x12);
	assert.deepEqual(check.verify(text, zsync(text)), [
		'the AppImage is not an ELF64 little-endian file',
		'the AppImage has no .upd_info section'
	]);
});

test('an unreadable .zsync ends the check', () => {
	assert.deepEqual(check.verify(IMAGE, Buffer.from('x')), [
		'the .zsync header has no terminating blank line'
	]);
});

test('names and length must match the released asset', () => {
	const problems = check.verify(IMAGE, zsync(IMAGE, { Filename: 'a', URL: 'b', Length: '1' }));
	assert.deepEqual(problems, [
		`zsync Filename is "a", expected ${ASSET}`,
		`zsync URL is "b": it must be the released asset name ${ASSET}`,
		`zsync Length 1 differs from the AppImage size ${IMAGE.length}`
	]);
});

test('an alias is verified against its own name and finder', () => {
	const asset = `${FORMER_APP}-x86_64.AppImage`;
	const alias = zsync(IMAGE, { Filename: asset, URL: asset });
	assert.deepEqual(
		check.verify(IMAGE, alias, { asset, updateInformation: check.FORMER_UPDATE_INFORMATION }),
		[]
	);
	assert.deepEqual(check.verify(IMAGE, alias, { asset }), [
		`the update pattern does not match the published asset ${asset}.zsync`
	]);
});

/** The problems a .zsync with these fields and blocks has. */
const problemsOf = (fields, blocks) => check.verify(IMAGE, zsync(IMAGE, fields, blocks));

test('the block size is a decimal power of two up to 16 MiB', () => {
	const invalid = 'zsync Blocksize is missing or invalid';
	for (const value of [null, '0', '3', '6', '0x100', ' 256', '33554432', '2.5e2'])
		assert.deepEqual(problemsOf({ Blocksize: value }), [invalid], String(value));
	const blocks = (size) => check.zsyncBlockSums(IMAGE, size, 4, 16);
	for (const size of [1, 2])
		assert.deepEqual(problemsOf({ Blocksize: String(size) }, blocks(size)), [], String(size));
	// The largest size is admitted; summing 16 MiB here would only slow the test.
	assert.deepEqual(problemsOf({ Blocksize: '16777216' }, Buffer.from([1])), [
		'the .zsync file has truncated block checksums'
	]);
});

test('hash lengths are bounded on each side', () => {
	const invalid = 'zsync Hash-Lengths is malformed or out of range';
	for (const value of [
		'0,4,16',
		'3,4,16',
		'1,0,16',
		'1,5,16',
		'1,4,2',
		'1,4,17',
		'x1,4,16',
		'1,4,16x',
		'1,4',
		'1;4;16'
	])
		assert.deepEqual(problemsOf({ 'Hash-Lengths': value }), [invalid], value);
	for (const [value, weak, strong] of [
		['1,1,3', 1, 3],
		['2,4,16', 4, 16],
		['  2  ,  2  ,  8  ', 2, 8],
		['1,4,16', 4, 16],
		['01,04,016', 4, 16]
	])
		assert.deepEqual(
			problemsOf({ 'Hash-Lengths': value }, check.zsyncBlockSums(IMAGE, 256, weak, strong)),
			[],
			value
		);
});

test('the SHA-1 must be forty hex digits of the image', () => {
	const malformed = 'zsync SHA-1 is missing or malformed';
	const sha = createHash('sha1').update(IMAGE).digest('hex');
	for (const value of [null, sha.toUpperCase(), `${sha}0`, `0${sha}`, sha.slice(1)])
		assert.deepEqual(problemsOf({ 'SHA-1': value }), [malformed], String(value));
	assert.deepEqual(problemsOf({ 'SHA-1': '0'.repeat(40) }), [
		'zsync SHA-1 does not match the AppImage'
	]);
});

test('block checksums must be present, complete and right', () => {
	const sums = check.zsyncBlockSums(IMAGE, 256, 4, 16);
	assert.ok(sums.length >= 40, 'the fixture spans two blocks');
	assert.deepEqual(problemsOf({}, Buffer.alloc(0)), ['the .zsync file carries no block checksums']);
	assert.deepEqual(problemsOf({}, sums.subarray(0, -1)), [
		'the .zsync file has truncated block checksums'
	]);
	assert.deepEqual(problemsOf({}, Buffer.concat([sums, Buffer.from([0])])), [
		'the .zsync file has unexpected extra block checksums'
	]);
	const mismatch = ['the .zsync block checksums do not match the AppImage'];
	const all = Buffer.alloc(sums.length);
	assert.deepEqual(problemsOf({}, all), mismatch);
	const last = Buffer.from(sums);
	last[last.length - 1] ^= 1;
	assert.deepEqual(problemsOf({}, last), mismatch);
});

test('checksums are not judged against an invalid block size or lengths', () => {
	assert.deepEqual(problemsOf({ Blocksize: '3' }, Buffer.from([1])), [
		'zsync Blocksize is missing or invalid'
	]);
	assert.deepEqual(problemsOf({ 'Hash-Lengths': '9,9,9' }, Buffer.from([1])), [
		'zsync Hash-Lengths is malformed or out of range'
	]);
});

/** Runs the command line over two in-memory files. */
function cli(argv, files = {}, main = true) {
	const reads = [];
	const got = load('check-appimage-update.cjs', {
		argv,
		main,
		fakes: {
			'node:fs': {
				...fs,
				readFileSync: (file, encoding) => (
					reads.push(file),
					files[file] ?? fs.readFileSync(file, encoding)
				)
			}
		}
	});
	return { ...got, reads };
}

test('the print options write the bare value', () => {
	for (const [option, value] of [
		['--print-update-information', INFO],
		['--print-appimage-asset', ASSET]
	]) {
		const got = cli([option]);
		assert.equal(got.stdout(), value);
		assert.equal(got.proc.exitCode, 0);
		assert.deepEqual(got.err, []);
	}
});

test('a wrong argument count prints the usage', () => {
	for (const argv of [[], ['a'], ['a', 'b', 'c']]) {
		const got = cli(argv);
		assert.equal(got.proc.exitCode, 2);
		assert.deepEqual(got.err, ['usage: check-appimage-update.cjs <AppImage> <AppImage.zsync>']);
		assert.equal(got.stdout(), '');
	}
});

test('a valid pair is acknowledged by base name', () => {
	const got = cli(['/d/A.AppImage', '/d/A.zsync'], {
		'/d/A.AppImage': IMAGE,
		'/d/A.zsync': zsync(IMAGE)
	});
	assert.equal(got.proc.exitCode, 0);
	assert.deepEqual(got.err, []);
	assert.deepEqual(got.log, [
		'[OK] A.AppImage carries its update information and A.zsync matches it.'
	]);
});

test('each problem is printed and the exit code is 1', () => {
	const got = cli(['/d/A.AppImage', '/d/A.zsync'], {
		'/d/A.AppImage': IMAGE,
		'/d/A.zsync': zsync(IMAGE, { Filename: 'a', URL: ASSET })
	});
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(got.log, []);
	assert.deepEqual(got.err, [`[ERR] A.AppImage: zsync Filename is "a", expected ${ASSET}`]);
});

test('requiring the module runs no command', () => {
	const got = cli(['--print-appimage-asset'], {}, false);
	assert.equal(got.stdout(), '');
	assert.equal(got.proc.exitCode, undefined);
});

test('a section name with no NUL up to the end of the file is refused', () => {
	// Header, three section headers, then the name table as the last bytes.
	const image = Buffer.alloc(64 + 3 * 64 + 4, 0);
	elf().copy(image, 0, 0, 64);
	image.writeBigUInt64LE(64n, 0x28);
	image.writeUInt16LE(3, 0x3c);
	image.writeUInt16LE(0, 0x3e);
	image.writeBigUInt64LE(256n, 64 + 0x18);
	image.writeBigUInt64LE(4n, 64 + 0x20);
	image.fill(0xff, 256);
	assert.throws(() => check.readEmbeddedUpdateInformation(image), {
		message: 'the ELF section name is not terminated within its table'
	});
});
