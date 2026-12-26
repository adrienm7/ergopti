// packages/features/hotstrings/tests/web/unit/adapter.test.js

/**
 * What the adapter and the output grammar answer for small planted
 * projections: the hotstring each flag gives, every refusal of a document that
 * is not this projection, and the edges of the token grammar no shipped entry
 * reaches.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	CATALOGUE_FORMAT,
	catalogueHotstrings,
	checkIndex,
	defaultSelection,
	familiesToLoad,
	familySections,
	loadCatalogue,
	matcherOptions,
	parseOutput,
	toMatcherOutput
} from '../../../src/web/index.js';

const VOCABULARY = {
	maxRepeat: 3,
	keys: [['enter', 'return'], ['tab'], ['left'], ['f1'], ['num_1']]
};
const FLAGS = { word: 1, auto: 2, caseSensitive: 4, strict: 8, final: 16 };

/** One planted section. */
const section = (id, count, more) => ({
	id,
	count,
	priority: 5,
	defaultEnabled: true,
	recommended: true,
	...more
});

/** A planted index of two families; `more` replaces its fields. */
const index = (more) => ({
	format: 1,
	flags: FLAGS,
	marker: '★',
	terminators: [
		{ key: 'space', chars: [' '], consume: false },
		{ key: 'star', chars: ['★', '☆'], consume: true },
		{ key: 'enter', chars: ['\r', '\n'], consume: false }
	],
	outputVocabulary: VOCABULARY,
	families: [
		{
			id: 'one',
			file: 'one.json',
			bytes: 10,
			defaultEnabled: true,
			recommended: false,
			sections: [section('a', 1), section('b', 1, { defaultEnabled: false, priority: 7 })]
		},
		{
			id: 'two',
			file: 'two.json',
			bytes: 20,
			defaultEnabled: false,
			recommended: true,
			sections: [section('c', 1, { recommended: false }), section('d', 0)]
		}
	],
	...more
});

/** The planted family file of an id. */
const file = (id, sections) => ({ format: 1, family: id, sections });
const FILES = {
	one: file('one', { a: [['aa', 'A', 0]], b: [['bb', 'B', 0]] }),
	two: file('two', { c: [['cc', 'C', 0]], d: [] })
};

/** The hotstring a row of section one.a becomes. */
const mapped = (row) => {
	const files = { one: file('one', { a: [row], b: FILES.one.sections.b }) };
	return catalogueHotstrings(index(), files, ['one.a'])[0];
};

/** Asserts a refusal by its class and by what it says. */
const refuses = (run, type, message) =>
	assert.throws(run, (error) => error.constructor === type && message.test(error.message));

test('a row without flags waits for an end character, with the section priority', () => {
	assert.deepEqual(mapped(['btw', 'by the {way}', 0]), {
		trigger: 'btw',
		output: 'by the {{way}}',
		expand: 'terminator',
		terminator: 'echo',
		caseSensitive: false,
		wordStart: false,
		priority: 5,
		tags: ['one', 'one.a']
	});
});

test('each flag alone changes its own field, and a row priority wins', () => {
	const base = mapped(['a', 'b', 0]);
	assert.deepEqual(mapped(['a', 'b', FLAGS.word]), { ...base, wordStart: true });
	assert.deepEqual(mapped(['a', 'b', FLAGS.auto]), { ...base, expand: 'immediate' });
	assert.deepEqual(mapped(['a', 'b', FLAGS.caseSensitive]), { ...base, conformCase: false });
	assert.deepEqual(mapped(['a', 'b', FLAGS.strict]), { ...base, caseSensitive: true });
	assert.deepEqual(mapped(['a', 'b', FLAGS.strict | FLAGS.caseSensitive]), {
		...base,
		caseSensitive: true
	});
	assert.deepEqual(mapped(['a', 'b', FLAGS.final]), { ...base, finalResult: true });
	assert.deepEqual(mapped(['a', 'b', 0, 0]), { ...base, priority: 0 });
});

test('the selections take only the sections whose family and own switch are on', () => {
	assert.deepEqual([...defaultSelection(index(), 'default')], ['one.a']);
	assert.deepEqual([...defaultSelection(index(), 'recommended')], ['two.d']);
});

test('the terminators are joined, and only the consumed ones are consumed', () => {
	assert.deepEqual(matcherOptions(index()), {
		terminators: ' ★☆\r\n',
		consumed: '★☆',
		magicKey: '★'
	});
});

test('the hotstrings come in menu order, from a map as from an object', () => {
	const selection = ['two.c', 'one.b', 'one.a'];
	const triggers = (files) => catalogueHotstrings(index(), files, selection).map((h) => h.trigger);
	assert.deepEqual(triggers(FILES), ['aa', 'bb', 'cc']);
	assert.deepEqual(triggers(new Map(Object.entries(FILES))), ['aa', 'bb', 'cc']);
	assert.deepEqual(familySections(index(), 'one'), ['one.a', 'one.b']);
});

test('only the needed families are fetched, in index order', async () => {
	assert.deepEqual(familiesToLoad(index(), ['two.c', 'one.b']), [
		{ id: 'one', file: 'one.json', bytes: 10 },
		{ id: 'two', file: 'two.json', bytes: 20 }
	]);
	const selection = new Set(['two.c']).values();
	const asked = [];
	const list = await loadCatalogue(index(), selection, async (name) => {
		asked.push(name);
		return FILES.two;
	});
	assert.deepEqual(asked, ['two.json']);
	assert.deepEqual(
		list.map((h) => h.trigger),
		['cc']
	);
});

test('a document that is not this projection is refused with its reason', () => {
	const format = /the index is not format 1$/;
	assert.equal(CATALOGUE_FORMAT, 1);
	const good = index();
	assert.equal(checkIndex(good), good);
	for (const bad of [null, undefined, index({ format: 2 })])
		refuses(() => checkIndex(bad), TypeError, format);
	for (const more of [{ families: {} }, { flags: null }, { marker: 1 }])
		refuses(() => checkIndex(index(more)), TypeError, /no families, flags or marker/);
	for (const more of [{ terminators: {} }, { outputVocabulary: null }])
		refuses(() => checkIndex(index(more)), TypeError, /no terminators or vocabulary/);
});

test('every entry point refuses an index of another format', () => {
	const bad = index({ format: 2 });
	for (const run of [
		() => familySections(bad, 'one'),
		() => defaultSelection(bad, 'default'),
		() => familiesToLoad(bad, []),
		() => matcherOptions(bad),
		() => catalogueHotstrings(bad, {}, [])
	])
		refuses(run, TypeError, /format/);
});

test('an unknown name is refused with what was asked', () => {
	const needs = (identity) => () => familiesToLoad(index(), [identity]);
	refuses(() => familySections(index(), 'nine'), RangeError, /no family nine/);
	refuses(() => defaultSelection(index(), 'all'), RangeError, /no selection mode all/);
	refuses(needs('nine.a'), RangeError, /no family nine/);
	refuses(needs('one.z'), RangeError, /no section one\.z/);
	for (const identity of ['onea', '.a', 7])
		refuses(needs(identity), RangeError, /is no section identity/);
	// A one-letter family is an identity: it is refused as unknown, not as malformed.
	refuses(needs('o.a'), RangeError, /no family o$/);
});

test('a missing or stale family file is refused with its name', () => {
	const read = (document) => () => catalogueHotstrings(index(), { one: document }, ['one.a']);
	refuses(read(undefined), RangeError, /family one is not loaded/);
	const wrong = /one\.json is not family one/;
	for (const document of [{ ...FILES.one, format: 2 }, FILES.two])
		refuses(read(document), TypeError, wrong);
	for (const a of [undefined, [], 'x'])
		refuses(
			read(file('one', { a, b: FILES.one.sections.b })),
			TypeError,
			/disagrees with the index on a/
		);
});

test('loading without a loader fails before anything is read', async () => {
	await assert.rejects(
		loadCatalogue(index(), ['one.a'], 'one.json'),
		(error) => error instanceof TypeError && /loadFamily must be a function/.test(error.message)
	);
});

test('a code point group types its character up to the limits of the drivers', () => {
	const text = (output) => parseOutput(output, VOCABULARY).text;
	assert.equal(text('{u+41}'), 'A');
	assert.equal(text('{U+000041}'), 'A');
	assert.equal(text('{U+10FFFF}'), '\u{10FFFF}');
	assert.equal(text('{U+20}'), ' ');
	assert.equal(text('{U+7E}'), '~');
	assert.equal(text('{U+A0}'), '\u00A0');
	assert.equal(text('{U+D7FF}'), '\uD7FF');
	assert.equal(text('{U+E000}'), '\uE000');
	for (const kept of [
		'{U+0000041}',
		'{U+110000}',
		'{U+D800}',
		'{U+DFFF}',
		'{U+1F}',
		'{U+7F}',
		'{U+9F}',
		'{U+0}',
		'xU+41}',
		'{xU+41}',
		'{U+41x}',
		'{U+}'
	])
		assert.equal(text(kept), kept, kept);
});

test('a key group presses its key, repeated up to the vocabulary limit', () => {
	const tokens = (output) => parseOutput(output, VOCABULARY).tokens;
	assert.deepEqual(tokens('{Return}{LEFT 3}{num_1}{f1}'), [
		{ key: 'enter', count: 1 },
		{ key: 'left', count: 3 },
		{ key: 'num_1', count: 1 },
		{ key: 'f1', count: 1 }
	]);
	for (const kept of [
		'{left 4}',
		'{left 0}',
		'{left 2x}',
		'{x left}',
		'{_tab}',
		'{ tab}',
		'{tab }',
		'{nope}',
		'{}',
		'{tab',
		// Unclosed: its last letter is not the missing brace.
		'{tabx'
	])
		assert.deepEqual(tokens(kept), [{ text: kept }], kept);
});

test('a line break is one Enter, a tab is Tab, and the text around them is kept', () => {
	assert.deepEqual(parseOutput('a\r\nb\rc\nd\te', VOCABULARY), {
		tokens: [
			{ text: 'a' },
			{ key: 'enter', count: 1 },
			{ text: 'b' },
			{ key: 'enter', count: 1 },
			{ text: 'c' },
			{ key: 'enter', count: 1 },
			{ text: 'd' },
			{ key: 'tab', count: 1 },
			{ text: 'e' }
		],
		text: 'abcde',
		hasKeys: true
	});
});

test('brace groups type a brace, and a lone brace stays literal', () => {
	assert.deepEqual(parseOutput('a{{}b{}}c', VOCABULARY), {
		tokens: [{ text: 'a{b}c' }],
		text: 'a{b}c',
		hasKeys: false
	});
	assert.deepEqual(parseOutput('{{tab}', VOCABULARY).tokens, [
		{ text: '{' },
		{ key: 'tab', count: 1 }
	]);
	assert.deepEqual(parseOutput('', VOCABULARY).tokens, []);
	assert.equal(toMatcherOutput('a{{}b}', VOCABULARY), 'a{{b}}');
	refuses(() => toMatcherOutput('a{tab}', VOCABULARY), RangeError, /"a\{tab\}" presses a key/);
});

test('the first key naming a word wins, and the index of a vocabulary is its own', () => {
	const doubled = {
		maxRepeat: 1,
		keys: [
			['first', 'x'],
			['second', 'x']
		]
	};
	assert.deepEqual(parseOutput('{x}', doubled).tokens, [{ key: 'first', count: 1 }]);
	const other = { maxRepeat: 1, keys: [['other', 'x']] };
	assert.deepEqual(parseOutput('{x}', other).tokens, [{ key: 'other', count: 1 }]);
});

test('a vocabulary is indexed once, however many outputs are parsed with it', () => {
	let reads = 0;
	const counted = {
		maxRepeat: 1,
		get keys() {
			reads += 1;
			return [['tab']];
		}
	};
	parseOutput('{tab}', counted);
	const first = reads;
	assert.ok(first > 0);
	assert.deepEqual(parseOutput('{tab}', counted).tokens, [{ key: 'tab', count: 1 }]);
	assert.equal(reads, first);
});

test('a vocabulary of another shape and a non-string output are refused', () => {
	const shape = /not index\.json outputVocabulary/;
	for (const vocabulary of [
		null,
		undefined,
		{ keys: [] },
		{ maxRepeat: 1.5, keys: [] },
		{ maxRepeat: 0, keys: [] },
		{ maxRepeat: 1, keys: {} }
	])
		refuses(() => parseOutput('a', vocabulary), TypeError, shape);
	for (const names of [[], 'tab', ['tab', 1]])
		refuses(
			() => parseOutput('a', { maxRepeat: 1, keys: [names] }),
			TypeError,
			/not \[id, \.\.\.aliases\]/
		);
	assert.equal(parseOutput('a', { maxRepeat: 1, keys: [] }).text, 'a');
	refuses(() => parseOutput(undefined, VOCABULARY), TypeError, /must be a string/);
});
