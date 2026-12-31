// tools/test/tools-codegen/a-g/analysis-data-corpora.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Corpora
 * DESCRIPTION:
 * The corpus side of codegen-layout-analysis-data-js.cjs: word lists and count
 * tables, the licence register, the catalogue the Comparer lists, and the
 * generated file of one corpus's tables.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const {
	CORPUS,
	DEFAULTS,
	rel,
	abs,
	codegen,
	plain,
	countTable,
	read,
	corpus,
	registerEntry,
	register,
	TEXT,
	SNIPPET,
	FILES,
	fakeScores,
	fakeEngine,
	sha,
	tableOf,
	catalogue,
	entry,
	scanners,
	PURITY_LINE,
	evaluate
} = require('../helpers/analysis-data-corpora-fixture.cjs');

// ==================================
// ==================================
// ======= 1/ Word Frequencies ======
// ==================================
// ==================================

test('a word list counts each word’s letters, spaces, bigrams and trigrams by its count', () => {
	const counts = plain(codegen().wordListCounts('ab 3\nb 2\n\n', 'id'));
	assert.deepEqual(counts.chars, { a: 3, b: 5, ' ': 5 });
	assert.deepEqual(counts.bigrams, { ' a': 3, ab: 3, 'b ': 5, ' b': 2 });
	assert.deepEqual(counts.trigrams, { ' ab': 3, 'ab ': 3, ' b ': 2 });
});

test('a line that is not a word and a count names the corpus and the line', () => {
	assert.throws(
		() => codegen().wordListCounts('ab 3\nab three\n', 'fr_list'),
		(error) => error.message === 'corpora.json: fr_list line 2 is not « word count »'
	);
	assert.throws(() => codegen().wordListWords({}, 'ab', {}), /word list .*line 1/);
});

test('a reader failure that is no malformed line is passed on as it is', () => {
	const api = codegen();
	// Thrown inside the engine-side sandbox, so compared by name.
	assert.throws(() => api.wordListCounts(undefined, 'id'), { name: 'TypeError' });
});

test('the word table counts each listed word through the engine, adding to a count', () => {
	const engine = {
		countWords: (word, n, into) => {
			into[word.toLowerCase()] = (into[word.toLowerCase()] || 0) + n;
		}
	};
	const api = codegen();
	assert.deepEqual(plain(api.wordListWords(engine, 'Ab 3\nab 2\n')), { ab: 5 });
	const into = { ab: 1 };
	assert.equal(api.wordListWords(engine, 'ab 2', into), into);
	assert.deepEqual(into, { ab: 3 });
});

test('the old two-character spellings become accented letters again', () => {
	assert.equal(codegen().restoreDeadKeyPairs('f^ete na¨if ^1'), 'fête naïf ^1');
});

test('a valid count table gives its n-grams, words and counting rule', () => {
	const table = countTable();
	assert.deepEqual(plain(read(table)), {
		chars: table.chars,
		bigrams: table.bigrams,
		trigrams: table.trigrams,
		words: table.words,
		countedAs: 'word_list'
	});
});

test('at most a thousand words are kept', () => {
	const letters = (i) =>
		Array.from(i.toString(26), (c) => 'abcdefghijklmnopqrstuvwxyz'[parseInt(c, 26)]);
	const words = (n) =>
		Object.fromEntries(Array.from({ length: n }, (_, i) => [`w${letters(i).join('')}`, 1]));
	assert.equal(Object.keys(read({ ...countTable(), words: words(1000) }).words).length, 1000);
	assert.throws(() => read({ ...countTable(), words: words(1001) }), /has 1001 words/);
	assert.throws(() => read({ ...countTable(), words: {} }), /has 0 words/);
});

test('each malformed count table is refused with its reason', () => {
	const check = (change) => ({ prune_check: { ...countTable().prune_check, ...change } });
	const cases = [
		[{ format: 'other' }, /big is not a ergopti-count-table v2/],
		[{ version: 1 }, /is not a ergopti-count-table v2/],
		[{ extra: 1 }, /unknown field extra/],
		[{ counted_as: 'x' }, /no valid counted_as/],
		[{ pruned_below: undefined }, /no valid pruned_below/],
		[{ pruned_below: { chars: 1, bigrams: 1 } }, /no valid pruned_below/],
		[{ pruned_below: { chars: 0, bigrams: 1, trigrams: 1 } }, /no valid pruned_below/],
		[{ pruned_below: { chars: 1.5, bigrams: 1, trigrams: 1 } }, /no valid pruned_below/],
		[{ prune_check: undefined }, /no valid prune_check/],
		[{ prune_check: { layouts: ['a'], max_metric_change: 0 } }, /no valid prune_check/],
		[check({ layouts: 'qwerty' }), /no valid prune_check/],
		[check({ layouts: [] }), /no valid prune_check/],
		[check({ layouts: [1] }), /no valid prune_check/],
		[check({ max_metric_change: -1 }), /no valid prune_check/],
		[check({ max_metric_change: '0' }), /no valid prune_check/],
		[check({ at: 1 }), /no valid prune_check/],
		[{ chars: undefined }, /has no chars/],
		[{ bigrams: ['ab'] }, /has no bigrams/],
		[{ trigrams: 'abc' }, /has no trigrams/],
		[{ chars: { ab: 2 } }, /chars entry "ab" is invalid/],
		[{ bigrams: { ab: 1 } }, /bigrams entry "ab" is invalid/],
		[{ trigrams: { abc: 3.5 } }, /trigrams entry "abc" is invalid/],
		[{ words: undefined }, /has no words/],
		[{ words: ['ab'] }, /has no words/],
		[{ words: 'ab' }, /has no words/],
		[{ words: { a: 1 } }, /words entry "a" is invalid/],
		[{ words: { a1: 1 } }, /words entry "a1" is invalid/],
		[{ words: { Ab: 1 } }, /words entry "Ab" is invalid/],
		[{ words: { ab: 0 } }, /words entry "ab" is invalid/],
		[{ words: { ab: 1.5 } }, /words entry "ab" is invalid/],
		[{ words: { ab: 1, cd: 2 } }, /words entry "cd" is invalid/]
	];
	for (const [change, message] of cases)
		assert.throws(() => read({ ...countTable(), ...change }), message, JSON.stringify(change));
});

test('a text is read without its byte order mark, by the rules of its entry', () => {
	const api = codegen({ files: { [abs('fr/c.txt')]: '\ufeff1\tf^ete\n2\tb\n' } });
	assert.equal(api.corpusText(corpus()), '1\tf^ete\n2\tb\n');
	assert.equal(
		api.corpusText(corpus({ restore_dead_key_pairs: true, strip_sentence_numbers: true })),
		'fête\nb\n'
	);
});

test('each kind of prose and each format of a text is read', () => {
	const api = codegen({ files: { [abs('fr/c.txt')]: '1\tun\tone\n2\tdeux\ttwo\n' } });
	const whole = api.corpusText(corpus());
	for (const kind of ['literature', 'encyclopedia', 'news', 'sentences', 'words'])
		assert.equal(api.corpusText(corpus({ kind })), whole, kind);
	for (const format of ['text', 'word_frequencies', 'count_table'])
		assert.equal(api.corpusText(corpus({ format })), whole, format);
	// Columns count from zero.
	assert.equal(api.corpusText(corpus({ format: 'tsv', tsv_text_column: 1 })), 'un\ndeux');
});

test('an unknown kind or format, or code in a natural language, is refused', () => {
	const api = codegen({ files: { [abs('fr/c.txt')]: 'x' } });
	assert.throws(() => api.corpusText(corpus({ kind: 'poem' })), /c has kind poem/);
	assert.throws(() => api.corpusText(corpus({ kind: 'code' })), /kind code in language fr/);
	assert.throws(() => api.corpusText(corpus({ language: 'code' })), /kind news in language code/);
	assert.equal(api.corpusText(corpus({ kind: 'code', language: 'code' })), 'x');
	assert.throws(() => api.corpusText(corpus({ format: 'csv' })), /c has format csv/);
});

test('the register names every corpus file, nested ones too, and only those', () => {
	const entries = { [TEXT]: registerEntry(), [SNIPPET]: { status: 'hold' } };
	assert.deepEqual(plain(register(entries, [TEXT, SNIPPET])), entries);
	assert.throws(
		() => register({ [SNIPPET]: { status: 'refused' } }, [TEXT, SNIPPET]),
		(error) => error.message.includes(`no entry for ${TEXT}`)
	);
	assert.throws(
		() => register({ ...entries, 'gone.txt': registerEntry() }, [TEXT, SNIPPET]),
		/gone\.txt does not exist/
	);
});

test('an unknown status, or a shipped text without its licence, is refused', () => {
	const run = (entry) =>
		register({ [TEXT]: entry, [SNIPPET]: { status: 'hold' } }, [TEXT, SNIPPET]);
	assert.throws(() => run(registerEntry({ status: 'ok' })), /has status ok/);
	for (const field of ['licence', 'attribution', 'source'])
		assert.throws(
			() => run(registerEntry({ [field]: '' })),
			/ships without license, attribution or source/,
			field
		);
});

test('a text’s tables are sorted by count then token, with breaks, scorers and words', () => {
	const { tables, countedAs } = codegen({ files: FILES }).countCorpus(
		fakeEngine(true),
		fakeScores(),
		corpus()
	);
	assert.equal(countedAs, undefined);
	assert.equal(JSON.stringify(tables.chars), '{"c":3,"a":1,"b":1}');
	assert.equal(JSON.stringify(tables.breaks.chars), '{"a":2,"\\n":1}');
	assert.deepEqual(Object.keys(tables.analysers.oxeylyzer.bigrams), ['a', 'b']);
	assert.deepEqual(Object.keys(tables.analysers.oxeylyzer.skipgrams[0]), ['x', 'y']);
	assert.deepEqual(Object.keys(tables.analysers.genkey.skipgrams), ['zz', 'th']);
	assert.equal(tables.analysers.oxeylyzer.chars, 8);
	assert.deepEqual(plain(tables.references), { seen: 3 });
	assert.deepEqual(plain(tables.words), { 'the text': 1 });
});

test('counts without line breaks carry no break or scorer table', () => {
	const { tables } = codegen({ files: FILES }).countCorpus(
		fakeEngine(false),
		{
			...fakeScores(),
			textTables: () => assert.fail('a table with no text of its own has nothing to count')
		},
		corpus()
	);
	assert.equal(Object.hasOwn(tables, 'breaks'), false);
	assert.equal(Object.hasOwn(tables, 'analysers'), false);
});

test('a text the engine finds no word in declares no words', () => {
	const engine = { ...fakeEngine(false), wordsFromText: () => null };
	const { tables } = codegen({ files: FILES }).countCorpus(engine, fakeScores(), corpus());
	assert.equal(Object.hasOwn(tables, 'words'), false);
	assert.equal(tables.chars.c, 3);
});

test('a word list and a count table are counted by their own readers', () => {
	const api = codegen({
		files: { ...FILES, [abs('fr/t.json')]: JSON.stringify(countTable()) }
	});
	const list = api.countCorpus(
		fakeEngine(false),
		fakeScores(),
		corpus({ format: 'word_frequencies', file: '{corpus.languages}/fr/list.txt' })
	);
	assert.equal(list.tables.chars.a, 2);
	assert.deepEqual(plain(list.tables.words), { table: { ab: 2 } });
	const table = api.countCorpus(
		fakeEngine(false),
		fakeScores(),
		corpus({ format: 'count_table', file: '{corpus.languages}/fr/t.json' })
	);
	assert.equal(table.countedAs, 'word_list');
	assert.deepEqual(plain(table.tables.words), countTable().words);
});

test('a corpus is counted again when its file, entry, constants or code change', () => {
	const calls = [];
	const api = codegen({
		files: FILES,
		modules: {
			'../../lib/host/derived-cache.cjs': {
				derived: (name, inputs, compute) => {
					calls.push({ name, inputs: inputs.map(String) });
					return compute();
				}
			}
		}
	});
	const run = (entry, analysers) =>
		api.countedTables(fakeEngine(false), fakeScores(), entry, analysers);
	const first = run(corpus(), { a: 1 });
	assert.equal(first.tables.chars.c, 3);
	assert.equal(calls[0].name, 'corpus-counts');
	const [text, entry, constants, ...code] = calls[0].inputs;
	assert.equal(text, 'the text');
	assert.equal(entry, JSON.stringify(corpus()));
	assert.equal(constants, '{"a":1}');
	assert.equal(code.length, 4);
	assert.ok(code.some((source) => source.includes('LAYOUT_ANALYSER_SCORES')));
});

test('a downloadable text is described by its digest and size, within the hosts’ bound', () => {
	const file = path.join(CORPUS, 'fixture.txt');
	const api = (bound) =>
		codegen({
			files: {
				[file]: 'été',
				[DEFAULTS]: JSON.stringify({ studio: { max_corpus_text_bytes: bound } })
			}
		});
	assert.deepEqual(plain(api(5).fileDigest(file)), { sha256: sha('été'), bytes: 5 });
	assert.throws(() => api(4).fileDigest(file), /has 5 bytes, past studio\.max_corpus_text_bytes/);
	assert.throws(() => api('5').fileDigest(file), /past studio\.max_corpus_text_bytes \(5\)/);
});

test('the catalogue gives each corpus its licence, size, words and downloadable text', () => {
	const results = {
		t: tableOf({ words: { a: 1, b: 1 } }),
		w: tableOf({}),
		s: tableOf({}),
		n: { ...tableOf({}), countedAs: 'word_list' },
		x: { ...tableOf({}), countedAs: 'text' }
	};
	const { catalogue: list, tables } = catalogue(
		[
			entry('t', { title_key: 'layout_analysis.corpus.name.t', restore_dead_key_pairs: true }),
			entry('w', { format: 'word_frequencies', strip_sentence_numbers: true }),
			entry('s', { format: 'tsv', tsv_text_column: 2 }),
			entry('n', { format: 'count_table' }),
			entry('x', { format: 'count_table' })
		],
		results
	);
	assert.deepEqual(list[0], {
		id: 't',
		title: 'T t',
		title_key: 'layout_analysis.corpus.name.t',
		language: 'fr',
		kind: 'news',
		format: 'text',
		word_list: false,
		licence: 'CC0',
		attribution: 'Someone',
		source: 'Somewhere',
		url: '',
		characters: 7,
		words: 2,
		text: {
			path: `public:${rel('fr/t.txt')}`,
			sha256: sha('text of t'),
			bytes: 9,
			format: 'text',
			restore_dead_key_pairs: true,
			strip_sentence_numbers: false
		},
		script: '_generated/corpus_t.js'
	});
	const [, w, s, n, x] = list;
	assert.deepEqual([w.word_list, w.url, w.words], [true, 'https://x', 0]);
	assert.equal(Object.hasOwn(w, 'title_key'), false);
	assert.deepEqual(
		[w.text.format, w.text.strip_sentence_numbers, w.text.restore_dead_key_pairs],
		['word_frequencies', true, false]
	);
	assert.equal(Object.hasOwn(w.text, 'tsv_text_column'), false);
	assert.deepEqual([s.word_list, s.text.format, s.text.tsv_text_column], [false, 'tsv', 2]);
	assert.deepEqual([n.word_list, Object.hasOwn(n, 'text')], [true, false]);
	assert.deepEqual([x.word_list, Object.hasOwn(x, 'text')], [false, false]);
	assert.deepEqual(tables.t, results.t.tables);
});

test('a corpus not cleared to ship, or with a foreign title key, is refused', () => {
	assert.throws(
		() => catalogue([entry('t')], { t: tableOf({}) }, 'hold'),
		/t is not cleared to ship/
	);
	for (const title_key of [
		'layout_analysis.corpus.name.',
		'other.layout_analysis.corpus.name.t',
		7,
		''
	])
		assert.throws(
			() => catalogue([entry('t', { title_key })], { t: tableOf({}) }),
			/t title_key must start with layout_analysis\.corpus\.name\./,
			JSON.stringify(title_key)
		);
});

test('the scanned patterns are the bundle policy, any case, then the purity list', () => {
	const patterns = codegen({ files: scanners(PURITY_LINE) }).scannerPatterns();
	assert.deepEqual(
		patterns.map((pattern) => [pattern.source, pattern.flags]),
		[
			['\\bUAC\\b', 'i'],
			['powershell', 'i'],
			['ZzRun', 'i'],
			['hs\\.[a-z]', ''],
			['DllCall', ''],
			['ComObj', ''],
			['FileOpen', ''],
			['[Rr]egRead', '']
		]
	);
});

test('a purity list that cannot be read is an error, never an empty one', () => {
	assert.throws(
		() => codegen({ files: scanners('no list') }).scannerPatterns(),
		/no ForbiddenPatterns list/
	);
	assert.throws(
		() =>
			codegen({ files: scanners('ForbiddenPatterns := ["a", "b", "c", "d"]') }).scannerPatterns(),
		/only 4 purity patterns/
	);
});

test('a corpus file rebuilds its tables and spells no scanned word', () => {
	const api = codegen({ files: scanners(PURITY_LINE) });
	const table = {
		chars: { u: 3, a: 2, c: 1 },
		bigrams: { ua: 2 },
		trigrams: { uac: 1 },
		breaks: { chars: { '\n': 2 }, bigrams: { 'a\n': 1 }, trigrams: { 'ab\n': 1 } },
		analysers: {
			genkey: { skipgrams: { uc: 1 } },
			oxeylyzer: {
				chars: 6,
				totals: { bigrams: 3 },
				bigrams: { ua: 1 },
				skipgrams: [{ uc: 1 }, {}]
			}
		},
		references: { r: [1, 2] },
		words: { powershell: 2, ab: 1 }
	};
	const source = api.corpusSource('fr_x', table, { licence: 'CC0', attribution: 'Someone' });
	assert.match(source, /License of these tables: CC0\. Attribution: Someone\./);
	assert.ok(source.endsWith('});\n'));
	assert.doesNotMatch(source, /\buac\b|powershell|DllCall/i);
	assert.deepEqual(evaluate(source), { fr_x: table });
});

test('a corpus file without optional tables declares none', () => {
	const api = codegen({ files: scanners(PURITY_LINE) });
	const table = { chars: { a: 1 }, bigrams: {}, trigrams: {}, references: {} };
	const source = api.corpusSource('y', table, { licence: 'l', attribution: 'a' });
	assert.deepEqual(evaluate(source), { y: table });
});
