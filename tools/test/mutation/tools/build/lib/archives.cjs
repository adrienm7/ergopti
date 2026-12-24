// tools/test/mutation/tools/build/lib/archives.cjs

/**
 * ==============================================================================
 * MODULE: Archive Fixtures
 * DESCRIPTION:
 * Tiny zip and tar archives built in memory.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

/** A zip archive of { name, data, method, extra, comment } members. */
function zipOf(entries, tail = '') {
	const locals = [];
	const centrals = [];
	let offset = 0;
	for (const { name, data, method = 0, extra = '', comment = '' } of entries) {
		const body = method === 8 ? zlib.deflateRawSync(Buffer.from(data)) : Buffer.from(data);
		const local = Buffer.alloc(30);
		local.writeUInt16LE(name.length, 26);
		local.writeUInt16LE(extra.length, 28);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt16LE(method, 10);
		central.writeUInt32LE(body.length, 20);
		central.writeUInt16LE(name.length, 28);
		central.writeUInt16LE(extra.length, 30);
		central.writeUInt16LE(comment.length, 32);
		central.writeUInt32LE(offset, 42);
		locals.push(local, Buffer.from(name + extra), body);
		centrals.push(central, Buffer.from(name + extra + comment));
		offset += 30 + name.length + extra.length + body.length;
	}
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(entries.length, 10);
	end.writeUInt32LE(offset, 16);
	return Buffer.concat([...locals, ...centrals, end, Buffer.from(tail)]);
}

/** One tar entry: its header block and its padded data. */
function tarEntry(name, data = '', { type = '0', prefix = '', magic = 'ustar\0', size } = {}) {
	const header = Buffer.alloc(512);
	header.write(name, 0, 100);
	header.write(size ?? `${data.length.toString(8).padStart(11, '0')}\0`, 124, 12);
	header.write(type, 156, 1);
	header.write(magic, 257, 6);
	header.write(prefix, 345, 155);
	return Buffer.concat([
		header,
		Buffer.from(data),
		Buffer.alloc((512 - (data.length % 512)) % 512)
	]);
}

module.exports = {
	zipOf,
	tarEntry
};
