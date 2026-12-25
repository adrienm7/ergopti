// packages/layout/generator/tests/common/unit/lib/reader-image.cjs

/**
 * ==============================================================================
 * MODULE: A Built Layout Image
 * DESCRIPTION:
 * Lays sections out in a file behind their PE headers, and changes one value of
 * the result at a time: every table, pointer slot, row and text has a label.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { PADDING } = require('./reader-pe-parts.cjs');

const PE_AT = 0x80;
const OPT_AT = PE_AT + 24;
const RAW_AT = 0x400;
// The optional header is 8 bytes longer than usual: the section table follows its declared size.
const OPT_EXTRA = 8;

/** A built image: its bytes, and precise changes to them. */
class Image {
	constructor({ arch, spec, base, areas, labels, directories }) {
		Object.assign(this, { arch, labels, areas });
		const optSize = (spec.plus ? 240 : 224) + OPT_EXTRA;
		this.opt = OPT_AT;
		this.directories = OPT_AT + (spec.plus ? 112 : 96);
		this.sectionTable = OPT_AT + optSize;
		let raw = RAW_AT;
		for (const area of areas) {
			area.raw = raw;
			raw += area.bytes.length;
		}
		const b = Buffer.alloc(raw, PADDING);
		b.writeUInt16LE(0x5a4d, 0);
		b.writeUInt32LE(PE_AT, 0x3c);
		b.writeUInt32LE(0x00004550, PE_AT);
		b.writeUInt16LE(spec.machine, PE_AT + 4);
		b.writeUInt16LE(areas.length, PE_AT + 6);
		b.writeUInt16LE(optSize, PE_AT + 20);
		b.writeUInt16LE(0x2002, PE_AT + 22);
		b.writeUInt16LE(spec.plus ? 0x20b : 0x10b, OPT_AT);
		b.writeUInt32LE(0, OPT_AT + 16);
		if (spec.plus) b.writeBigUInt64LE(BigInt(base), OPT_AT + 24);
		else b.writeUInt32LE(base, OPT_AT + 28);
		b.writeUInt16LE(1, OPT_AT + 68);
		directories.forEach(([rva, size], i) => {
			b.writeUInt32LE(rva, this.directories + 8 * i);
			b.writeUInt32LE(size, this.directories + 8 * i + 4);
		});
		areas.forEach((area, i) => {
			const header = this.sectionTable + 40 * i;
			b.fill(0, header, header + 8);
			b.write(area.name, header, 8, 'latin1');
			b.writeUInt32LE(area.vsize ?? area.bytes.length, header + 8);
			b.writeUInt32LE(area.rva, header + 12);
			b.writeUInt32LE(area.bytes.length, header + 16);
			b.writeUInt32LE(area.raw, header + 20);
			b.writeUInt32LE(area.flags, header + 36);
			b.set(area.bytes, area.raw);
		});
		this.bytes = b;
	}
	/** The RVA of a label. */
	rva(label) {
		assert.ok(this.labels.has(label), `the image has no ${label}`);
		return this.labels.get(label);
	}
	/** The file offset of a label, or of an RVA. */
	offset(label) {
		const rva = typeof label === 'number' ? label : this.rva(label);
		const area = this.areas.find((one) => rva >= one.rva && rva < one.rva + one.bytes.length);
		return area.raw + rva - area.rva;
	}
	/** Writes a value of 1, 2 or 4 bytes at a file offset. */
	put(offset, size, value) {
		this.bytes.writeUIntLE(value, offset, size);
		return this;
	}
	/** Writes a value of 1, 2 or 4 bytes, `delta` bytes after a label. */
	poke(label, delta, size, value) {
		return this.put(this.offset(label) + delta, size, value);
	}
	/** Moves the address a pointer slot holds by some bytes. */
	move(slot, delta) {
		const at = this.offset(`slot:${slot}`);
		return this.put(at, 4, this.bytes.readUInt32LE(at) + delta);
	}
	/** The file offset of a section's header. */
	header(name) {
		return this.sectionTable + 40 * this.areas.findIndex((area) => area.name === name);
	}
}

module.exports = { Image };
