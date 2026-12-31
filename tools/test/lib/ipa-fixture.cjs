// tools/test/lib/ipa-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Test iOS Package
 * DESCRIPTION:
 * Writes a small .ipa from Apple's descriptions of the formats, so that
 * the check of the real one is tried on any system, right and with each fault.
 * ==============================================================================
 */

'use strict';

const { archive, entry } = require('./editor-mutation-workspace-zip.cjs');

const HEADER = 32;

/** Numbers of four bytes, one after the other. */
function words(values, isBig = false) {
	const out = Buffer.alloc(values.length * 4);
	values.forEach((value, at) =>
		isBig ? out.writeUInt32BE(value >>> 0, at * 4) : out.writeUInt32LE(value >>> 0, at * 4)
	);
	return out;
}

/** A property list whose values are texts, or lists of texts. */
function list(values) {
	const text = (value) => {
		if (Array.isArray(value)) return `<array>${value.map(text).join('')}</array>`;
		if (typeof value === 'object') return dictionary(value);
		return `<string>${value}</string>`;
	};
	const dictionary = (pairs) =>
		`<dict>${Object.entries(pairs)
			.map(([key, value]) => `<key>${key}</key>${text(value)}`)
			.join('')}</dict>`;
	return `<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">${dictionary(values)}</plist>\n`;
}

/**
 * A program with nothing to run: its system, its symbols and its signature.
 * @param {{platform?: number, entitlements?: object, symbols?: {name: string, type: number}[]}} program
 *   Platform 2 is a real iOS device; no entitlements, no signature.
 */
function program({ platform = 2, entitlements, symbols = [] }) {
	const names = Buffer.from(`\0${symbols.map(({ name }) => `${name}\0`).join('')}`);
	let named = 1;
	const table = symbols.map(({ name, type }) => {
		const entry = Buffer.alloc(16);
		entry.writeUInt32LE(named, 0);
		entry[4] = type;
		named += name.length + 1;
		return entry;
	});
	const rights = entitlements ? Buffer.from(list(entitlements)) : null;
	const signature = rights
		? Buffer.concat([
				words([0xfade0cc0, 28 + rights.length, 1, 5, 20, 0xfade7171, 8 + rights.length], true),
				rights
			])
		: Buffer.alloc(0);
	const commands = 24 + 24 + (rights ? 16 : 0);
	const start = HEADER + commands;
	const [text, end] = [start + table.length * 16, start + table.length * 16 + names.length];
	return Buffer.concat([
		words([0xfeedfacf, 0x0100000c, 0, 2, rights ? 3 : 2, commands, 0, 0]),
		words([0x32, 24, platform, 0x100000, 0x100000, 0]),
		words([0x2, 24, start, table.length, text, names.length]),
		rights ? words([0x1d, 16, end, signature.length]) : Buffer.alloc(0),
		...table,
		names,
		signature
	]);
}

/**
 * The package that holds these files.
 * @param {Map<string, {data: Buffer, mode?: number}>} files By their path; the mode as Unix has it.
 */
function pack(files) {
	return archive(
		[...files].map(([path, { data, mode = 0o644 }]) => entry(path, data, { rights: mode << 16 }))
	);
}

module.exports = { list, pack, program };
