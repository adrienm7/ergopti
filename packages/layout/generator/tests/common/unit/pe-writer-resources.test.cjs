// packages/layout/generator/tests/common/unit/pe-writer-resources.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL PE Writer Resource Tests
 * DESCRIPTION:
 * Reads the display name string and the version resource of each written image
 * (lib/pe-writer-resources.cjs) and compares them with the resource script the
 * emitter documents: string 1000, a keyboard driver version and its eight texts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { ARCHES, minimalModel, onEach, read, richModel } = require('./lib/pe-writer-fixtures.cjs');
const { readStringBlock, readVersionNode } = require('./lib/pe-writer-resources.cjs');

onEach('a string block and a version resource, in US English', (image, arch, model) => {
	assert.deepEqual(
		image.resources.map((leaf) => leaf.path),
		[
			// RT_STRING (6): string 1000 is in block 1000 / 16 + 1 = 63.
			[6, 63, 0x409],
			// RT_VERSION (16) has the one name VS_VERSION_INFO (1).
			[16, 1, 0x409]
		]
	);
	const strings = readStringBlock(image.resources[0].data);
	// 1000 is 62 * 16 + 8.
	assert.deepEqual(strings, [...Array(8).fill(''), model.layout_text, ...Array(7).fill('')]);
	assert.equal(image.resources[0].data.length, 32 + 2 * model.layout_text.length);
});

test('a character outside ASCII keeps its high byte in the display name', () => {
	const { resources } = read(minimalModel({ layout_text: 'Ω漢🎹' }), 'x86');
	assert.deepEqual(
		[...resources[0].data.subarray(16, 26)],
		[4, 0, 0xa9, 0x03, 0x22, 0x6f, 0x3c, 0xd8, 0xb9, 0xdf]
	);
});

/** The version resource of a model: its fixed words, its strings, its translation. */
function version(model, arch) {
	const { data } = read(model, arch).resources[1];
	const { node, end } = readVersionNode(data);
	assert.equal(end, data.length, 'the root node is the whole resource');
	assert.deepEqual([node.key, node.type, node.valueLength], ['VS_VERSION_INFO', 0, 52]);
	const [strings, translations, ...rest] = node.children;
	assert.deepEqual(rest, []);
	assert.deepEqual([strings.key, strings.type, strings.valueLength], ['StringFileInfo', 1, 0]);
	assert.deepEqual(
		strings.children.map((table) => [table.key, table.type, table.valueLength]),
		// Language 0x409 and code page 1200 (0x4b0, UTF-16).
		[['040904B0', 1, 0]]
	);
	for (const { key, type, value, children } of strings.children[0].children) {
		assert.deepEqual([type, children], [1, []], key);
		assert.equal(value.at(-1), '\0', `${key} ends with a NUL`);
	}
	assert.deepEqual(
		[translations.key, translations.type, translations.valueLength],
		['VarFileInfo', 1, 0]
	);
	assert.deepEqual(translations.children, [
		{
			key: 'Translation',
			type: 0,
			valueLength: 4,
			value: Buffer.from([0x09, 0x04, 0xb0, 0x04]),
			children: []
		}
	]);
	return {
		fixed: Array.from({ length: 13 }, (_, i) => node.value.readUInt32LE(4 * i)),
		strings: strings.children[0].children.map(({ key, value }) => [key, value.slice(0, -1)])
	};
}

test('the version resource of a model with every text', () => {
	for (const arch of ARCHES)
		assert.deepEqual(version(richModel(), arch), {
			fixed: [
				0xfeef04bd, // the signature
				0x00010000, // the structure's version 1.0
				0x00020003, // FileVersion 2.3
				0x00040005, // 4.5
				0x00020003, // ProductVersion
				0x00040005,
				0x3f, // VS_FFI_FILEFLAGSMASK
				0,
				0x00040004, // VOS_NT_WINDOWS32
				3, // VFT_DRV
				2, // VFT2_DRV_KEYBOARD
				0,
				0
			],
			strings: [
				['CompanyName', 'Société Ω'],
				['FileDescription', 'Été Ω 漢 🎹 keyboard layout'],
				['FileVersion', '2.3.4.5'],
				['InternalName', 'kbdrich1'],
				['LegalCopyright', '© 2026'],
				['OriginalFilename', 'kbdrich1.dll'],
				['ProductName', 'Été Ω 漢 🎹'],
				['ProductVersion', '2.3.4.5']
			]
		});
});

test('without company, copyright or version: the layout name, no text and 1.0', () => {
	const { fixed, strings } = version(minimalModel(), 'x64');
	assert.deepEqual(fixed.slice(2, 6), [0x00010000, 0, 0x00010000, 0]);
	assert.deepEqual(strings, [
		['CompanyName', 'Mini'],
		['FileDescription', 'Mini keyboard layout'],
		['FileVersion', '1.0'],
		['InternalName', 'kbdmin'],
		['LegalCopyright', ''],
		['OriginalFilename', 'kbdmin.dll'],
		['ProductName', 'Mini'],
		['ProductVersion', '1.0']
	]);
});

test('a version of one to four parts fills the fixed words from the left', () => {
	for (const [text, high, low] of [
		['7', 0x00070000, 0],
		['7.8', 0x00070008, 0],
		['7.8.9', 0x00070008, 0x00090000],
		['7.8.9.10', 0x00070008, 0x0009000a],
		['65535.65535.65535.65535', 0xffffffff, 0xffffffff]
	]) {
		const { fixed, strings } = version(minimalModel({ version_string: text }), 'x86');
		assert.deepEqual(fixed.slice(2, 6), [high, low, high, low], text);
		const texts = Object.fromEntries(strings);
		assert.deepEqual([texts.FileVersion, texts.ProductVersion], [text, text]);
	}
});

test('every length of text keeps the version nodes on 32-bit boundaries', () => {
	// The reader asserts each boundary and each padding byte; the padded length is exact here.
	const length = (text) => read(minimalModel({ copyright: text }), 'x86').resources[1].data.length;
	const [one, two, three, four] = ['a', 'ab', 'abc', 'abcd'].map(length);
	// 6 bytes of head and 30 of key are aligned; the text and its NUL take 4, 6, 8, 10 bytes.
	assert.deepEqual([two - one, three - two, four - three], [4, 0, 4]);
	for (const text of ['a', 'ab', 'abc', 'abcd'])
		assert.equal(
			Object.fromEntries(version(minimalModel({ copyright: text }), 'x86').strings).LegalCopyright,
			text
		);
});

test('a section that fills its sector exactly takes no other one', () => {
	// Two more characters are 4 more bytes of version resource: 256 characters cross a whole sector.
	const sizes = [];
	for (let length = 0; length <= 256; length += 2) {
		const image = read(minimalModel({ copyright: 'x'.repeat(length) }), 'x64');
		const [, , rsrc, reloc] = image.sections;
		sizes.push(rsrc.virtualSize);
		assert.equal(reloc.raw - rsrc.raw, Math.ceil(rsrc.virtualSize / 0x200) * 0x200);
	}
	assert.ok(
		sizes.some((size) => size % 0x200 === 0),
		'one length fills a sector'
	);
	assert.ok(sizes.some((size) => size % 0x200 !== 0));
});
