// tools/test/lib/pe-export-forwards.cjs

/**
 * ==============================================================================
 * MODULE: PE Export Forwards
 * DESCRIPTION:
 * Adds forwarded exports to a 64-bit Windows DLL: names the DLL lacks and another
 * DLL already implements, such as the two time-zone names kernel32 has on Windows
 * and not in Wine 9 and 10 (wine-kernel32.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is reimplemented: a forward names the function that Wine already
 *    has, so a test that passes through it exercises Wine's own code.
 * 2. The export directory is rebuilt in a new last section. The loader takes an
 *    address inside the directory for a forward, so the existing forward strings
 *    move with it; every other address, and all code, stays where it is.
 * 3. A pure function of bytes. A file of another shape is refused, not guessed at.
 * ==============================================================================
 */

'use strict';

const PE32_PLUS = 0x20b;
const SECTION_HEADER_SIZE = 40;
const EXPORT_DIRECTORY_SIZE = 40;
// Initialised data, readable.
const SECTION_FLAGS = 0x40000040;
const SECTION_NAME = '.fwd';

/** Rounds up to a multiple. */
function align(value, multiple) {
	return Math.ceil(value / multiple) * multiple;
}

/**
 * Reads the headers this module needs.
 * @param {Buffer} image DLL bytes.
 * @returns {object} Offsets and the section table.
 */
function readHeaders(image) {
	const pe = image.readUInt32LE(0x3c);
	const optional = pe + 24;
	if (
		image.toString('latin1', pe, pe + 4) !== 'PE\0\0' ||
		image.readUInt16LE(optional) !== PE32_PLUS
	)
		throw new Error('only a 64-bit PE image can receive forwards');
	const count = image.readUInt16LE(pe + 6);
	const table = optional + image.readUInt16LE(pe + 20);
	const sections = Array.from({ length: count }, (_, index) => {
		const at = table + index * SECTION_HEADER_SIZE;
		return {
			virtualSize: image.readUInt32LE(at + 8),
			address: image.readUInt32LE(at + 12),
			rawSize: image.readUInt32LE(at + 16),
			raw: image.readUInt32LE(at + 20)
		};
	});
	return {
		countAt: pe + 6,
		sectionAlignment: image.readUInt32LE(optional + 32),
		fileAlignment: image.readUInt32LE(optional + 36),
		imageSizeAt: optional + 56,
		headersSize: image.readUInt32LE(optional + 60),
		exportsAt: optional + 112,
		newHeaderAt: table + count * SECTION_HEADER_SIZE,
		sections
	};
}

/**
 * Reads the export directory.
 * @param {Buffer} image DLL bytes.
 * @param {object} headers readHeaders().
 * @returns {{directory: Buffer, dll: string, functions: (number|string)[],
 *   names: {name: string, index: number}[]}} A function is its address, or the
 *   text of its forward.
 */
function readDirectory(image, headers) {
	const at = (address) => {
		const section = headers.sections.find(
			(entry) =>
				address >= entry.address &&
				address < entry.address + Math.max(entry.virtualSize, entry.rawSize)
		);
		if (!section) throw new Error(`no section holds address ${address}`);
		return section.raw + address - section.address;
	};
	const text = (address) => {
		const start = at(address);
		return image.toString('latin1', start, image.indexOf(0, start));
	};
	const address = image.readUInt32LE(headers.exportsAt);
	const size = image.readUInt32LE(headers.exportsAt + 4);
	if (address === 0) throw new Error('the image exports nothing');
	const directory = image.subarray(at(address), at(address) + EXPORT_DIRECTORY_SIZE);
	const [functionTable, nameTable, ordinalTable] = [28, 32, 36].map((field) =>
		at(directory.readUInt32LE(field))
	);
	return {
		directory,
		dll: text(directory.readUInt32LE(12)),
		functions: Array.from({ length: directory.readUInt32LE(20) }, (_, index) => {
			const target = image.readUInt32LE(functionTable + index * 4);
			return target >= address && target < address + size ? text(target) : target;
		}),
		names: Array.from({ length: directory.readUInt32LE(24) }, (_, index) => ({
			name: text(image.readUInt32LE(nameTable + index * 4)),
			index: image.readUInt16LE(ordinalTable + index * 2)
		}))
	};
}

/**
 * Serialises an export directory for one address.
 * @param {object} exports readDirectory(), with the added entries.
 * @param {number} base Address of the section.
 * @returns {Buffer} The section's content.
 */
function writeExports({ directory, dll, functions, names }, base) {
	// The loader looks names up with a binary search on their bytes.
	const sorted = [...names].sort((left, right) => (left.name < right.name ? -1 : 1));
	const functionTable = EXPORT_DIRECTORY_SIZE;
	const nameTable = functionTable + functions.length * 4;
	const ordinalTable = nameTable + sorted.length * 4;
	let end = ordinalTable + sorted.length * 2;
	const strings = [];
	const keep = (value) => {
		const bytes = Buffer.from(`${value}\0`, 'latin1');
		strings.push(bytes);
		end += bytes.length;
		return base + end - bytes.length;
	};
	const tables = Buffer.alloc(end);
	directory.copy(tables);
	tables.writeUInt32LE(keep(dll), 12);
	tables.writeUInt32LE(functions.length, 20);
	tables.writeUInt32LE(sorted.length, 24);
	tables.writeUInt32LE(base + functionTable, 28);
	tables.writeUInt32LE(base + nameTable, 32);
	tables.writeUInt32LE(base + ordinalTable, 36);
	functions.forEach((target, index) =>
		tables.writeUInt32LE(
			typeof target === 'string' ? keep(target) : target,
			functionTable + index * 4
		)
	);
	sorted.forEach(({ name, index }, place) => {
		tables.writeUInt32LE(keep(name), nameTable + place * 4);
		tables.writeUInt16LE(index, ordinalTable + place * 2);
	});
	return Buffer.concat([tables, ...strings]);
}

/**
 * Lists what a DLL exports.
 * @param {Buffer} image DLL bytes.
 * @returns {Map<string, number|string>} Name to its address or its forward.
 */
function readExports(image) {
	const { functions, names } = readDirectory(image, readHeaders(image));
	return new Map(names.map(({ name, index }) => [name, functions[index]]));
}

/**
 * Adds the forwards a DLL lacks.
 * @param {Buffer} source DLL bytes, left unchanged.
 * @param {Record<string, string>} forwards Export name to "dll.Function".
 * @returns {Buffer} The new DLL; the same bytes when it already exports them all.
 */
function addExportForwards(source, forwards) {
	const headers = readHeaders(source);
	const exports = readDirectory(source, headers);
	const present = new Set(exports.names.map(({ name }) => name));
	const missing = Object.entries(forwards).filter(([name]) => !present.has(name));
	if (missing.length === 0) return source;
	if (headers.newHeaderAt + SECTION_HEADER_SIZE > headers.headersSize)
		throw new Error('the image has no room for another section');
	for (const [name, target] of missing) {
		exports.names.push({ name, index: exports.functions.length });
		exports.functions.push(target);
	}
	const last = headers.sections.at(-1);
	const address = align(
		last.address + Math.max(last.virtualSize, last.rawSize),
		headers.sectionAlignment
	);
	const content = writeExports(exports, address);
	const raw = align(source.length, headers.fileAlignment);
	const rawSize = align(content.length, headers.fileAlignment);
	const image = Buffer.alloc(raw + rawSize);
	source.copy(image);
	content.copy(image, raw);
	image.write(SECTION_NAME, headers.newHeaderAt, 'latin1');
	image.writeUInt32LE(content.length, headers.newHeaderAt + 8);
	image.writeUInt32LE(address, headers.newHeaderAt + 12);
	image.writeUInt32LE(rawSize, headers.newHeaderAt + 16);
	image.writeUInt32LE(raw, headers.newHeaderAt + 20);
	image.writeUInt32LE(SECTION_FLAGS, headers.newHeaderAt + 36);
	image.writeUInt16LE(headers.sections.length + 1, headers.countAt);
	image.writeUInt32LE(
		align(address + content.length, headers.sectionAlignment),
		headers.imageSizeAt
	);
	image.writeUInt32LE(address, headers.exportsAt);
	image.writeUInt32LE(content.length, headers.exportsAt + 4);
	return image;
}

module.exports = { addExportForwards, readExports };
