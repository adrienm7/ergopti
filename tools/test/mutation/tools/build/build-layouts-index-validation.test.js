// tools/test/mutation/tools/build/build-layouts-index-validation.test.js

/**
 * ==============================================================================
 * MODULE: Layout Registry Validation Tests
 * DESCRIPTION:
 * The rules a registry record, its cross references, its .keylayout and its
 * extension manifest must follow, each with the exact message it gives and the
 * values on both sides of its limit.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { loadBuildTool } from './lib/load-build-tool.cjs';

const {
	ID_RE,
	validateMeta,
	validateRegistry,
	validateKeylayout,
	validateExtensionManifest,
	keyboardName
} = loadBuildTool('generators/build-layouts-index.cjs', { fs }).exports;

const ID_RULE = '/^[a-z][a-z0-9_]*$/';
const HASH = '0123456789abcdef'.repeat(4);

/**
 * A valid record.
 * @param {object} [changes] Keys replaced; undefined removes one.
 * @returns {object} The record.
 */
function record(changes = {}) {
	const meta = {
		name: 'Demo',
		family: 'demo',
		version: '1.2.3',
		author: 'Someone',
		licence: 'MIT',
		homepage: 'https://example.org/',
		languages: ['fr'],
		variants: [],
		source_url: 'https://example.org/demo',
		platforms: ['linux'],
		keycode_convention: 'iso',
		...changes
	};
	for (const key of Object.keys(meta)) if (meta[key] === undefined) delete meta[key];
	return meta;
}

/** The problems of a valid record with some keys replaced; its files all exist. */
const problems = (changes, id = 'demo') => validateMeta(id, record(changes), () => true);

/**
 * Asserts what one key accepts and refuses.
 * @param {string} key The key.
 * @param {Array} valid Values without a problem.
 * @param {Array} invalid Values with exactly one problem.
 * @param {function(*): string} message That problem.
 */
function checkKey(key, valid, invalid, message) {
	for (const value of valid)
		assert.deepEqual(problems({ [key]: value }), [], `${key} accepts ${JSON.stringify(value)}`);
	for (const value of invalid)
		assert.deepEqual(problems({ [key]: value }), [message(value)], `${key} ${value}`);
}

// =========================
// ======= 1/ Record =======
// =========================

test('a record with every optional key is valid', () => {
	assert.deepEqual(
		problems({
			licence_file: 'LICENSE',
			source_sha256: HASH,
			xkb: {},
			extension_source: 'other',
			geometry: 'iso',
			distribution: 'download'
		}),
		[]
	);
});

test('an empty record misses each required key, in order, and nothing else', () => {
	assert.deepEqual(
		validateMeta('demo', {}, () => true),
		[
			'name',
			'family',
			'version',
			'author',
			'licence',
			'homepage',
			'languages',
			'variants',
			'source_url',
			'platforms',
			'keycode_convention'
		].map((key) => `demo: missing key ${key}`)
	);
});

test('an unknown key is refused', () => {
	assert.deepEqual(problems({ colour: 'red' }), ['demo: unknown key colour']);
});

test('the folder name must be a registry id', () => {
	for (const id of ['a', 'ab', 'a1_b2']) assert.deepEqual(problems({}, id), []);
	for (const id of ['', '1a', '_a', 'Ab', '-ab', 'ab-', 'a b'])
		assert.deepEqual(problems({}, id), [
			`${id}: the folder name is not a registry id (${ID_RULE})`
		]);
	assert.equal(String(ID_RE), ID_RULE);
});

test('name and author are non-empty strings', () => {
	for (const key of ['name', 'author'])
		checkKey(
			key,
			['x', ' x '],
			['', '  ', 5, ['x']],
			() => `demo: ${key} must be a non-empty string`
		);
});

test('family is a registry id', () => {
	checkKey(
		'family',
		['a', 'ergopti_2'],
		['A', '', 'a-b', ['demo']],
		() => `demo: family must be a registry id (${ID_RULE})`
	);
});

test('version is semantic', () => {
	checkKey(
		'version',
		['1.2.3', '10.20.30', '1.2.3-rc.1', '1.2.3+build-7Z'],
		['v1.2.3', '1.2', '1.2.3 ', '1.2.3_x', '1.2.3-', '1.2.3-rc_1', '1.2.a', 'a.1.2', ['1.2.3']],
		() => 'demo: version must be semantic (x.y.z)'
	);
});

test('licence is an SPDX-style identifier', () => {
	const file = { licence_file: 'LICENSE' };
	for (const licence of ['MIT', 'X', 'GPL-3.0+'])
		assert.deepEqual(problems({ licence, ...file }), []);
	for (const licence of ['', 'a b', ' MIT', 'MIT ', ['MIT']])
		assert.deepEqual(problems({ licence, ...file }), [
			'demo: licence must be an SPDX-style identifier'
		]);
});

test('homepage and source_url are https URLs', () => {
	for (const key of ['homepage', 'source_url'])
		checkKey(
			key,
			['https://a.org', 'https://a.org/b?c'],
			['http://a.org', 'not a url', '', 7, ['https://a.org']],
			() => `demo: ${key} must be an https URL`
		);
});

test('languages are language tags', () => {
	checkKey(
		'languages',
		[['fr'], ['fra'], ['fr-FR', 'en-GB']],
		[['f'], ['abcd'], ['FR'], ['1fr'], ['fr-fr'], ['fr-F'], ['fr-FRA'], ['fr-'], [' fr'], [['fr']]],
		(value) => `demo: languages has an invalid item ${JSON.stringify(value[0])}`
	);
	assert.deepEqual(problems({ languages: 'fr' }), ['demo: languages must be an array']);
	assert.deepEqual(problems({ languages: [] }), ['demo: languages must not be empty']);
	assert.deepEqual(problems({ languages: ['fr', 'fr'] }), ['demo: languages has duplicates']);
});

test('variants are registry ids, and may be none', () => {
	checkKey(
		'variants',
		[[], ['a', 'b_2']],
		[['A'], [['a']], [3]],
		(value) => `demo: variants has an invalid item ${JSON.stringify(value[0])}`
	);
	assert.deepEqual(problems({ variants: {} }), ['demo: variants must be an array']);
	assert.deepEqual(problems({ variants: ['a', 'a'] }), ['demo: variants has duplicates']);
});

test('platforms are the three systems', () => {
	checkKey(
		'platforms',
		[['linux'], ['macos'], ['windows'], ['windows', 'macos', 'linux']],
		[['bsd'], ['']],
		(value) => `demo: platforms has an invalid item ${JSON.stringify(value[0])}`
	);
	assert.deepEqual(problems({ platforms: [] }), ['demo: platforms must not be empty']);
	assert.deepEqual(problems({ platforms: null }), ['demo: platforms must be an array']);
	assert.deepEqual(problems({ platforms: ['bsd', 'bsd'] }), [
		'demo: platforms has duplicates',
		'demo: platforms has an invalid item "bsd"',
		'demo: platforms has an invalid item "bsd"'
	]);
});

test('geometry and keycode_convention are iso or ansi', () => {
	for (const key of ['geometry', 'keycode_convention'])
		checkKey(key, ['iso', 'ansi'], ['jis', ''], () => `demo: ${key} must be one of iso, ansi`);
});

test('distribution can only be download', () => {
	checkKey(
		'distribution',
		['download'],
		['bundled', ''],
		() => 'demo: distribution can only be "download"'
	);
});

test('a non-commercial licence is only downloaded', () => {
	const file = { licence_file: 'LICENSE' };
	for (const licence of ['NC', 'CC-BY-NC', 'CC-BY-NC-SA-4.0', 'NC-1']) {
		assert.deepEqual(problems({ licence, ...file }), [
			`demo: ${licence} refuses commercial use, so it needs distribution = "download"`
		]);
		assert.deepEqual(problems({ licence, ...file, distribution: 'download' }), []);
	}
	for (const licence of ['XNC', 'NCX', 'CC-BY-SYNC-4', 'CC-NCO-4'])
		assert.deepEqual(problems({ licence, ...file }), []);
});

test('source_sha256 is 64 lowercase hex digits', () => {
	checkKey(
		'source_sha256',
		[HASH],
		[HASH.slice(1), `${HASH}0`, HASH.toUpperCase(), `g${HASH.slice(1)}`, [HASH]],
		() => 'demo: source_sha256 must be 64 lowercase hex digits'
	);
});

test('extension_source names a registry folder', () => {
	checkKey(
		'extension_source',
		['other'],
		['../x', '', ['other']],
		() => 'demo: extension_source must identify a registry folder'
	);
});

test('a licence other than MIT ships its text', () => {
	assert.deepEqual(problems({ licence: 'CC0-1.0' }), [
		'demo: a CC0-1.0 layout must ship its licence text (licence_file)'
	]);
	const asked = [];
	const missing = validateMeta('demo', record({ licence_file: 'COPYING' }), (name) => {
		asked.push(name);
		return false;
	});
	assert.deepEqual(asked, ['COPYING']);
	assert.deepEqual(missing, ['demo: licence_file "COPYING" does not exist']);
	assert.deepEqual(problems({ licence_file: '' }), ['demo: licence_file "" does not exist']);
	assert.deepEqual(problems({ licence_file: 4 }), ['demo: licence_file 4 does not exist']);
});

// ======================
// ======= 2/ xkb =======
// ======================

/** The problems of a record's xkb table. */
const xkb = (table) => problems({ xkb: table });

test('xkb is a table of the two known keys', () => {
	for (const value of [null, [], 'text', 5])
		assert.deepEqual(xkb(value), ['demo: xkb must be a table']);
	assert.deepEqual(xkb({ other: 1 }), ['demo: unknown key xkb.other']);
	assert.deepEqual(xkb({ keysym_overrides: [['a', 'b']], base_level_only: ['a', 'b'] }), []);
});

test('xkb.base_level_only is a non-empty list of distinct texts', () => {
	const key = 'demo: xkb.base_level_only';
	assert.deepEqual(xkb({ base_level_only: 'a' }), [`${key} must be an array`]);
	assert.deepEqual(xkb({ base_level_only: [] }), [`${key} must not be empty`]);
	assert.deepEqual(xkb({ base_level_only: ['a', 'a'] }), [`${key} has duplicates`]);
	assert.deepEqual(xkb({ base_level_only: [' '] }), [`${key} has an invalid item " "`]);
});

test('xkb.keysym_overrides is a non-empty list of pairs', () => {
	const message = 'demo: xkb.keysym_overrides must be a non-empty array of [text, keysym] pairs';
	for (const value of ['ab', [], {}, null])
		assert.deepEqual(xkb({ keysym_overrides: value }), [message]);
	for (const pair of [
		['’', 'U2019'],
		['a', 'A_9z'],
		['a', 'x']
	])
		assert.deepEqual(xkb({ keysym_overrides: [pair] }), []);
	for (const pair of [
		'ab',
		['a'],
		['a', 'b', 'c'],
		['', 'b'],
		[1, 'b'],
		['a', 5],
		['a', ''],
		['a', ' b'],
		['a', 'b '],
		['a', 'b-c']
	])
		assert.deepEqual(xkb({ keysym_overrides: [pair] }), [
			`demo: xkb.keysym_overrides has an invalid pair ${JSON.stringify(pair)}`
		]);
});

test('xkb.keysym_overrides maps a text once, invalid pairs aside', () => {
	assert.deepEqual(
		xkb({
			keysym_overrides: [
				['a', '-'],
				['a', 'b'],
				['a', 'c'],
				['d', 'c']
			]
		}),
		[
			'demo: xkb.keysym_overrides has an invalid pair ["a","-"]',
			'demo: xkb.keysym_overrides maps "a" twice'
		]
	);
});

// ===========================
// ======= 3/ Registry =======
// ===========================

test('variants are mutual, of one family, and never the layout itself', () => {
	const check = (metas) => validateRegistry(new Map(Object.entries(metas)));
	assert.deepEqual(
		check({
			a: { family: 'f', variants: ['b'] },
			b: { family: 'f', variants: ['a'] },
			alone: { family: 'g' }
		}),
		[]
	);
	assert.deepEqual(check({ a: { variants: ['a'] } }), ['a: lists itself as a variant']);
	assert.deepEqual(check({ a: { variants: ['z'] } }), ['a: variant z is not a registry layout']);
	assert.deepEqual(check({ a: { variants: ['b'] }, b: {} }), ['a: variant b does not list a back']);
	assert.deepEqual(
		check({ a: { family: 'f', variants: ['b'] }, b: { family: 'g', variants: ['a'] } }),
		['a: variant b belongs to another family', 'b: variant a belongs to another family']
	);
});

// ============================
// ======= 4/ Keylayout =======
// ============================

const KEYLAYOUT =
	'<keyboard group="126" id="1" name="Demo">\n<layouts>\n<modifierMap id="m">\n' +
	'<keyMapSet id="s">\n<keyMap index="0">\n';

test('a .keylayout has the parts every converter reads', () => {
	const check = (text) => validateKeylayout('demo', Buffer.from(text));
	assert.deepEqual(check(KEYLAYOUT), []);
	for (const tag of ['<layouts>', '<modifierMap', '<keyMapSet', '<keyMap '])
		assert.deepEqual(check(KEYLAYOUT.replace(tag, '<other')), [
			`demo: the .keylayout has no ${tag} element`
		]);
	assert.deepEqual(check(''), [
		'demo: the .keylayout has no <keyboard element',
		'demo: the .keylayout has no <layouts> element',
		'demo: the .keylayout has no <modifierMap element',
		'demo: the .keylayout has no <keyMapSet element',
		'demo: the .keylayout has no <keyMap  element',
		'demo: the <keyboard> element declares no name'
	]);
});

test('a .keylayout is stored as LF without a BOM', () => {
	const check = (...bytes) =>
		validateKeylayout('demo', Buffer.concat([Buffer.from(bytes), Buffer.from(KEYLAYOUT)]));
	assert.deepEqual(check(0x0d), ['demo: the .keylayout contains CR bytes (store it as LF)']);
	assert.deepEqual(check(0xef, 0xbb, 0xbf), ['demo: the .keylayout starts with a BOM']);
	assert.deepEqual(check(0x20, 0xbb, 0xbf), []);
	assert.deepEqual(check(0xef, 0x20, 0xbf), []);
	assert.deepEqual(check(0xef, 0xbb, 0x20), []);
});

test('the keyboard name is the name attribute of the <keyboard> element', () => {
	for (const [text, name] of [
		['<keyboard name="Q">', 'Q'],
		['<keyboard group="1" id="2" name="My name" x="y">', 'My name'],
		['<keyboard\n\tname="Tab">', 'Tab'],
		['<keyboard name  =  "Wide">', 'Wide'],
		['<keyboard name="">', null],
		['<keyboard maxname="Q">', null],
		['<keyboards name="Q">', null],
		['<keyboard> <b name="Q">', null],
		['<other name="Q">', null]
	])
		assert.equal(keyboardName(text), name, text);
});

// ===========================
// ======= 5/ Manifest =======
// ===========================

/** A valid hotstring binding with some fields replaced. */
const binding = (changes = {}) => ({
	category: 'cat_1',
	feature_section: 'hotstrings.sec_1',
	source: 'common',
	...changes
});

/** The problems of a manifest binding its one file, « demo ». */
const bound = (changes, stem = 'demo') =>
	validateExtensionManifest({ hotstring_bindings: { [stem]: binding(changes) } }, [stem]);

test('a manifest without bindings, or with valid ones, has no problem', () => {
	assert.deepEqual(validateExtensionManifest({}, []), []);
	assert.deepEqual(bound({}), []);
	assert.deepEqual(bound({ sections: ['a', 'b_2'] }), []);
	for (const stem of ['a', 'a-b_9']) assert.deepEqual(bound({}, stem), []);
});

test('bindings are a table of tables under file stems', () => {
	for (const value of [null, [], 'text', false])
		assert.deepEqual(validateExtensionManifest({ hotstring_bindings: value }, []), [
			'hotstring_bindings must be a table'
		]);
	for (const stem of ['', 'A', '1a', '_a', '-ab', 'a.b', 'ab '])
		assert.deepEqual(bound({}, stem), [`hotstring binding ${stem} is malformed`]);
	for (const value of [null, [], 'text'])
		assert.deepEqual(validateExtensionManifest({ hotstring_bindings: { demo: value } }, []), [
			'hotstring binding demo is malformed'
		]);
});

test('a binding has the four known fields', () => {
	assert.deepEqual(bound({ extra: 1 }), ['hotstring binding demo has unknown field extra']);
});

test('a binding names a category, a section and the common source', () => {
	const message = 'hotstring binding demo does not name a historical category, section and source';
	for (const changes of [
		...['', 'Cat', '1cat', 'a-b', '-ab', 'ab-', 5, ['cat']].map((category) => ({ category })),
		...[
			'hotstrings.',
			'hotstrings.A',
			'hotstrings.a-b',
			'hotstrings',
			'xhotstrings.ab',
			'hotstrings.1a',
			'other.ab',
			['hotstrings.ab']
		].map((feature_section) => ({ feature_section })),
		...['', 'personal', undefined].map((source) => ({ source }))
	])
		assert.deepEqual(bound(changes), [message], JSON.stringify(changes));
	for (const category of ['a', 'abc']) assert.deepEqual(bound({ category }), []);
	for (const section of ['a', 'abc'])
		assert.deepEqual(bound({ feature_section: `hotstrings.${section}` }), []);
});

test('a section selection is a non-empty list of distinct identifiers', () => {
	for (const sections of [null, 'ab', [], ['a', 'a'], ['a', 'B'], [['a']], ['a', 5]])
		assert.deepEqual(
			bound({ sections }),
			['hotstring binding demo has an invalid section selection'],
			JSON.stringify(sections)
		);
});

test('a binding names a hotstrings file', () => {
	assert.deepEqual(
		validateExtensionManifest({ hotstring_bindings: { demo: binding() } }, ['other']),
		['hotstring binding demo names no hotstrings file']
	);
});

test('the magic key is retired', () => {
	const message = 'magic_key is retired: no layout key is remapped to the magic key';
	for (const value of ['★', '', false])
		assert.deepEqual(validateExtensionManifest({ magic_key: value }, []), [message]);
});
