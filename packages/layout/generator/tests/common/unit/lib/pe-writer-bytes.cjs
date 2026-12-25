// packages/layout/generator/tests/common/unit/lib/pe-writer-bytes.cjs

/**
 * ==============================================================================
 * MODULE: PE Writer Test Bytes
 * DESCRIPTION:
 * The byte reads and the layout proof the PE reader of the DLL writer tests is made of.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const PAGE = 0x1000;

const roundUp = (value, unit) => {
	const over = value % unit;
	return over === 0 ? value : value + unit - over;
};

/** Little-endian reads that refuse an offset outside the bytes. */
function reader(bytes) {
	const buffer = Buffer.from(bytes);
	return {
		length: buffer.length,
		u8: (at) => buffer.readUInt8(at),
		u16: (at) => buffer.readUInt16LE(at),
		u32: (at) => buffer.readUInt32LE(at),
		u64: (at) => Number(buffer.readBigUInt64LE(at)),
		slice: (at, size) => {
			assert.ok(at >= 0 && at + size <= buffer.length, `range ${at}+${size} is in the file`);
			return buffer.subarray(at, at + size);
		},
		text: (at, count) => buffer.subarray(at, at + 2 * count).toString('utf16le')
	};
}

function assertZero(bytes, label) {
	assert.ok(
		bytes.every((b) => b === 0),
		`${label} is zero`
	);
}

/**
 * Requires the regions to tile [0, size): no overlap, no stray byte, and no gap
 * wider than the alignment of the structure after it.
 */
function assertPacked(r, base, size, regions, label) {
	let end = 0;
	for (const region of regions.slice().sort((a, b) => a.at - b.at)) {
		assert.ok(region.at >= end, `${label}: ${region.name} overlaps the structure before it`);
		assert.equal(region.at % region.align, 0, `${label}: ${region.name} is aligned`);
		assert.ok(region.at - end < region.align, `${label}: only padding before ${region.name}`);
		assertZero(r.slice(base + end, region.at - end), `${label}: padding before ${region.name}`);
		end = region.at + region.size;
	}
	assert.equal(end, size, `${label}: the last structure ends the data`);
}

module.exports = { PAGE, assertPacked, assertZero, reader, roundUp };
