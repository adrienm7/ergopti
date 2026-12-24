// tools/test/mutation/tools/build/build-dictionaries.test.js

/**
 * ==============================================================================
 * MODULE: Dictionary Builder Mutation Suite
 * DESCRIPTION:
 * Pins tools/build/build-dictionaries.cjs on synthetic inputs held in memory:
 * the exact dictionary and neighbour files, every threshold on both sides, the
 * check mode and each reported problem.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './lib/load-module.js';

const ROOT = repoPaths.REPO_ROOT;
const SHARED = path.join(ROOT, 'apps/ergoptia/src/_shared');
const DATA = path.join(SHARED, 'dictionary/data');
const OUT = path.join(DATA, 'dictionaries');
const SOURCES = path.join(OUT, 'sources.json');
const CHARSET = path.join(DATA, 'charset.txt');
const CONSTANTS = path.join(DATA, 'constants.toml');
const NEIGHBOURS = path.join(DATA, 'keyboard_neighbours.txt');
const LAYOUT = repoPaths.abs('layouts.registry', 'ergopti', 'sources', 'ergopti.toml');
const PHYSICAL = path.join(SHARED, 'layouts/data/keycodes/physical_keys.json');
const AV = path.join(ROOT, 'tools/ci/windows-exe-av-surface.json');

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

// Charset order is deliberately not alphabetical.
const CHARSET_TEXT = [
	'# comment line',
	'',
	'b B b',
	'a A a',
	'é É e',
	'e E e',
	'c C c',
	'd D d',
	'à À a',
	'z Z z',
	''
].join('\n');

/**
 * Loads the builder over an in-memory tree.
 * @param {Object<string,string>} files Extra files.
 * @param {object} [options] Loader options.
 * @returns {object} The loaded tool with its filesystem.
 */
function builder(files = {}, options = {}) {
	const fs = memoryFs({ [CHARSET]: CHARSET_TEXT, ...files });
	const tool = load('build-dictionaries.cjs', {
		modules: { fs },
		expose: [
			'frenchWords',
			'englishWords',
			'renderDictionary',
			'renderNeighbours',
			'option',
			'main'
		],
		...options
	});
	return { ...tool, fs };
}

const charsetOf = (tool) => tool.exports.readCharset();

test('only the four helpers are exported', () => {
	assert.deepEqual(Object.keys(builder().exports), ['fold', 'normalise', 'readCharset', 'zipf10']);
});

test('the charset reads its letters in file order, skipping comments and blanks', () => {
	const letters = charsetOf(builder());
	assert.deepEqual([...letters.keys()], ['b', 'a', 'é', 'e', 'c', 'd', 'à', 'z']);
	assert.deepEqual(letters.get('é'), { upper: 'É', base: 'e' });
});

test('a charset line missing any of its three fields is refused', () => {
	for (const line of [' A a', 'a  a', 'a A']) {
		const tool = builder({ [CHARSET]: `${line}\n` });
		assert.throws(() => tool.exports.readCharset(), {
			message: `charset.txt: malformed line « ${line} »`
		});
	}
});

test('normalise composes, lowers and refuses unknown characters', () => {
	const tool = builder();
	const charset = charsetOf(tool);
	assert.equal(tool.exports.normalise('E\u0301Ba', charset), 'éba');
	assert.equal(tool.exports.normalise('ab’c', charset), null);
	assert.equal(tool.exports.normalise('', charset), '');
	assert.equal(tool.exports.fold('éàbz', charset), 'eabz');
});

test('zipf10 is ten times the zipf value, at least 1 for a counted word', () => {
	const { zipf10 } = builder().exports;
	assert.equal(zipf10(0), 0);
	assert.equal(zipf10(-1), 0);
	assert.equal(zipf10(Number.NaN), 0);
	assert.equal(zipf10(1e-9), 1);
	assert.equal(zipf10(1), 30);
	assert.equal(zipf10(2), 33);
	assert.equal(zipf10(1000), 60);
});

test('French words keep the highest frequency of each known form', () => {
	for (const eol of ['\n', '\r\n']) {
		const tsv = [
			'x\t1_Mot\t11_FreqOrtho',
			'0\tAb\t1',
			'0\tab\t1000',
			'0\tcd\t1000',
			'0\tcd\t1',
			'0\tq\t5',
			'',
			''
		].join(eol);
		const tool = builder({ '/lex': tsv });
		const words = tool.internals.frenchWords('/lex', charsetOf(tool));
		assert.deepEqual(
			[...words],
			[
				['ab', 60],
				['cd', 60]
			]
		);
	}
});

test('the Lexique columns may come first', () => {
	for (const [header, row] of [
		['1_Mot\t11_FreqOrtho', 'ab\t1'],
		['11_FreqOrtho\t1_Mot', '1\tab']
	]) {
		const tool = builder({ '/lex': `${header}\n${row}\n` });
		assert.deepEqual([...tool.internals.frenchWords('/lex', charsetOf(tool))], [['ab', 30]]);
	}
});

test('a marker inside an English word does not rescue it', () => {
	const tool = builder({ '/words': 'c%d\n', '/counts': 'cd 1\n' });
	assert.deepEqual([...tool.internals.englishWords('/words', '/counts', charsetOf(tool))], []);
});

test('words of equal frequency are ordered by code point', () => {
	const text = render([
		['cab', 40],
		['bab', 40],
		['dab', 40]
	]);
	assert.deepEqual(section(text, 'frequent'), ['40\tbab cab dab']);
});

test('neighbours follow the charset order, whatever the key order', () => {
	const lines = neighbourLines({
		K1: ['c', iso(2, 0)],
		K2: ['a', iso(2, 1)],
		K3: ['b', iso(2, 2)],
		K4: ['d', iso(3, 1)]
	});
	assert.deepEqual(lines, ['b a', 'a bcd', 'c a', 'd a']);
});

test('a word matching any forbidden pattern is dropped', () => {
	const av = JSON.stringify({ bundle: { forbidden: { a: '^ca', b: '^ba' } } });
	const tool = builder(tree([english()], { [AV]: av }));
	tool.internals.main([]);
	assert.deepEqual(section(tool.fs.store.get(EN_TXT), 'lexicon'), ['ab\tab']);
});

test('a Lexique table without either column is refused', () => {
	for (const header of ['1_Mot\tother', 'other\t11_FreqOrtho']) {
		const tool = builder({ '/lex': `${header}\n` });
		assert.throws(() => tool.internals.frenchWords('/lex', charsetOf(tool)), {
			message: 'Lexique: 1_Mot or 11_FreqOrtho column missing'
		});
	}
});

test('English words strip list markers and rank by merged subtitle counts', () => {
	const tool = builder({
		'/words': ['ab!+', 'cd%', 'za', 'a%b', 'de', 'bq', ''].join('\n'),
		// Lines lacking a word or a count add nothing to the total.
		'/counts': ['Ab 1', 'ab 1', 'cd 999998', 'de 0', ' 500000', 'zz', ''].join('\n')
	});
	const words = tool.internals.englishWords('/words', '/counts', charsetOf(tool));
	assert.deepEqual(
		[...words],
		[
			['ab', 33],
			['cd', 90],
			['za', 0],
			['de', 0]
		]
	);
});

test('an English word listed twice keeps one entry', () => {
	const tool = builder({ '/words': 'ab\nAb!\n', '/counts': 'ab 1\n' });
	const words = tool.internals.englishWords('/words', '/counts', charsetOf(tool));
	assert.deepEqual([...words], [['ab', 90]]);
});

const SOURCE = { title: 'T', spdx: 'S-1', attribution: 'By A' };

/**
 * Constants with every threshold, overridable per test.
 * @param {object} [build] [build] overrides.
 * @param {object} [completion] [completion] overrides.
 * @param {object} [correction] [correction] overrides.
 * @returns {object} Parsed constants.
 */
const constantsOf = (build = {}, completion = {}, correction = {}) => ({
	build: {
		completion_bucket_length: 2,
		frequent_min_zipf10: 20,
		accent_min_zipf10: 30,
		accent_margin_zipf10: 10,
		completion_vocabulary_size: 100,
		...build
	},
	completion: { min_prefix_length: 2, min_extra_letters: 1, min_zipf10: 25, ...completion },
	correction: { min_candidate_zipf10: 25, ...correction }
});

/**
 * Renders a word table.
 * @param {[string, number][]} entries Words.
 * @param {object} [constants] Constants.
 * @returns {string} File text.
 */
function render(entries, constants = constantsOf()) {
	const tool = builder();
	return tool.internals.renderDictionary(
		'xx',
		new Map(entries),
		SOURCE,
		charsetOf(tool),
		constants
	);
}

/**
 * The lines of one section of a dictionary.
 * @param {string} text File text.
 * @param {string} name Section name.
 * @returns {string[]} Its lines.
 */
function section(text, name) {
	const lines = text.split('\n');
	const from = lines.indexOf(`@${name}`) + 1;
	const to = lines.findIndex((line, i) => i >= from && line.startsWith('@'));
	return lines.slice(from, to);
}

test('the dictionary file is rendered exactly', () => {
	const text = render([
		['zab', 25],
		['cab', 40],
		['dé', 35],
		['bab', 40],
		['ab', 19],
		['ac', 20]
	]);
	assert.equal(
		text,
		[
			'# _shared/dictionary/data/dictionaries/xx.txt',
			'# Generated by tools/build/build-dictionaries.cjs; do not edit.',
			'# T. Licence: S-1. By A.',
			'# Sections: @frequent (zipf10 TAB words), @lexicon (first two letters TAB',
			'# every word), @accents (folded TAB word), @completions (folded prefix TAB',
			'# folded words TAB words, most frequent first).',
			'@format 1',
			'@language xx',
			'@alphabet baécdz',
			'@count 6',
			'@frequent',
			'40\tbab cab',
			'35\tdé',
			'25\tzab',
			'20\tac',
			'@lexicon',
			'ab\tab',
			'ac\tac',
			'ba\tbab',
			'ca\tcab',
			'dé\tdé',
			'za\tzab',
			'@accents',
			'de\tdé',
			'@completions',
			'ba\tbab\tbab',
			'ca\tcab\tcab',
			'za\tzab\tzab',
			'@end',
			''
		].join('\n')
	);
});

test('the lexicon shards by the first two letters, words sorted', () => {
	const text = render([
		['abd', 50],
		['abc', 30],
		['a', 30]
	]);
	assert.deepEqual(section(text, 'lexicon'), ['a\ta', 'ab\tabc abd']);
});

test('each threshold may equal its bound and may not exceed it', () => {
	const bucket = '[build] completion_bucket_length exceeds [completion] min_prefix_length';
	const frequent = '[build] frequent_min_zipf10 exceeds a correction or completion threshold';
	assert.throws(() => render([], constantsOf({ completion_bucket_length: 3 })), {
		message: bucket
	});
	assert.doesNotThrow(() => render([], constantsOf({ completion_bucket_length: 2 })));
	const at = { frequent_min_zipf10: 25 };
	assert.doesNotThrow(() => render([], constantsOf(at)));
	assert.throws(() => render([], constantsOf(at, {}, { min_candidate_zipf10: 24 })), {
		message: frequent
	});
	assert.throws(() => render([], constantsOf(at, { min_zipf10: 24 })), { message: frequent });
});

test('an accent is restored only when unambiguous and frequent enough', () => {
	const accents = (entries) => section(render(entries), 'accents');
	assert.deepEqual(accents([['dé', 30]]), ['de\tdé']);
	assert.deepEqual(accents([['dé', 29]]), []);
	assert.deepEqual(
		accents([
			['dé', 40],
			['dè'.replace('è', 'é'), 40],
			['de', 1]
		]),
		[],
		'the folded spelling is a word'
	);
	// « à » and « a » fold together: forms of « ba » are « bà ».
	assert.deepEqual(
		accents([
			['bà', 30],
			['éb', 50],
			['àc', 40]
		]),
		['ac\tàc', 'ba\tbà', 'eb\téb']
	);
});

test('the second accented form must trail by the margin', () => {
	const pair = (first, second) =>
		section(
			render([
				['dàé', second],
				['daé', first]
			]),
			'accents'
		);
	assert.deepEqual(pair(40, 30), ['dae\tdaé']);
	assert.deepEqual(pair(40, 31), []);
	assert.deepEqual(pair(30, 40), ['dae\tdàé']);
});

test('completions bucket long frequent words by folded prefix, within the vocabulary', () => {
	const entries = [
		['céd', 50],
		['abc', 40],
		['bad', 30],
		['bacc', 26],
		['ab', 60],
		['dab', 24]
	];
	assert.deepEqual(section(render(entries), 'completions'), [
		'ab\tabc\tabc',
		'ba\tbad bacc\tbad bacc',
		'ce\tced\tcéd'
	]);
	const two = render(entries, constantsOf({ completion_vocabulary_size: 2 }));
	assert.deepEqual(section(two, 'completions'), ['ab\tabc\tabc', 'ce\tced\tcéd']);
	const short = render(entries, constantsOf({ completion_bucket_length: 1 }));
	assert.deepEqual(section(short, 'completions'), [
		'a\tabc\tabc',
		'b\tbad bacc\tbad bacc',
		'c\tced\tcéd'
	]);
	const equal = render([['bad', 25]]);
	assert.deepEqual(section(equal, 'completions'), ['ba\tbad\tbad']);
});

/**
 * A layout and its geometry.
 * @param {Object<string,[string|undefined, object|undefined]>} keys code to
 *   [text, physical entry].
 * @returns {Object<string,string>} The two files.
 */
function board(keys) {
	const toml = ['[[layers]]', 'id = "shift"', '[layers.keys]', 'K0 = { text = "z" }'];
	toml.push('[[layers]]', 'id = "base"', '[layers.keys]');
	const physical = {};
	for (const [code, [text, entry]] of Object.entries(keys)) {
		toml.push(`${code} = { ${text === undefined ? 'dead = "x"' : `text = "${text}"`} }`);
		if (entry !== undefined) physical[code] = entry;
	}
	return { [LAYOUT]: toml.join('\n'), [PHYSICAL]: JSON.stringify({ keys: physical }) };
}
const iso = (row, col, width) => ({ geometry: { iso: { row, col, width } } });

const HEADER = [
	'# _shared/dictionary/data/keyboard_neighbours.txt',
	`# Generated by tools/build/build-dictionaries.cjs from ${repoPaths.rel('layouts.registry', 'ergopti', 'sources', 'ergopti.toml')}`,
	'# (base layer, ISO geometry of physical_keys.json); do not edit.',
	'# Each line: a letter, one space, the letters on the keys touching it. A',
	'# substitution between neighbours costs [correction] cost_adjacent_substitution.'
];

/**
 * The neighbour lines of a board.
 * @param {object} keys Board keys.
 * @returns {string[]} Lines after the header.
 */
function neighbourLines(keys) {
	const tool = builder(board(keys));
	const lines = tool.internals.renderNeighbours(charsetOf(tool)).split('\n');
	assert.deepEqual(lines.slice(0, 5), HEADER);
	assert.equal(lines.at(-1), '');
	return lines.slice(5, -1);
}

test('neighbours are the letters on touching keys, in charset order', () => {
	const lines = neighbourLines({
		K1: ['a', iso(0, 0)],
		K2: ['b', iso(0, 1)],
		K3: ['c', iso(0, 2)],
		K4: ['d', iso(1, 1.5)],
		K5: ['e', iso(1, 9)]
	});
	assert.deepEqual(lines, ['b acd', 'a b', 'c bd', 'd bc']);
});

test('keys with no letter or no ISO geometry are left out', () => {
	const lines = neighbourLines({
		K1: ['a', iso(0, 0)],
		K2: [undefined, iso(0, 1)],
		K3: ['?', iso(0, 1)],
		K4: ['c', undefined],
		K5: ['d', {}],
		K6: ['e', { geometry: { ansi: { row: 0, col: 1 } } }],
		K7: ['b', iso(0, 1)]
	});
	assert.deepEqual(lines, ['b a', 'a b']);
});

test('a key centre sits at half its width, one by default', () => {
	// Centres 0.5 and 1.5 + 0.5: only the wide key's half width moves it away.
	assert.deepEqual(neighbourLines({ K1: ['a', iso(0, 0)], K2: ['b', iso(0, 1, 2)] }), []);
	assert.deepEqual(neighbourLines({ K1: ['a', iso(0, 0, 2)], K2: ['b', iso(0, 2)] }), []);
	assert.deepEqual(neighbourLines({ K1: ['a', iso(0, 0, 2)], K2: ['b', iso(0, 1)] }), [
		'b a',
		'a b'
	]);
});

test('the neighbour distance is inclusive and never spans more than one row', () => {
	const pair = (row, col) => neighbourLines({ K1: ['a', iso(0, 0)], K2: ['b', iso(row, col)] });
	assert.deepEqual(pair(0, 1.15), ['b a', 'a b']);
	assert.deepEqual(pair(0, 1.16), []);
	assert.deepEqual(pair(1, 0), ['b a', 'a b']);
	assert.deepEqual(pair(1, 1), []);
	assert.deepEqual(pair(1.1, 0), []);
	assert.deepEqual(pair(-1.1, 0), []);
});

test('option returns the value after a flag, wherever the flag sits', () => {
	const { option } = builder().internals;
	assert.equal(option(['--lexique', '/l'], '--lexique'), '/l');
	assert.equal(option(['--check', '--lexique', '/l'], '--lexique'), '/l');
	assert.equal(option(['--check', '/l'], '--lexique'), null);
});

const CONSTANTS_TOML = [
	'[build]',
	'completion_bucket_length = 2',
	'frequent_min_zipf10 = 20',
	'accent_min_zipf10 = 30',
	'accent_margin_zipf10 = 10',
	'completion_vocabulary_size = 100',
	'[completion]',
	'min_prefix_length = 2',
	'min_extra_letters = 1',
	'min_zipf10 = 25',
	'[correction]',
	'min_candidate_zipf10 = 25'
].join('\n');

const EN_WORDS = path.join(ROOT, repoPaths.expand('{corpus}/w.txt'));
const EN_COUNTS = path.join(ROOT, repoPaths.expand('{corpus}/c.txt'));
const LEXIQUE = '1_Mot\t11_FreqOrtho\ndé\t100\nbadword\t100\n';
const EN_TXT = path.join(ROOT, 'out/en.txt');
const FR_TXT = path.join(ROOT, 'out/fr.txt');
const WORDS = 'ab\ncab\nBadz\n';
const COUNTS = 'ab 1\ncab 1\n';

/**
 * The full input tree of a run.
 * @param {object[]} dictionaries sources.json entries.
 * @param {Object<string,string>} [extra] Extra files.
 * @returns {Object<string,string>} Files.
 */
function tree(dictionaries, extra = {}) {
	return {
		...board({ K1: ['a', iso(0, 0)], K2: ['b', iso(0, 1)] }),
		[CONSTANTS]: CONSTANTS_TOML,
		[SOURCES]: JSON.stringify({ dictionaries }),
		[AV]: JSON.stringify({ bundle: { forbidden: { k: '^BAD' } } }),
		[EN_WORDS]: WORDS,
		[EN_COUNTS]: COUNTS,
		'/lex': LEXIQUE,
		...extra
	};
}

const english = (pins = [sha256(WORDS), sha256(COUNTS)]) => ({
	language: 'en',
	path: 'out/en.txt',
	...SOURCE,
	inputs: [
		{ path: '{corpus}/w.txt', sha256: pins[0] },
		{ path: '{corpus}/c.txt', sha256: pins[1] }
	]
});
const french = (output, pin = sha256(LEXIQUE)) => ({
	language: 'fr',
	path: 'out/fr.txt',
	...SOURCE,
	inputs: [{ sha256: pin }],
	...(output === undefined ? {} : { output: { sha256: output } })
});

test('a write run builds every file, drops flagged words and pins the outputs', () => {
	const tool = builder(tree([english(), french()]));
	assert.equal(tool.internals.main(['--lexique', '/lex']), 0);
	const { writes } = tool.fs.calls;
	assert.deepEqual(
		writes.map((w) => [w.file, w.encoding]),
		[
			[NEIGHBOURS, 'utf8'],
			[EN_TXT, 'utf8'],
			[FR_TXT, 'utf8'],
			[SOURCES, 'utf8']
		]
	);
	assert.equal(writes[0].data, [...HEADER, 'b a', 'a b', ''].join('\n'));
	const [en, fr] = [writes[1].data, writes[2].data];
	assert.deepEqual(section(en, 'lexicon'), ['ab\tab', 'ca\tcab']);
	assert.ok(en.startsWith('# _shared/dictionary/data/dictionaries/en.txt\n'));
	assert.deepEqual(section(fr, 'lexicon'), ['dé\tdé']);
	const written = JSON.parse(writes[3].data);
	assert.equal(writes[3].data, `${JSON.stringify(written, null, '\t')}\n`);
	assert.deepEqual(written.dictionaries[0].output, {
		sha256: sha256(en),
		bytes: Buffer.byteLength(en),
		words: 2
	});
	assert.deepEqual(written.dictionaries[1].output, {
		sha256: sha256(fr),
		bytes: Buffer.byteLength(fr),
		words: 1
	});
	assert.notEqual(Buffer.byteLength(fr), fr.length);
	assert.deepEqual(tool.out, ['build-dictionaries: written.']);
	assert.deepEqual(tool.err, []);

	// The same tree is then current: the check writes nothing.
	const again = builder(Object.fromEntries(tool.fs.store));
	assert.equal(again.internals.main(['--check', '--lexique', '/lex']), 0);
	assert.deepEqual(again.fs.calls.writes, []);
	assert.deepEqual(again.out, ['build-dictionaries: every dictionary is current.']);
	// Without the Lexique the committed French file is held to its pin.
	const unpinned = builder(Object.fromEntries(tool.fs.store));
	assert.equal(unpinned.internals.main(['--check']), 0);
	assert.deepEqual(unpinned.err, []);
});

test('a check run reports every stale file and writes nothing', () => {
	const tool = builder(tree([english()], { [NEIGHBOURS]: 'old' }));
	assert.equal(tool.internals.main(['--check']), 1);
	assert.deepEqual(tool.fs.calls.writes, []);
	assert.deepEqual(
		tool.err,
		[NEIGHBOURS, EN_TXT, SOURCES].map(
			(file) =>
				`build-dictionaries: ${path.relative(ROOT, file)} is stale: run node tools/build/build-dictionaries.cjs`
		)
	);
	assert.deepEqual(tool.out, []);
});

test('a wrong Lexique is refused and French is not rebuilt', () => {
	const tool = builder(tree([french(undefined, 'pin')]));
	assert.equal(tool.internals.main(['--lexique', '/lex']), 1);
	assert.deepEqual(tool.err, [
		`build-dictionaries: fr: /lex has SHA-256 ${sha256(LEXIQUE)}, sources.json pins pin`
	]);
	assert.ok(!tool.fs.store.has(FR_TXT));
});

test('without the Lexique the French file must exist and match its pin', () => {
	const message =
		'build-dictionaries: out/fr.txt does not match its pinned SHA-256 (rebuild with --lexique)';
	for (const files of [{}, { [FR_TXT]: 'changed' }]) {
		const tool = builder(tree([french(sha256('kept'))], files));
		assert.equal(tool.internals.main([]), 1);
		assert.deepEqual(tool.err, [message]);
	}
	const kept = builder(tree([french(sha256('kept'))], { [FR_TXT]: 'kept' }));
	assert.equal(kept.internals.main([]), 0);
	// A missing file is reported even when the pin is absent from it.
	const missing = builder(tree([french('pin')]));
	missing.internals.main([]);
	assert.deepEqual(missing.err, [message]);
});

test('a changed English input is reported but still read', () => {
	const tool = builder(tree([english(['p1', 'p2'])]));
	assert.equal(tool.internals.main([]), 1);
	assert.deepEqual(tool.err, [
		`build-dictionaries: en: {corpus}/w.txt has SHA-256 ${sha256(WORDS)}, pinned p1`,
		`build-dictionaries: en: {corpus}/c.txt has SHA-256 ${sha256(COUNTS)}, pinned p2`
	]);
	assert.ok(tool.fs.store.has(EN_TXT));
});

test('a language without a reader is reported', () => {
	const tool = builder(tree([{ language: 'de', path: 'out/de.txt' }]));
	assert.equal(tool.internals.main([]), 1);
	assert.deepEqual(tool.err, ['build-dictionaries: de: no reader for this language']);
});

test('the entry point sets the exit code, an import does not run', () => {
	const run = (main, argv) => {
		const fs = memoryFs({ [CHARSET]: CHARSET_TEXT, ...tree([english()]) });
		const tool = load('build-dictionaries.cjs', {
			modules: { fs },
			main,
			argv: ['node', 'x', ...argv]
		});
		return { code: tool.process.exitCode, writes: fs.calls.writes.length };
	};
	assert.deepEqual(run(true, []), { code: 0, writes: 3 });
	assert.deepEqual(run(true, ['--check']), { code: 1, writes: 0 });
	assert.deepEqual(run(false, []), { code: undefined, writes: 0 });
});
