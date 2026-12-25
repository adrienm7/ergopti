// packages/layout/generator/tests/common/unit/layout-ini.test.cjs

/**
 * ==============================================================================
 * MODULE: Generic Installer Layout File Tests
 * DESCRIPTION:
 * Pins the exact bytes of layout.ini and every name the installer refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	layoutIni,
	STUB_INI_KEYS,
	STUB_MAX_TEXT
} = require('../../../src/common/kbd-dll/layout-ini.cjs');
const { baseModel } = require('./lib/model-fixtures.cjs');

/** UTF-16LE with its BOM, as Node encodes the hand-written text. */
const utf16 = (text) => new Uint8Array(Buffer.from(`\ufeff${text}`, 'utf16le'));
const ini = (text, company) =>
	`[layout]\r\ndll_name=ergopti\r\nlcid=040c\r\nlayout_text=${text}\r\ncompany=${company}\r\n`;

const refuses = (over, key) =>
	assert.throws(() => layoutIni(baseModel(over)), {
		name: 'Error',
		message: `kbd_installer_text: ${key}`
	});

test('the four keys and the text limit are fixed', () => {
	assert.deepEqual([...STUB_INI_KEYS], ['dll_name', 'lcid', 'layout_text', 'company']);
	assert.ok(Object.isFrozen(STUB_INI_KEYS));
	assert.equal(STUB_MAX_TEXT, 64);
});

test('the file is exactly the section, four keys and CRLF ends in UTF-16LE with a BOM', () => {
	const bytes = layoutIni(baseModel({ company: 'ACME Ltd' }));
	assert.deepEqual(bytes, utf16(ini('Ergopti', 'ACME Ltd')));
	assert.deepEqual([...bytes.slice(0, 6)], [0xff, 0xfe, 0x5b, 0x00, 0x6c, 0x00]);
});

test('a character outside Latin-1 keeps both of its bytes', () => {
	const bytes = layoutIni(baseModel({ layout_text: 'Ω€' }));
	assert.deepEqual(bytes, utf16(ini('Ω€', 'Ergopti')));
	const head = '[layout]\r\ndll_name=ergopti\r\nlcid=040c\r\nlayout_text=';
	const at = 2 + head.length * 2;
	assert.deepEqual([...bytes.slice(at, at + 4)], [0xa9, 0x03, 0xac, 0x20]);
});

test('the publisher is Ergopti when the model names none', () => {
	for (const company of [undefined, ''])
		assert.deepEqual(layoutIni(baseModel({ company })), utf16(ini('Ergopti', 'Ergopti')));
});

test('an invalid model is refused by the model check', () => {
	assert.throws(() => layoutIni(baseModel({ dll_name: 'Bad' })), { code: 'kbd_dll_name' });
});

test('both names may be 64 characters long, not 65', () => {
	for (const key of ['layout_text', 'company']) {
		const bytes = layoutIni(baseModel({ [key]: 'a'.repeat(64) }));
		assert.ok(
			Buffer.from(bytes)
				.toString('utf16le')
				.includes(`${key}=${'a'.repeat(64)}\r\n`)
		);
		refuses({ [key]: 'a'.repeat(65) }, key);
	}
});

test('a publisher with no length is refused by name', () => {
	refuses({ company: [] }, 'company');
});

test('a publisher the installer cannot read back is refused', () => {
	for (const company of ['a\u0000', 'a\u001fb', 'a"b', 'a=b', 'a[b', 'a]b', ' a', 'a '])
		refuses({ company }, 'company');
	// An inner space and an outer character above the control range are fine.
	assert.doesNotThrow(() => layoutIni(baseModel({ company: 'a b!' })));
});

test('a layout text the model allows but the installer cannot read back is refused', () => {
	for (const layout_text of ['a=b', 'a[b', 'a]b', ' a', 'a '])
		refuses({ layout_text }, 'layout_text');
});
