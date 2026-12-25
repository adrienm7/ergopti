// tools/test/mutation/tools/social-preview/pictures.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Picture Files Mutation Suite
 * DESCRIPTION:
 * Pins the digest chunk written into a PNG, byte by byte, and what is read
 * back from hand-built files.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import zlib from 'node:zlib';

import { source } from './lib/fakes.js';

const { readPicture, withDigest } = source('pictures.cjs');

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/** A 32-bit big-endian number. */
const u32 = (value) => {
	const out = Buffer.alloc(4);
	out.writeUInt32BE(value);
	return out;
};

/** A PNG chunk. */
const chunk = (type, data) => {
	const body = Buffer.concat([Buffer.from(type, 'latin1'), Buffer.from(data)]);
	return Buffer.concat([u32(body.length - 4), body, u32(zlib.crc32(body))]);
};

const header = chunk('IHDR', Buffer.concat([u32(70000), u32(3), Buffer.from([8, 6, 0, 0, 0])]));
const png = (...chunks) => Buffer.concat([SIGNATURE, header, ...chunks]);
const end = chunk('IEND', '');

test('the digest goes right after the header, as a text chunk', () => {
	const data = chunk('IDAT', 'pixels');
	const made = withDigest(png(data, end), 'abc');
	assert.deepEqual(made, png(chunk('tEXt', 'Source-SHA256\0abc'), data, end));
	assert.deepEqual(readPicture(made), { width: 70000, height: 3, digest: 'abc' });
});

test('the chunk is written and read in Latin-1', () => {
	const made = withDigest(png(end), 'é');
	const note = Buffer.from('Source-SHA256\0é', 'latin1');
	assert.deepEqual(made, png(chunk('tEXt', note), end));
	assert.equal(readPicture(made).digest, 'é');
});

test('a picture of another origin has no digest', () => {
	assert.deepEqual(readPicture(png(end)), { width: 70000, height: 3, digest: null });
	const other = png(
		chunk('tEXt', 'Comment\0x'),
		chunk('zTXt', 'Source-SHA256\0no'),
		chunk('tEXt', 'x Source-SHA256\0no'),
		end
	);
	assert.equal(readPicture(other).digest, null);
	const second = png(chunk('tEXt', 'Comment\0x'), chunk('tEXt', 'Source-SHA256\0yes'), end);
	assert.equal(readPicture(second).digest, 'yes');
});

test('what is not a PNG file is refused', () => {
	const broken = png(end);
	broken[7] = 0;
	for (const bytes of [Buffer.from('a text'), Buffer.alloc(0), broken]) {
		assert.throws(() => readPicture(bytes), { message: 'not a PNG file' });
		assert.throws(() => withDigest(bytes, 'd'), { message: 'not a PNG file' });
	}
});
