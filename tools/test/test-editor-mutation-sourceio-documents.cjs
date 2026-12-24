// tools/test/test-editor-mutation-sourceio-documents.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Codec, Documents and Hashes
 * DESCRIPTION:
 * Checks the reading, writing and checking of source documents and the hashes
 * of {editor}/src/common/layout_editor/source_io.js, loaded from the package
 * itself. Expected values come from outside the module: the format document,
 * the published FNV-1a vectors, and Node's own SHA-256. Refusals are checked by
 * their stable code and path, the pair the page translates.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const vm = require('node:vm');
const { loadEditorPackage, scriptPath } = require('./lib/layout-editor-package.cjs');
const {
	test,
	runChecks,
	thrownBy,
	withFields,
	clone,
	structured,
	PLAIN_XML
} = require('./lib/editor-mutation-sourceio.cjs');

const { IO } = loadEditorPackage();
const SOURCE_IO = scriptPath(['src', 'common', 'layout_editor', 'source_io.js']);

// ========================
// ======= 1/ Codec =======
// ========================

test('a TOML text reads as its document and writes back to the same data', () => {
	const doc = structured({ KeyA: { text: 'é🦆' }, KeyB: { action: 'arrow_left' } });
	const text = IO.serialize(doc);
	assert.match(text, /^format = "ergopti-layout"$/m);
	assert.deepEqual(clone(IO.parse(text)), { ok: true, doc: clone(doc) });
});

test('a written source ends with exactly one newline', () => {
	const doc = structured();
	assert.match(IO.serialize(doc), /[^\n]\n$/);
	const write = (stringify) =>
		withFields(globalThis, { exports: { ...globalThis.exports, stringify } }, () =>
			IO.serialize(doc)
		);
	assert.equal(
		write(() => 'a = 1'),
		'a = 1\n',
		'one is added when the codec writes none'
	);
	assert.equal(
		write(() => 'a = 1\n'),
		'a = 1\n',
		'none is added after the codec’s own'
	);
	assert.throws(() => IO.serialize({ ...doc, format: 'other' }), { code: 'source_format' });
});

test('a refused text answers a code and a one-line place, never throws', () => {
	const syntax = IO.parse('format = "ergopti-layout"\nversion = = 1\n');
	assert.equal(syntax.ok, false);
	assert.equal(syntax.error.code, 'toml_syntax');
	assert.deepEqual(Object.keys(syntax.error), ['code', 'path']);
	assert.match(syntax.error.path, /^Invalid TOML document: [^\n]+$/);
	assert.deepEqual(clone(IO.parse('format = "other"\nversion = 1\n[layout]\n[physical]\n')), {
		ok: false,
		error: { code: 'source_format', path: 'format' }
	});
});

test('an error that is no refusal of the format is not turned into one', () => {
	const failing = (error) => () =>
		withFields(
			globalThis,
			{
				exports: {
					...globalThis.exports,
					parse: () => {
						throw error;
					}
				}
			},
			() => IO.parse('')
		);
	for (const error of [
		null,
		undefined,
		new TypeError('internal'),
		Object.assign(new Error('no place'), { code: 'only_a_code' }),
		Object.assign(new Error('no code'), { path: 'only.a.path' })
	])
		assert.equal(thrownBy(failing(error)), error);
});

test('a page without a complete TOML codec refuses by name', () => {
	const { parse, stringify, TomlError } = globalThis.exports;
	const missing = {
		ok: false,
		error: { code: 'toml_codec_missing', path: 'vendor/smol-toml.js' }
	};
	const notAnObject = Object.assign(() => {}, { parse, stringify, TomlError });
	for (const exported of [
		null,
		undefined,
		notAnObject,
		{ stringify, TomlError },
		{ parse, TomlError },
		{ parse: 'parse', stringify, TomlError },
		{ parse, stringify: 'stringify', TomlError }
	])
		assert.deepEqual(
			withFields(globalThis, { exports: exported }, () => clone(IO.parse(''))),
			missing
		);
	// A page that never loaded the prelude has no `exports` at all. The context
	// takes `process` because a mutation run selects its mutant there.
	const bare = vm.createContext({ process, LayoutSource: globalThis.LayoutSource });
	vm.runInContext(fs.readFileSync(SOURCE_IO, 'utf8'), bare, { filename: SOURCE_IO });
	assert.deepEqual(clone(vm.runInContext('LayoutSourceIO.parse("")', bare)), missing);
});

test('a document is checked without being changed', () => {
	const doc = structured();
	const before = clone(doc);
	assert.deepEqual(clone(IO.check(doc)), { ok: true });
	assert.deepEqual(clone(doc), before);
	doc.layers[0].keys.KeyA = { dead_key: 'gone' };
	assert.deepEqual(clone(IO.check(doc)), {
		ok: false,
		error: { code: 'source_reference', path: 'layers[0].keys.KeyA.dead_key' }
	});
});

// ============================
// ======= 2/ Documents =======
// ============================

test('a new source is the smallest document the format accepts', () => {
	assert.deepEqual(clone(IO.create('my_layout', 'My layout')), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'my_layout', name: 'My layout' },
		physical: { base: 'iso' },
		layers: [{ id: 'base', required: [], optional: [], keys: {} }]
	});
	assert.throws(() => IO.create('Not an id', 'x'), { code: 'source_invalid', path: 'layout.id' });
});

test('only a source that keeps its .keylayout is a preserved import', () => {
	assert.equal(IO.isPreserved(structured()), false);
	assert.equal(IO.isPreserved(IO.importKeylayout(PLAIN_XML, 'plain', 'iso')), true);
});

test('the editor always shows the four character levels', () => {
	assert.deepEqual(clone(IO.LEVEL_LAYERS), [
		{ id: 'base', required: [] },
		{ id: 'shift', required: ['shift'] },
		{ id: 'altgr', required: ['alt'] },
		{ id: 'shift_altgr', required: ['shift', 'alt'] }
	]);
});

test('free text becomes an identifier the format accepts', () => {
	const cases = [
		['Bépo Été', 'l', 'bepo_ete'],
		['Ergo-L  (v2)', 'l', 'ergo_l_v2'],
		['  Neo 2!! ', 'l', 'neo_2'],
		['__a__', 'l', 'a'],
		['2 mains', 'l', 'l_2_mains'],
		['1 2', 'l', 'l_1_2'],
		['x9', 'l', 'x9'],
		['日本', 'l', 'l'],
		['', 'layout_', 'layout'],
		[42, 'n', 'n_42']
	];
	for (const [text, fallback, id] of cases) {
		assert.equal(IO.identifierFrom(text, fallback), id, JSON.stringify(text));
		assert.deepEqual(clone(IO.check(IO.create(id, 'x'))), { ok: true });
	}
});

// =========================
// ======= 3/ Hashes =======
// =========================

test('SHA-256 is the standard one at every padding boundary', () => {
	const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
	assert.equal(
		IO.sha256Hex(new TextEncoder().encode('abc')),
		'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
		'FIPS 180-4 example'
	);
	for (let size = 0; size <= 130; size++) {
		const bytes = new Uint8Array(size).map((_, i) => (i * 31 + size * 7) & 0xff);
		assert.equal(IO.sha256Hex(bytes), digest(bytes), `${size} bytes`);
	}
});

test('FNV-1a hashes the UTF-8 bytes as eight hex digits', () => {
	// The 32-bit test vectors of the FNV reference (Fowler, Noll, Vo).
	for (const [text, hash] of [
		['', '811c9dc5'],
		['a', 'e40c292c'],
		['b', 'e70c2de5'],
		['foobar', 'bf9cf968']
	])
		assert.equal(IO.fnv1a32(text), hash, JSON.stringify(text));
	// Computed with integers of unbounded size, so without the module's 32-bit steps.
	const reference = (text) => {
		let hash = 0x811c9dc5n;
		for (const byte of Buffer.from(text, 'utf8'))
			hash = ((hash ^ BigInt(byte)) * 0x01000193n) % 2n ** 32n;
		return hash.toString(16).padStart(8, '0');
	};
	for (let index = 0; index < 64; index++)
		assert.equal(IO.fnv1a32(`é${index}`), reference(`é${index}`));
	assert.match(IO.fnv1a32('x2'), /^0[0-9a-f]{7}$/, 'a leading zero is kept');
	assert.equal(IO.fnv1a32('x2'), reference('x2'));
});

runChecks('codec, documents and hashes');
