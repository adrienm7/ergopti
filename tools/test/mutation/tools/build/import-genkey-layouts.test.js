// tools/test/mutation/tools/build/import-genkey-layouts.test.js

/**
 * ==============================================================================
 * MODULE: genkey Layout Import Behaviour Tests
 * DESCRIPTION:
 * How each file of a genkey checkout is classified (imported, duplicate, left
 * out), the identity it gets, and what the command writes, on a small library
 * and an in-memory checkout.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import kla from '../../../../build/imports/import-kla-layouts.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { loadTool, memoryFs } = loader;
const TOOL = 'imports/import-genkey-layouts.cjs';
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const DIR = path.resolve('/genkey');
const rowsOf = (cells) =>
	Object.fromEntries(Object.entries(cells).map(([code, char]) => [code, [char]]));
const DATA = {
	model: {
		modifier_keys: { left: 'ShiftLeft' },
		fingerings: {
			standard: { KeyA: 1, KeyB: 1, KeyC: 1, ShiftLeft: 1, NotDigit1: 1, Space: 1, Digit1: 1 }
		}
	},
	layouts: [
		{ id: 'other', name: 'Other', source: 'x', rows: rowsOf({ KeyA: 'q', Digit1: '9' }) },
		{
			id: 'qwerty',
			name: 'QWERTY',
			source: 'x',
			rows: rowsOf({ KeyA: 'a', KeyB: 'b', KeyC: 'c', NotDigit1: 'n', Digit1: '1' })
		},
		{ id: 'twin', name: 'Twin', source: 'x', rows: rowsOf({ KeyA: 'a', KeyB: 'b', Digit1: '1' }) },
		{ id: 'earlier', name: 'Earlier', source: 'genkey', rows: rowsOf({ KeyA: 'e', Digit1: '1' }) }
	]
};
const LIBRARY_JSON = {
	sources: { x: { name: 'X' }, genkey: { name: 'stale' } },
	layouts: [
		{ id: 'other', source: 'x' },
		{ id: 'earlier', source: 'genkey' }
	],
	not_imported: [
		{ source: 'genkey', source_path: 'stale' },
		{ source: 'x', source_path: 'kept' }
	]
};

/** A genkey file as the fake reader reads it. */
const file = (name, cells, more = {}) =>
	JSON.stringify({
		layout: { name, fingering: 'angle', rows: rowsOf(cells) },
		unmapped: [],
		...more
	});

/**
 * The tool over a checkout and the small library.
 * @param {Object<string, string>} layouts - File name → text.
 * @param {object} [options] - loadTool's options, and the library.
 * @returns {object} loadTool's result, with memory and the codes compared.
 */
function load(layouts, { library = LIBRARY_JSON, ...options } = {}) {
	const files = Object.entries(layouts).map(([name, text]) => [
		path.join(DIR, 'layouts', name),
		text
	]);
	const memory = memoryFs({ ...Object.fromEntries(files), [LIBRARY]: JSON.stringify(library) });
	const compared = [];
	const tool = loadTool(TOOL, {
		...options,
		stubs: {
			'node:fs': memory,
			'./import-kla-layouts.cjs': {
				signature(rows, codes) {
					compared.push(codes);
					return kla.signature(rows, codes);
				},
				loadReaders: () => ({
					DATA,
					F: {
						// The real reader splits the text into lines: bytes would not do.
						fromGenkey(text) {
							assert.equal(typeof text, 'string');
							return JSON.parse(text);
						}
					}
				})
			}
		}
	});
	return { ...tool, memory, compared };
}

const classify = (layouts) => load(layouts).exports.classify(DIR);

test('a new arrangement is imported with its keys, but Space and empty cells', () => {
	const { imported, notImported, library } = classify({
		'My--New Layout': file('My New', { KeyA: 'z', KeyB: null, KeyC: ';', Space: ' ' })
	});
	assert.deepEqual(notImported, []);
	assert.deepEqual(library, LIBRARY_JSON);
	assert.deepEqual(imported, [
		{
			id: 'my_new_layout',
			name: 'My New',
			language: 'en',
			source: 'genkey',
			source_path: 'layouts/My--New Layout',
			fingering: 'angle',
			keys: { KeyA: 'z', KeyC: ';' }
		}
	]);
});

test('files are read in name order, templates by their first character', () => {
	const { imported, notImported } = classify({
		b: file('B', { KeyA: 'y' }),
		a_b: file('A', { KeyA: 'x' }),
		_generate: 'not read'
	});
	assert.deepEqual(
		imported.map((entry) => entry.id),
		['a_b', 'b']
	);
	assert.deepEqual(notImported, [
		{
			source: 'genkey',
			source_path: 'layouts/_generate',
			reason: "genkey's generation template, not a layout"
		}
	]);
});

test('a file with keys beyond the rows names them all', () => {
	const { imported, notImported } = classify({
		wide: file(
			'Wide',
			{ KeyA: 'x' },
			{ unmapped: [{ detail: '0:13 (a)' }, { detail: '1:12 (b)' }] }
		)
	});
	assert.deepEqual(imported, []);
	assert.deepEqual(notImported, [
		{
			source: 'genkey',
			source_path: 'layouts/wide',
			reason: 'keys beyond the three letter rows: 0:13 (a) 1:12 (b)'
		}
	]);
});

test('a letter on two keys leaves the file out; a sign or a longer cell does not', () => {
	const { imported, notImported } = classify({
		signs: file('Signs', { KeyA: ';', KeyB: ';', KeyC: 'v' }),
		longer: file('Longer', { KeyA: 'a1', KeyB: 'a1', Space: '1a', NotDigit1: '1a' }),
		twice: file('Twice', { KeyA: 'z', KeyB: 'é', KeyC: 'é', Space: 'z', Digit1: 'z' })
	});
	assert.deepEqual(
		imported.map((entry) => entry.id),
		['longer', 'signs']
	);
	assert.deepEqual(notImported, [
		{ source: 'genkey', source_path: 'layouts/twice', reason: 'places z é on two keys' }
	]);
});

test('repeated letters come once each, sorted, and only from text cells', () => {
	const { repeatedLetters } = load({}, { expose: ['repeatedLetters'] }).internals;
	const cell = ['q'];
	assert.deepEqual(
		repeatedLetters({ a: ['z'], b: ['z'], c: ['a'], d: ['a'], e: ['z'], f: ['m'] }),
		['a', 'z']
	);
	assert.deepEqual(repeatedLetters({ a: [cell], b: [cell], c: [null], d: [null] }), []);
});

test('an arrangement with the letters and US digits of a library layout is its duplicate', () => {
	const { imported, notImported } = classify({
		copy: file('Copy', { KeyA: 'a', KeyB: 'b' }),
		// Only a genkey entry of the library holds this one: it is imported again.
		earlier: file('Earlier', { KeyA: 'e' }),
		later: file('Later', { KeyA: 'e' })
	});
	assert.deepEqual(notImported, [
		{
			source: 'genkey',
			source_path: 'layouts/copy',
			reason: 'the same letters and digits as a library layout',
			same_as: 'twin'
		},
		{
			source: 'genkey',
			source_path: 'layouts/later',
			reason: 'the same letters and digits as a library layout',
			same_as: 'earlier'
		}
	]);
	assert.deepEqual(
		imported.map(({ id, name }) => [id, name]),
		[['earlier', 'Earlier']]
	);
});

test('the modifier keys are not compared', () => {
	const { exports, compared } = load({ a: file('A', { KeyA: 'x' }) });
	exports.classify(DIR);
	assert.equal(compared.length, 4);
	for (const codes of compared)
		assert.deepEqual(codes, ['KeyA', 'KeyB', 'KeyC', 'NotDigit1', 'Space', 'Digit1']);
});

test('a taken id or name says the layout is genkey’s', () => {
	const { imported } = classify({
		QWERTY: file('Q', { KeyA: 'r' }),
		'a-b': file('Same', { KeyA: 's' }),
		a_b: file('Fresh', { KeyA: 't' }),
		c: file('Same', { KeyA: 'u' }),
		d: file('Twin', { KeyA: 'v' }),
		e: file('Fresh (genkey)', { KeyA: 'w' })
	});
	assert.deepEqual(
		imported.map(({ id, name }) => [id, name]),
		[
			['qwerty_genkey', 'Q (genkey)'],
			['a_b', 'Same'],
			['a_b_genkey', 'Fresh (genkey)'],
			['c', 'Same (genkey)'],
			['d', 'Twin (genkey)'],
			['e', 'Fresh (genkey) (genkey)']
		]
	);
});

const CHECKOUT = {
	_t: 'x',
	copy: file('Copy', { KeyA: 'a', KeyB: 'b' }),
	fresh: file('Fresh', { KeyA: 'z' })
};
const LEFT_OUT = [
	{
		source: 'genkey',
		source_path: 'layouts/_t',
		reason: "genkey's generation template, not a layout"
	},
	{
		source: 'genkey',
		source_path: 'layouts/copy',
		reason: 'the same letters and digits as a library layout',
		same_as: 'twin'
	}
];

test('the command replaces the genkey entries and keeps the others', () => {
	const { memory, out } = load(CHECKOUT, { argv: [DIR], main: true });
	assert.deepEqual(memory.written, [LIBRARY]);
	const text = memory.store.get(LIBRARY);
	const library = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(library, null, '\t')}\n`);
	// The committed source, licence fields included.
	const { genkey } = JSON.parse(fs.readFileSync(LIBRARY, 'utf8')).sources;
	assert.deepEqual([genkey.licence_id, genkey.reencoded], ['GPL-3.0', true]);
	assert.deepEqual(library.sources, { x: { name: 'X' }, genkey });
	assert.deepEqual(
		library.layouts.map((entry) => entry.id),
		['other', 'fresh']
	);
	assert.deepEqual(library.not_imported, [{ source: 'x', source_path: 'kept' }, ...LEFT_OUT]);
	assert.deepEqual(out, [
		'import-genkey-layouts — 1 imported, 2 not imported (1 duplicates)',
		"  layouts/_t: genkey's generation template, not a layout",
		'  layouts/copy: the same letters and digits as a library layout (twin)'
	]);
});

test('a library without not_imported gets one', () => {
	const { memory } = load(CHECKOUT, {
		argv: [DIR],
		main: true,
		library: { sources: {}, layouts: [] }
	});
	assert.deepEqual(JSON.parse(memory.store.get(LIBRARY)).not_imported, LEFT_OUT);
});

test('nothing runs on require, and the command needs a checkout', () => {
	const idle = load(CHECKOUT, { argv: [DIR] });
	assert.deepEqual([idle.memory.written, idle.out], [[], []]);
	const usage = {
		message: `usage: node ${repoPaths.rel('tools.build', 'imports/import-genkey-layouts.cjs')} <checkout of semilin/genkey>`
	};
	assert.throws(() => load(CHECKOUT, { main: true }), usage);
	assert.throws(() => load({}, { argv: [DIR], main: true }), usage);
});

test('a folder without layouts is refused as a wrong checkout', () => {
	// The name leads out of the layouts folder: the checkout exists without one.
	assert.throws(() => load({ '../readme': 'not genkey' }, { argv: [DIR], main: true }), {
		message: /^usage: node /
	});
});
