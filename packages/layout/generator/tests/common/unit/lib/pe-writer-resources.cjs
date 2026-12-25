// packages/layout/generator/tests/common/unit/lib/pe-writer-resources.cjs

/**
 * ==============================================================================
 * MODULE: PE Writer Test Resources
 * DESCRIPTION:
 * Reads the resource tree of an image, a string-table block and the VS_VERSIONINFO
 * tree, from the PE/COFF specification and the documentation of those structures.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { assertPacked, assertZero, reader, roundUp } = require('./pe-writer-bytes.cjs');

/** The resource leaves, [type, name, language, data], and the proof of their layout. */
function readResources(pe) {
	const [rva, size] = pe.directories[2];
	const base = pe.offset(rva);
	const { r } = pe;
	const regions = [];
	const leaves = [];
	const directory = (offset, path) => {
		const at = base + offset;
		assertZero(r.slice(at, 12), 'resource directory characteristics, timestamp and version');
		assert.equal(r.u16(at + 12), 0, 'no entry by name');
		const count = r.u16(at + 14);
		regions.push({ name: `directory ${path}`, at: offset, size: 16 + 8 * count, align: 4 });
		const ids = [];
		for (let i = 0; i < count; i++) {
			const id = r.u32(at + 16 + 8 * i);
			const target = r.u32(at + 20 + 8 * i);
			ids.push(id);
			const below = target >= 0x80000000;
			// Three levels: type, name, language; only the last one points at data.
			assert.equal(below, path.length < 2, 'the tree has three levels');
			if (below) {
				directory(target - 0x80000000, [...path, id]);
				continue;
			}
			regions.push({ name: 'data entry', at: target, size: 16, align: 4 });
			const dataRva = r.u32(base + target);
			const length = r.u32(base + target + 4);
			assertZero(r.slice(base + target + 8, 8), 'data entry code page and reserved field');
			regions.push({ name: 'data', at: dataRva - rva, size: length, align: 8 });
			leaves.push({ path: [...path, id], data: Buffer.from(r.slice(pe.offset(dataRva), length)) });
		}
		assert.deepEqual(
			ids,
			ids.slice().sort((a, b) => a - b),
			'the entries ascend'
		);
	};
	directory(0, []);
	assertPacked(r, base, size, regions, 'resources');
	return leaves;
}

/** The 16 counted strings of a string-table block. */
function readStringBlock(data) {
	const r = reader(data);
	const strings = [];
	let at = 0;
	for (let i = 0; i < 16; i++) {
		const count = r.u16(at);
		strings.push(r.text(at + 2, count));
		assert.equal(strings[i].length, count);
		at += 2 + 2 * count;
	}
	assert.equal(at, data.length, 'the block holds 16 strings and nothing else');
	return strings;
}

/** One node of the version tree: wLength, wValueLength, wType, szKey, Value, Children. */
function readVersionNode(data, start = 0) {
	const r = reader(data);
	const [length, valueLength, type] = [r.u16(start), r.u16(start + 2), r.u16(start + 4)];
	const end = start + length;
	assert.equal(start % 4, 0, 'a version node starts on a 32-bit boundary');
	assert.ok(length > 6, 'a version node holds its head and its key');
	assert.ok(end <= data.length, 'a version node ends in the resource');
	let at = start + 6;
	let key = '';
	while (r.u16(at) !== 0) {
		key += r.text(at, 1);
		at += 2;
	}
	at += 2;
	const skip = () => {
		const next = Math.min(roundUp(at, 4), end);
		assertZero(r.slice(at, next - at), `version padding in ${key}`);
		at = next;
	};
	skip();
	const node = { key, type, valueLength, value: null, children: [] };
	if (valueLength > 0) {
		// wValueLength counts UTF-16 units for text (wType 1) and bytes for binary data.
		const bytes = type === 1 ? 2 * valueLength : valueLength;
		node.value = type === 1 ? r.text(at, valueLength) : Buffer.from(r.slice(at, bytes));
		at += bytes;
	}
	while (at < end) {
		skip();
		const child = readVersionNode(data, at);
		node.children.push(child.node);
		at = child.end;
	}
	assert.equal(at, end, `${key} ends with its last part`);
	return { node, end };
}

module.exports = { readResources, readStringBlock, readVersionNode };
