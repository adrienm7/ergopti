// tools/social-preview/pictures.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Picture Files
 * DESCRIPTION:
 * Writes the digest of its source into a rendered picture, and reads it back
 * with the picture's size, in a text chunk of the PNG file. No decoder is needed, so the gate that compares them runs without a browser.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

const KEYWORD = 'Source-SHA256';

const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
/** A chunk's length, type and checksum, around its data. */
const CHUNK_FRAME = 12;

const uint = (bytes, value) => {
	const out = Buffer.alloc(bytes);
	out.writeUIntBE(value, 0, bytes);
	return out;
};

/** The chunks of a PNG file, in order. */
function pngChunks(png) {
	const found = [];
	for (let at = PNG_SIGNATURE.length; at < png.length; ) {
		const length = png.readUInt32BE(at);
		found.push({
			at,
			type: png.toString('latin1', at + 4, at + 8),
			data: png.subarray(at + 8, at + 8 + length)
		});
		at += length + CHUNK_FRAME;
	}
	return found;
}

function assertPng(file) {
	if (!file.subarray(0, PNG_SIGNATURE.length).equals(PNG_SIGNATURE))
		throw new Error('not a PNG file');
}

/** The picture with its source's digest inside. */
function withDigest(png, digest) {
	assertPng(png);
	const note = Buffer.from(`${KEYWORD}\0${digest}`, 'latin1');
	const body = Buffer.concat([Buffer.from('tEXt'), note]);
	const chunk = Buffer.concat([uint(4, note.length), body, uint(4, zlib.crc32(body))]);
	const after = pngChunks(png)[1].at;
	return Buffer.concat([png.subarray(0, after), chunk, png.subarray(after)]);
}

/**
 * The size and the source digest of a PNG picture.
 * @param {Buffer} png
 * @returns {{width: number, height: number, digest: string|null}} No digest in a picture of another origin.
 */
function readPicture(png) {
	assertPng(png);
	const all = pngChunks(png);
	const prefix = `${KEYWORD}\0`;
	const note = all
		.filter(({ type }) => type === 'tEXt')
		.map(({ data }) => data.toString('latin1'))
		.find((text) => text.startsWith(prefix));
	return {
		width: all[0].data.readUInt32BE(0),
		height: all[0].data.readUInt32BE(4),
		digest: note ? note.slice(prefix.length) : null
	};
}

module.exports = { readPicture, withDigest };
