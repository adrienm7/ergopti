// tools/test/test-mutation-kbd-source-ini.cjs

/**
 * ==============================================================================
 * MODULE: Installer layout.ini and Shortcut-Key Exchange Behavior Test
 * DESCRIPTION:
 * Pins the bytes kbd-dll/layout-ini.cjs writes and the names it refuses, and
 * the virtual-key exchange and refusals of kbd-dll/shortcut-keys.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { kbdDll } = require('../lib/layouts/generator.cjs');
const { layoutIni, STUB_INI_KEYS, STUB_MAX_TEXT } = kbdDll('layout-ini.cjs');
const { exchangeVirtualKeys, shortcutPairs } = kbdDll('shortcut-keys.cjs');
const t = H.suite('layout.ini and shortcut keys');

/** The bytes a text takes as UTF-16LE behind its byte order mark. */
const utf16 = (text) => [0xff, 0xfe, ...Buffer.from(text, 'utf16le')];
const ini = (fields) => {
	const bytes = layoutIni(H.model(fields));
	assert(bytes instanceof Uint8Array);
	return [...bytes];
};

t.check('the file is the four keys in order, UTF-16LE with CRLF', () => {
	const expected =
		'[layout]\r\ndll_name=kbdsmpl\r\nlcid=040c\r\nlayout_text=Disposition é\r\ncompany=Some Co\r\n';
	assert.deepEqual(ini({ layout_text: 'Disposition é', company: 'Some Co' }), utf16(expected));
	assert.deepEqual([...STUB_INI_KEYS], ['dll_name', 'lcid', 'layout_text', 'company']);
	assert(Object.isFrozen(STUB_INI_KEYS));
	assert.equal(STUB_MAX_TEXT, 64);
});

t.check('a layout without a company is published by Ergopti', () => {
	const text =
		'[layout]\r\ndll_name=kbdsmpl\r\nlcid=040c\r\nlayout_text=Sample\r\ncompany=Ergopti\r\n';
	for (const company of ['', undefined]) assert.deepEqual(ini({ company }), utf16(text));
});

t.check('an invalid model is refused before any byte', () => {
	assert.throws(() => layoutIni(H.model({ format: 'x' })), /^ModelError: kbd_format: format$/);
});

t.check('a name the installer would refuse is refused with its field', () => {
	const longest = 'n'.repeat(64);
	assert.doesNotThrow(() => ini({ layout_text: 'n', company: 'c' }));
	assert.doesNotThrow(() => ini({ layout_text: longest, company: longest }));
	const bad = [`${longest}n`, 'a=b', 'a[b', 'a]b', ' lead', 'trail '];
	for (const layout_text of bad)
		assert.throws(() => ini({ layout_text }), /^Error: kbd_installer_text: layout_text$/);
	for (const company of [...bad, 'tab\there', 'nul\u0000', 'unit\u001f', 'say "hi"'])
		assert.throws(
			() => ini({ company }),
			/^Error: kbd_installer_text: company$/,
			JSON.stringify(company)
		);
});

const keys = (spec) =>
	spec.split(' ').map((word) => {
		const [code, vk] = word.split(':');
		return { code, vk };
	});
const claim = (key, shortcut_key) => ({ key, shortcut_key });

t.check('a key listed twice or a shared virtual key is refused', () => {
	assert.throws(
		() => exchangeVirtualKeys(keys('a:1 a:2'), []),
		/^Error: a character key is listed twice$/
	);
	assert.throws(
		() => exchangeVirtualKeys(keys('a:1 b:1'), []),
		/^Error: two character keys share a virtual key$/
	);
});

t.check('nothing to carry leaves every key as it was', () => {
	const result = exchangeVirtualKeys(keys('a:1 b:2'), []);
	assert.deepEqual(result, {
		vks: new Map([
			['a', '1'],
			['b', '2']
		]),
		carried: [],
		displaced: [],
		refused: []
	});
});

t.check('claims are carried, freed virtual keys go to the keys that lost theirs in order', () => {
	const result = exchangeVirtualKeys(keys('a:1 b:2 c:3 d:4 e:5'), [
		claim('a', 'c'),
		claim('b', 'd'),
		claim('e', 'e'),
		claim('c', 'e'),
		claim('x', 'a'),
		claim('a', 'x')
	]);
	assert.deepEqual(result.carried, [
		{ key: 'a', shortcut_key: 'c', vk: '3' },
		{ key: 'b', shortcut_key: 'd', vk: '4' },
		{ key: 'e', shortcut_key: 'e', vk: '5' }
	]);
	assert.deepEqual(result.displaced, [
		{ key: 'c', vk: '1', by: 'a' },
		{ key: 'd', vk: '2', by: 'b' }
	]);
	const refusal = (key, shortcut_key, reason) => ({ key, shortcut_key, reason });
	assert.deepEqual(result.refused, [
		refusal('c', 'e', 'shortcut_key_virtual_key_taken'),
		refusal('x', 'a', 'shortcut_key_not_a_character_key'),
		refusal('a', 'x', 'shortcut_key_not_a_character_key')
	]);
	assert.deepEqual(Object.fromEntries(result.vks), { a: '3', b: '4', c: '1', d: '2', e: '5' });
});

t.check('the pairs of a source are its textual shortcut keys, in order', () => {
	assert.deepEqual(shortcutPairs({}), []);
	const source = {
		keys: {
			KeyW: { shortcut_key: 'KeyZ' },
			KeyA: { virtual_key: 65 },
			KeyB: { shortcut_key: 4 },
			KeyQ: { shortcut_key: 'KeyA', name: 'Q' }
		}
	};
	assert.deepEqual(shortcutPairs(source), [claim('KeyW', 'KeyZ'), claim('KeyQ', 'KeyA')]);
});

t.done();
