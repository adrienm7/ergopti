// tools/test/mutation/tools/build/import-count-tables-build.test.js

/**
 * ==============================================================================
 * MODULE: Count Table Build Behaviour Tests
 * DESCRIPTION:
 * The Google Books shards (streaming, retries, pins), the pruning and its
 * check, the table file, and the command, with fake downloads, a small engine
 * and an in-memory file system.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { EventEmitter } from 'node:events';
import os from 'node:os';
import path from 'node:path';
import { Readable } from 'node:stream';
import test from 'node:test';
import zlib from 'node:zlib';
import loader from './lib/tool-loader.cjs';
import Analysis from '../../../../codegen/codegen-layout-analysis-data-js.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { Exit, loadTool, memoryFs } = loader;
const TOOL = 'import-count-tables.cjs';
const EXPOSE = ['archiveOf', 'booksCounts', 'main', 'option'];
const SOURCES = repoPaths.abs('corpus.common', 'count_table_sources.json');
const REGISTER = repoPaths.abs('corpus.common', 'register.json');
const DATA = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
const LAYOUTS = ['qwerty', 'azerty', 'bepo', 'ergopti', 'dvorak', 'colemak', 'ergol'];
const { exports: Import } = loadTool(TOOL);
const engine = Analysis.loadEngine();
const plain = (value) => JSON.parse(JSON.stringify(value));
const hash = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const empty = () => ({ chars: {}, bigrams: {}, trigrams: {}, words: {} });

// ===============================
// ======= 1/ Google Books =======
// ===============================

const shardOf = (lines) => zlib.gzipSync(`${lines.join('\n')}\n`);
const cut = (bytes) => bytes.subarray(0, bytes.length - 8);
/** The counts of a word list, words included. */
const listed = (list) => ({
	...plain(Analysis.wordListCounts(list, 'o')),
	words: plain(Analysis.wordListWords(engine, list))
});

test('a Google Books word is letters, marks, inner apostrophes and hyphens', () => {
	for (const word of [
		'a',
		'mot',
		"l'",
		'l\u2019eau',
		'peut-être',
		'e\u0301te\u0301',
		"a--b'",
		'a-\u0301'
	])
		assert.equal(Import.BOOKS_WORD.test(word), true, word);
	for (const word of ['', '-x', "'s", 'livre_NOUN', 'a1', '1a', 'a b', 'a.', "a-b'1"])
		assert.equal(Import.BOOKS_WORD.test(word), false, word);
});

test('a shard keeps the words seen enough in its years', async () => {
	const shard = shardOf([
		'Le\t1949,100,1\t1950,3,1\t1980,4,9\t2019,2,1\t2020,100,1',
		'à\t2000,6,1',
		'rare\t2000,4,9',
		'just\t2000,5,1',
		'l2\t2000,50,5',
		'notab',
		'\t2000,50,5'
	]);
	const counts = empty();
	const source = { output: 'o', years: [1950, 2019], min_count: 5 };
	const stream = Readable.from([shard.subarray(0, 20), shard.subarray(20)]);
	const result = await Import.booksShardCounts(stream, source, engine, counts);
	assert.deepEqual(result, { sha256: hash(shard), kept: 3 });
	assert.deepEqual(plain(counts), listed('Le 9\nà 6\njust 5'));
	const none = await Import.booksShardCounts(
		Readable.from([shardOf(['notab'])]),
		{ ...source, min_count: 0 },
		engine,
		empty()
	);
	assert.equal(none.kept, 0, 'a line without a tab is no word');
});

/** The tool whose word-list rule is a fake that records each list's length. */
function counting() {
	const sizes = [];
	const tool = loadTool(TOOL, {
		stubs: {
			'../codegen/codegen-layout-analysis-data-js.cjs': {
				wordListCounts(list, output) {
					assert.equal(output, 'o');
					sizes.push(list.split('\n').length);
					return { chars: { a: 1 }, bigrams: {}, trigrams: {} };
				},
				wordListWords: () => {}
			}
		}
	});
	return { ...tool.exports, sizes };
}

test('the words of a shard are counted fifty thousand at a time', async () => {
	const source = { output: 'o', years: [2000, 2000], min_count: 1 };
	for (const [length, sizes] of [
		[0, []],
		[50001, [50000, 1]]
	]) {
		const tool = counting();
		const counts = empty();
		const shard = shardOf(Array.from({ length }, () => 'mot\t2000,1,1'));
		const { kept } = await tool.booksShardCounts(Readable.from([shard]), source, {}, counts);
		assert.deepEqual([kept, tool.sizes], [length, sizes]);
		assert.deepEqual(counts.chars, length ? { a: 2 } : {});
	}
});

test('a cut shard fails, and is never counted short', async () => {
	await assert.rejects(
		Import.booksShardCounts(
			Readable.from([cut(shardOf(['mot\t2000,1,1']))]),
			{ output: 'o', years: [2000, 2000], min_count: 1 },
			engine,
			empty()
		),
		{ message: 'unexpected end of file' }
	);
});

const URL_A = 'https://books.example/ngrams/a-1.gz?part=1';
const URL_B = 'https://books.example/ngrams/b-2.gz';
const SHARD_A = shardOf(['mot\t2000,5,1', 'le\t2000,7,1']);
const SHARD_B = shardOf(['mot\t2000,1,1', 'constructor\t2000,2,1']);
const books = (...shards) => ({
	output: 'o',
	years: [2000, 2001],
	min_count: 1,
	shards: shards.map(([url, sha256]) => ({ url, sha256 }))
});
const PINNED = [
	[URL_A, hash(SHARD_A)],
	[URL_B, hash(SHARD_B)]
];

/**
 * The tool whose curl answers each call in turn with [bytes, exit code].
 * @param {Array} answers - What each download gives.
 * @param {Object<string, Buffer>} [archives] - Path → bytes, read as streams.
 * @returns {object} loadTool's result, with the spawned calls and kills.
 */
function downloads(answers, archives = {}) {
	const spawned = [];
	const kills = [];
	const opened = [];
	const tool = loadTool(TOOL, {
		expose: EXPOSE,
		stubs: {
			'node:fs': {
				...memoryFs(),
				createReadStream(file) {
					opened.push(file);
					return Readable.from([archives[file]]);
				}
			},
			'node:child_process': {
				spawn(...call) {
					const [bytes, code] = answers[spawned.length];
					const index = spawned.push(call) - 1;
					const child = new EventEmitter();
					child.stdout = Readable.from([bytes]);
					child.kill = () => kills.push(index);
					child.stdout.on('end', () => setImmediate(() => child.emit('close', code)));
					return child;
				}
			}
		}
	});
	const count = (source, options = {}) => tool.internals.booksCounts(source, engine, options);
	return { ...tool, count, spawned, kills, opened };
}

test('the shards are downloaded, checked against their pins and added up', async () => {
	const run = downloads([
		[SHARD_A, 0],
		[SHARD_B, 0]
	]);
	const counts = plain(await run.count(books(...PINNED)));
	assert.deepEqual(counts, listed('mot 5\nle 7\nmot 1\nconstructor 2'));
	assert.deepEqual(counts.words, { mot: 6, le: 7, constructor: 2 });
	const settings = { stdio: ['ignore', 'pipe', 'inherit'] };
	assert.deepEqual(run.spawned, [
		['curl', ['-sSfL', '--retry', '3', URL_A], settings],
		['curl', ['-sSfL', '--retry', '3', URL_B], settings]
	]);
	assert.deepEqual(run.kills, []);
	assert.deepEqual(run.out, [
		'import-count-tables: o: a-1.gz, 2 tokens kept',
		'import-count-tables: o: b-2.gz, 2 tokens kept'
	]);
});

test('a failed shard is tried three times, and counted once', async () => {
	const run = downloads([
		[cut(SHARD_A), 0],
		[SHARD_A, 22],
		[SHARD_A, 0]
	]);
	assert.deepEqual(plain(await run.count(books(PINNED[0]))), listed('mot 5\nle 7'));
	assert.deepEqual(run.kills, [0, 1]);
	assert.deepEqual(run.out, [
		'import-count-tables: a-1.gz: unexpected end of file, attempt 2',
		`import-count-tables: a-1.gz: download of ${URL_A} failed, attempt 3`,
		'import-count-tables: o: a-1.gz, 2 tokens kept'
	]);
	const lost = downloads(Array.from({ length: 4 }, () => [SHARD_A, 22]));
	await assert.rejects(lost.count(books(PINNED[0])), { message: `download of ${URL_A} failed` });
	assert.deepEqual([lost.spawned.length, lost.kills], [3, [0, 1, 2]]);
});

test('a shard of the archive folder is read there, without a download', async () => {
	const file = path.join('/archives', 'a-1.gz');
	const run = downloads([], { [file]: SHARD_A });
	const counts = await run.count(books(PINNED[0]), { archiveDir: '/archives' });
	assert.deepEqual(plain(counts), listed('mot 5\nle 7'));
	assert.deepEqual([run.opened, run.spawned], [[file], []]);
	const broken = downloads([], { [file]: cut(SHARD_A) });
	await assert.rejects(broken.count(books(PINNED[0]), { archiveDir: '/archives' }), {
		message: 'unexpected end of file'
	});
	assert.equal(broken.opened.length, 3);
});

test('a shard that is not its pin is refused; a missing pin is recorded on demand', async () => {
	const counted = (sha256, recordPins) => {
		const source = books([URL_A, sha256]);
		return { source, done: downloads([[SHARD_A, 0]]).count(source, { recordPins }) };
	};
	const refused = { message: `${URL_A} is not its pin (SHA-256 ${hash(SHARD_A)})` };
	for (const [pin, recordPins] of [
		['', false],
		['other', false],
		['other', true]
	]) {
		const { source, done } = counted(pin, recordPins);
		await assert.rejects(done, refused);
		assert.equal(source.shards[0].sha256, pin);
	}
	const { source, done } = counted('', true);
	await done;
	assert.equal(source.shards[0].sha256, hash(SHARD_A));
});

test('a Google Books source states its years, its floor and its shards', async () => {
	const good = books(PINNED[0]);
	for (const change of [
		{ years: undefined },
		{ years: { length: 2, every: () => true } },
		{ years: [2000] },
		{ years: [2000, 2001, 2002] },
		{ years: [2000, '2001'] },
		{ min_count: undefined },
		{ min_count: 1.5 },
		{ min_count: 0 },
		{ shards: undefined },
		{ shards: { length: 1 } },
		{ shards: [] }
	]) {
		const run = downloads([[SHARD_A, 0]]);
		await assert.rejects(
			run.count({ ...good, ...change }),
			{ message: 'o: years, min_count and shards are required' },
			JSON.stringify(change)
		);
		assert.equal(run.spawned.length, 0);
	}
});

// ==========================
// ======= 2/ Pruning =======
// ==========================

test('pruning keeps the counts at the floor, by count then n-gram', () => {
	const counts = {
		chars: { b: 25, a: 25, c: 24, d: 26 },
		bigrams: { 10: 2, zz: 3, ab: 5 },
		trigrams: { abc: 1, zero: 0 }
	};
	assert.deepEqual(Import.prune(counts, 0.25), {
		tables: {
			chars: [
				['d', 26],
				['a', 25],
				['b', 25]
			],
			bigrams: [
				['ab', 5],
				['zz', 3]
			],
			trigrams: [['abc', 1]]
		},
		prunedBelow: { chars: 25, bigrams: 3, trigrams: 1 }
	});
	const whole = Import.prune(counts, 0);
	assert.deepEqual(whole.prunedBelow, { chars: 1, bigrams: 1, trigrams: 1 });
	assert.deepEqual(whole.tables.trigrams, [['abc', 1]], 'a count of zero is never kept');
});

test('the prune ratio is a number from zero to under one', () => {
	const counts = { chars: {}, bigrams: {}, trigrams: {} };
	for (const ratio of [-0.1, 1, 2, NaN, '0.1', undefined])
		assert.throws(() => Import.prune(counts, ratio), { message: 'prune_ratio must be in [0, 1)' });
	assert.ok(Import.prune(counts, 0.99));
});

test('a metric’s change is absolute, and same-finger travel is read in shares', () => {
	const share = { SFS_DISTANCE_SHARE: 0.5 };
	const change = (metric, before, after) => Import.pruneChange(share, metric, before, after);
	assert.equal(change('sfb', { sfb: 1 }, { sfb: 3 }), 2);
	assert.equal(change('sfb', { sfb: 3 }, { sfb: 1 }), 2);
	// 2 + 0.5 × 4 points travel 40: 10 each, so 5 of travel are half a point.
	const before = { sfb: 2, sfs: 4, sfb_distance: 40 };
	assert.equal(change('sfb_distance', before, { sfb_distance: 35 }), 0.5);
	assert.equal(change('sfb_distance', before, { sfb_distance: 45 }), 0.5);
	const still = { sfb: 0, sfs: 0, sfb_distance: 0 };
	assert.equal(change('sfb_distance', still, still), 0);
	for (const [first, travel] of [
		[{ sfb: 0, sfs: 0, sfb_distance: 0 }, NaN],
		[{ sfb: 1, sfs: 0, sfb_distance: 0 }, 0],
		[{ sfb: 0, sfs: 0, sfb_distance: 3 }, Infinity]
	])
		assert.throws(() => change('sfb_distance', first, { sfb_distance: 1 }), {
			message: `sfb_distance changes by ${Math.abs(first.sfb_distance - 1)} with a mean travel of ${travel}`
		});
});

/**
 * An engine whose metrics are given: metrics(layout id, whether pruned).
 * @param {function} metrics - The metrics of a layout.
 * @param {string[]} [ids] - The library's layouts.
 * @returns {object} The engine.
 */
const measuring = (metrics, ids = LAYOUTS) => ({
	SFS_DISTANCE_SHARE: 0.5,
	libraryLayouts: () => ids.map((id) => ({ id })),
	prepareNgrams: (counts) => ({ prepared: counts }),
	measure: ({ id }, { prepared }) => ({ metrics: metrics(id, !prepared.full, prepared) }),
	wordTable: (words) => words
});

test('the check compares the full and the kept counts on every check layout', () => {
	assert.deepEqual(Import.PRUNE_CHECK_LAYOUTS, LAYOUTS);
	const tables = { chars: [['a', 3]], bigrams: [['ab', 2]], trigrams: [['abc', 1]] };
	const seen = [];
	const fake = measuring((id, pruned, prepared) => {
		if (pruned) seen.push([id, prepared]);
		if (id === 'bepo') return { one: 1, two: pruned ? 1.123456 : 1 };
		if (id === 'ergol') return { one: pruned ? 0.876544 : 1, two: 1 };
		return { one: pruned ? 1.0625 : 1, two: 1 };
	});
	assert.deepEqual(Import.pruneDeviation(fake, { full: true }, tables), {
		max_metric_change: 0.123,
		at: 'bepo two'
	});
	const kept = { chars: { a: 3 }, bigrams: { ab: 2 }, trigrams: { abc: 1 } };
	assert.deepEqual(
		seen,
		LAYOUTS.map((id) => [id, kept])
	);
	const same = measuring(() => ({ one: 1 }));
	assert.deepEqual(Import.pruneDeviation(same, { full: true }, tables), {
		max_metric_change: 0,
		at: ''
	});
	// Of two equal changes, the first is named.
	const even = measuring((id, pruned) => ({ one: pruned ? 2 : 1, two: pruned ? 2 : 1 }));
	assert.equal(Import.pruneDeviation(even, { full: true }, tables).at, 'qwerty one');
});

test('a missing check layout or an unmeasured metric fails the check', () => {
	const tables = { chars: [], bigrams: [], trigrams: [] };
	const short = measuring(() => ({}), LAYOUTS.slice(0, 6));
	assert.throws(() => Import.pruneDeviation(short, { full: true }, tables), {
		message: 'the layout library has no ergol'
	});
	const broken = measuring((id, pruned) => ({ one: pruned && id === 'dvorak' ? NaN : 1 }));
	assert.throws(() => Import.pruneDeviation(broken, { full: true }, tables), {
		message: 'dvorak one is not finite'
	});
});

test('the engine comes with its layout library, each script under its name', () => {
	const ids = Import.engineWithLibrary()
		.libraryLayouts()
		.map((layout) => layout.id);
	for (const id of LAYOUTS) assert.ok(ids.includes(id), id);
	const memory = memoryFs({ [DATA]: 'throw new Error("stop")' });
	const { engineWithLibrary } = loadTool(TOOL, { stubs: { 'node:fs': memory } }).exports;
	assert.throws(engineWithLibrary, (error) => error.stack.includes(`${DATA}:1`));
});

// ============================
// ======= 3/ The table =======
// ============================

/** The file of a table, in full. */
const fileOf = (countedAs, change, at) =>
	[
		'{',
		`\t"format": "${Analysis.COUNT_TABLE_FORMAT}",`,
		`\t"version": ${Analysis.COUNT_TABLE_VERSION},`,
		`\t"counted_as": "${countedAs}",`,
		'\t"pruned_below": { "chars": 2, "bigrams": 1, "trigrams": 1 },',
		'\t"prune_check": {',
		'\t\t"layouts": ["qwerty", "azerty", "bepo", "ergopti", "dvorak", "colemak", "ergol"],',
		`\t\t"max_metric_change": ${change},`,
		`\t\t"at": "${at}"`,
		'\t},',
		'\t"chars": {',
		'\t\t"a": 6,',
		'\t\t"\\"": 2',
		'\t},',
		'\t"bigrams": {',
		'\t\t"ab": 2',
		'\t},',
		'\t"trigrams": {',
		'\t\t"abc": 1',
		'\t},',
		'\t"words": {',
		'\t\t"abc": 4,',
		'\t\t"ab": 2',
		'\t}',
		'}',
		''
	].join('\n');
const COUNTS = {
	full: true,
	chars: { a: 6, '"': 2, c: 1 },
	bigrams: { ab: 2 },
	trigrams: { abc: 1 },
	words: { abc: 4, ab: 2 }
};

test('a table is written with its check, as text or as a word list', () => {
	const { exports, out } = loadTool(TOOL);
	const still = measuring(() => ({ one: 1 }));
	const built = (kind) => exports.buildTable({ output: 'o', kind }, 0.2, COUNTS, still);
	for (const kind of ['leipzig_sentences', 'tatoeba_sentences', 'comere_tei_posts'])
		assert.equal(built(kind), fileOf('text', 0, ''), kind);
	for (const kind of ['lexique_words', 'google_books_1grams', 'word_counts'])
		assert.equal(built(kind), fileOf('word_list', 0, ''), kind);
	assert.equal(out[0], 'import-count-tables: o: pruning changes a metric by at most 0 ()');
	assert.throws(() => built('other'), { message: 'o: kind other' });
});

test('a table whose pruning changes a metric past the tolerance is refused', () => {
	assert.equal(Import.PRUNE_TOLERANCE, 0.05);
	const built = (after) => {
		const fake = measuring((id, pruned) => ({ one: pruned ? after : 0 }));
		return Import.buildTable({ output: 'o', kind: 'lexique_words' }, 0.2, COUNTS, fake);
	};
	assert.equal(built(0.05), fileOf('word_list', 0.05, 'qwerty one'));
	assert.throws(() => built(0.0501), {
		message: 'o: pruning at 0.2 changes qwerty one by 0.0501, over 0.05'
	});
});

// ==============================
// ======= 4/ The command =======
// ==============================

const ARCHIVE = 'https://example.org/lists/words.txt?raw';
/** The tool whose curl writes `bytes`, over a memory file system. */
function withCurl(bytes, result = { status: 0 }) {
	const memory = memoryFs({ '/given/words.txt': 'given' });
	const calls = [];
	const tool = loadTool(TOOL, {
		expose: EXPOSE,
		stubs: {
			'node:fs': memory,
			'node:child_process': {
				spawnSync(...call) {
					calls.push(call);
					memory.store.set(call[1][2], bytes);
					return result;
				}
			}
		}
	});
	return { archiveOf: tool.internals.archiveOf, calls };
}

test('an archive is downloaded to the scratch folder, or taken where given', () => {
	const source = (text) => ({ url: ARCHIVE, sha256: hash(text) });
	const file = path.join('/scratch', 'words.txt');
	const loaded = withCurl('fetched');
	assert.equal(loaded.archiveOf(source('fetched'), undefined, '/scratch'), file);
	assert.deepEqual(loaded.calls, [['curl', ['-sSfL', '-o', file, ARCHIVE], { encoding: 'utf8' }]]);
	const given = withCurl('fetched');
	const kept = path.join('/given', 'words.txt');
	assert.equal(given.archiveOf(source('given'), '/given', '/scratch'), kept);
	assert.deepEqual(given.calls, []);
	assert.throws(() => given.archiveOf(source('fetched'), '/given', '/scratch'), {
		message: `${kept} is not the pinned ${ARCHIVE} (SHA-256 differs)`
	});
	for (const result of [
		{ status: 22, stderr: 'not found' },
		{ status: 0, error: new Error('ENOENT'), stderr: 'not found' }
	])
		assert.throws(
			() => withCurl('fetched', result).archiveOf(source('fetched'), undefined, '/scratch'),
			{ message: `download of ${ARCHIVE} failed: not found` }
		);
});

/** Asserts that a call exits with 1 after this one reason. */
const exits = (call, reason) => {
	const check = (error) => {
		assert.ok(error instanceof Exit, String(error));
		assert.deepEqual([error.code, error.err], [1, [`import-count-tables: ${reason}`]]);
		return true;
	};
	return call instanceof Promise ? assert.rejects(call, check) : assert.throws(call, check);
};

test('an option takes the argument after it', () => {
	const option = (...argv) => loadTool(TOOL, { argv, expose: EXPOSE }).internals.option('only');
	assert.equal(option('--record-pins'), undefined);
	assert.equal(option('--only', 'a--'), 'a--');
	assert.equal(option('x', '--only', 'a', 'b'), 'a');
	exits(() => option('--only'), '--only needs a value');
	exits(() => option('--only', '--record-pins'), '--only needs a value');
});

const LIST = (output, more = {}) => ({
	output,
	kind: 'word_counts',
	url: `https://example.org/${path.basename(output)}.txt`,
	sha256: hash(`${path.basename(output)}\t3`),
	...more
});
const SCRATCH = path.join(os.tmpdir(), 'ergopti-count-sources-');

/**
 * The command over these sources, whose archives /given holds, with a small
 * engine script in place of the generated data.
 * @param {object} options - tables, argv, sources and files (over the
 *   defaults), register (over each table's url), and loadTool's options.
 * @returns {object} loadTool's result, with memory and the tables read back.
 */
function command({ tables, argv = [], sources = {}, files = {}, register = {}, ...options }) {
	const checked = [];
	const entries = tables.map(({ output, url }) => [output, { url, prune_ratio: 0 }]);
	const memory = memoryFs({
		[SOURCES]: JSON.stringify({ schema_version: 1, tables, ...sources }),
		[REGISTER]: JSON.stringify({ files: { ...Object.fromEntries(entries), ...register } }),
		[DATA]: 'var DATA = 1;',
		'/engine.js': `var LAYOUT_ANALYSIS = {
			libraryLayouts: () => ${JSON.stringify(LAYOUTS.map((id) => ({ id })))},
			prepareNgrams: (counts) => counts,
			measure: () => ({ metrics: { one: DATA } }),
			wordTable: (words) => words
		};`,
		...Object.fromEntries(
			tables.map(({ output }) => {
				const name = path.basename(output);
				return [path.join('/given', `${name}.txt`), `${name}\t3`];
			})
		),
		...files
	});
	const tool = loadTool(TOOL, {
		expose: EXPOSE,
		argv: ['--archive-dir', '/given', ...argv],
		...options,
		stubs: {
			'node:fs': {
				...memory,
				createReadStream: (file) => Readable.from([memory.store.get(file)])
			},
			'../codegen/codegen-layout-analysis-data-js.cjs': {
				ENGINE_PATH: '/engine.js',
				COUNT_TABLE_FORMAT: 'f',
				COUNT_TABLE_VERSION: 9,
				wordListCounts: () => ({ chars: { a: 1 }, bigrams: { ab: 1 }, trigrams: { abc: 1 } }),
				wordListWords: (_engine, list, into = {}) => Object.assign(into, { [list]: 1 }),
				countTableCounts: (text, output) => checked.push([output, text])
			}
		}
	});
	return { ...tool, memory, checked };
}
const target = (output) => repoPaths.abs('corpus', ...output.split('/'));

test('each table is written to its folder and read back', async () => {
	const run = command({ tables: [LIST('fr/un'), LIST('en/two')] });
	await run.internals.main();
	const { memory } = run;
	assert.deepEqual(memory.written, [target('fr/un'), target('en/two')]);
	const text = memory.store.get(target('fr/un'));
	assert.match(text, /"counted_as": "word_list"/);
	assert.match(text, /"words": \{\n\t\t"un 3": 1\n\t\}/);
	assert.deepEqual(run.checked, [
		['fr/un', text],
		['en/two', memory.store.get(target('en/two'))]
	]);
	assert.deepEqual(run.out.slice(0, 3), [
		'import-count-tables: fr/un: 1 words',
		'import-count-tables: fr/un: pruning changes a metric by at most 0 ()',
		`import-count-tables: wrote fr/un (${text.length} bytes)`
	]);
	assert.deepEqual(memory.made, [
		[SCRATCH, 'temporary'],
		[path.dirname(target('fr/un')), { recursive: true }],
		[path.dirname(target('en/two')), { recursive: true }]
	]);
	assert.deepEqual(memory.removed, [[`${SCRATCH}test`, { recursive: true, force: true }]]);
});

test('--only builds one table', async () => {
	const run = command({ tables: [LIST('fr/un'), LIST('en/two')], argv: ['--only', 'en/two'] });
	await run.internals.main();
	assert.deepEqual(run.memory.written, [target('en/two')]);
});

test('--record-pins writes the streamed hash into the sources, and nothing else does', async () => {
	const shard = shardOf(['mot\t2000,1,1']);
	const url = 'https://example.org/books';
	const table = {
		...books(['https://example.org/s.gz', '']),
		output: 'fr/books',
		kind: 'google_books_1grams',
		url
	};
	const files = { [path.join('/given', 's.gz')]: shard };
	const run = command({ tables: [table], files, argv: ['--record-pins'] });
	await run.internals.main();
	assert.deepEqual(run.memory.written, [SOURCES, target('fr/books')]);
	const shards = [{ url: 'https://example.org/s.gz', sha256: hash(shard) }];
	assert.equal(
		run.memory.store.get(SOURCES),
		`${JSON.stringify({ schema_version: 1, tables: [{ ...table, shards }] }, null, '\t')}\n`
	);
	const unpinned = command({ tables: [table], files });
	await assert.rejects(unpinned.internals.main(), /is not its pin/);
	assert.deepEqual(unpinned.memory.written, []);
	assert.equal(unpinned.memory.removed.length, 1, 'the scratch folder goes after a failure');
});

test('sources of another shape are refused', async () => {
	for (const sources of [{ schema_version: 2 }, { tables: { length: 0 } }])
		await exits(
			command({ tables: [], sources }).internals.main(),
			'count_table_sources.json is refused'
		);
});

test('a table the register does not list by its URL, or of no known kind, is refused', async () => {
	const { url } = LIST('fr/un');
	const reason = `fr/un: ${repoPaths.rel('corpus.common', 'register.json')} must list it with url ${url}`;
	for (const entry of [undefined, { url: 'https://example.org/other' }]) {
		const run = command({ tables: [LIST('fr/un')], register: { 'fr/un': entry } });
		await exits(run.internals.main(), reason);
		assert.deepEqual(run.memory.written, []);
	}
	const other = command({ tables: [LIST('fr/un', { kind: 'other' })] });
	await exits(other.internals.main(), 'fr/un: kind other');
});

test('the command prints its failure and exits with 1; a require runs nothing', async () => {
	const failed = await new Promise((resolve) => {
		const run = command({
			tables: [LIST('fr/un', { sha256: 'other' })],
			main: true,
			exit: (code) => resolve({ code, err: run.err })
		});
	});
	assert.equal(failed.code, 1);
	assert.equal(failed.err.length, 1);
	assert.match(failed.err[0].message, /un\.txt is not the pinned /);

	const idle = command({ tables: [LIST('fr/un')] });
	await new Promise(setImmediate);
	assert.deepEqual([idle.memory.made, idle.memory.written], [[], []]);
});
