// tools/test/tools-codegen/h-l/locale-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Locale Table Codegen Behaviour
 * DESCRIPTION:
 * codegen-locale-tables.cjs writes the language menu of three drivers from two
 * shared files. Fixtures give the exact rows each one must get, and the two
 * disagreements that stop it before anything is written.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared, appPath } = require('../../../lib/paths.cjs');

const ORDER = shared('core', 'i18n', 'data', 'locale_order.json');
const NAMES = shared('core', 'i18n', 'data', 'locale_names.json');
const MACOS = appPath('macos/_generated/locale_table.lua');
const LINUX = appPath('linux/_generated/locale_table.lua');
const VARIANTS = ['macos', 'linux'].map((os) => appPath(`${os}/_generated/locale_variants.lua`));
const WINDOWS = appPath('windows/_generated/locale_table.ahk');

function generate(order, locales) {
	return load('app/codegen-locale-tables.cjs', {
		files: {
			[ORDER]: JSON.stringify({ order }),
			[NAMES]: JSON.stringify({ locales, variants: {} })
		}
	});
}

const LOCALES = {
	ja: { name: '日本語', flag: '🇯🇵' },
	fr: { name: 'Français', flag: '🇫🇷' },
	id: { name: 'Bahasa Indonesia', flag: '🇮🇩' },
	// Astral letters count as one column each.
	xx: { name: '𝔸𝔹', flag: '🏳' }
};
const ORDERED = ['fr', 'ja', 'id', 'xx'];

/** The table rows of a generated file: the lines that carry a locale code. */
const rows = (text) => text.split('\n').filter((line) => /\b[Cc]ode\b.*[=:] "/.test(line));

test('macOS rows follow the shared order, padded after the closing quote', () => {
	const { writes, exit } = generate(ORDERED, LOCALES);
	assert.equal(exit, null);
	assert.deepEqual(rows(writes.get(MACOS)), [
		'\t{ code = "fr", flag = "🇫🇷", name = "Français"     },',
		'\t{ code = "ja", flag = "🇯🇵", name = "日本語"          },',
		'\t{ code = "id", flag = "🇮🇩", name = "Bahasa Indonesia" },',
		'\t{ code = "xx", flag = "🏳", name = "𝔸𝔹"           },'
	]);
});

test('Linux rows carry the flag and the unpadded name', () => {
	const { writes } = generate(ORDERED, LOCALES);
	assert.deepEqual(rows(writes.get(LINUX)), [
		'\t{ code = "fr", flag = "🇫🇷", name = "Français" },',
		'\t{ code = "ja", flag = "🇯🇵", name = "日本語" },',
		'\t{ code = "id", flag = "🇮🇩", name = "Bahasa Indonesia" },',
		'\t{ code = "xx", flag = "🏳", name = "𝔸𝔹" },'
	]);
});

test('Windows rows carry an upper-case [XX] tag instead of a flag', () => {
	const { writes } = generate(ORDERED, LOCALES);
	const text = writes.get(WINDOWS);
	assert.deepEqual(rows(text), [
		'\t\t{ Code: "fr", Tag: "[FR]", Name: "Français"     },',
		'\t\t{ Code: "ja", Tag: "[JA]", Name: "日本語"          },',
		'\t\t{ Code: "id", Tag: "[ID]", Name: "Bahasa Indonesia" },',
		'\t\t{ Code: "xx", Tag: "[XX]", Name: "𝔸𝔹"           },'
	]);
	assert.doesNotMatch(text, /🇫🇷/u);
});

test('each file is a well-formed module: BOM for AutoHotkey only, LF, a closed table', () => {
	const { writes, logs } = generate(ORDERED, LOCALES);
	assert.deepEqual([...writes.keys()], [MACOS, LINUX, ...VARIANTS, WINDOWS]);
	const [mac, linux, windows] = [MACOS, LINUX, WINDOWS].map((file) => writes.get(file));
	assert.ok(windows.startsWith('\uFEFF; _generated/locale_table.ahk\n'));
	assert.match(windows, /#Requires AutoHotkey v2\.0\n/);
	assert.match(windows, /\nLocaleTableData\(\) \{\n\treturn \[\n\t\t\{[\s\S]*?\},\n\t\]\n\}\n\n/);
	for (const lua of [mac, linux]) {
		assert.ok(lua.startsWith('--- _generated/locale_table.lua\n'));
		assert.match(lua, /\nreturn \{\n\t\{[\s\S]*\},\n\}\n$/);
		// Everything above the table is a comment.
		for (const line of lua.slice(0, lua.indexOf('return {')).split('\n'))
			assert.match(line, /^($|--- |---$)/);
	}
	for (const text of writes.values()) assert.equal(text.includes('\r'), false);
	assert.equal(logs.at(-1), '[OK] locale tables generated for three drivers: 4 locale(s) each.');
	assert.ok(logs.some((line) => line.endsWith('windows/_generated/locale_table.ahk')));
});

test('a carriage return in a name never reaches a generated file as CR LF', () => {
	const { writes } = generate(['fr'], { fr: { name: 'a\r\nb', flag: 'f' } });
	for (const text of writes.values()) assert.equal(text.includes('\r\n'), false);
});

test('an ordered locale without a native name stops before any write', () => {
	for (const broken of [undefined, { flag: 'f' }, { name: '', flag: 'f' }]) {
		const locales = { ...LOCALES, de: broken };
		const { exit, writes, errors } = generate([...ORDERED, 'de', 'it'], locales);
		assert.equal(exit, 1);
		assert.equal(writes.size, 0);
		assert.match(errors[0], /locale_order\.json lists de, it but locale_names\.json has no name/);
	}
});

test('a named locale the order leaves out stops before any write', () => {
	const { exit, writes, errors } = generate(['fr', 'ja'], LOCALES);
	assert.equal(exit, 1);
	assert.equal(writes.size, 0);
	assert.match(
		errors[0],
		/locale_names\.json names id, xx, which locale_order\.json does not list/
	);
});
