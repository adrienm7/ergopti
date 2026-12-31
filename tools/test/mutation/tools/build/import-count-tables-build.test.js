// tools/test/mutation/tools/build/import-count-tables-build.test.js

/**
 * ==============================================================================
 * MODULE: Count Table Build Behaviour Tests
 * DESCRIPTION:
 * The Google Books shards (streaming, retries, pins) and the pruning with its
 * check, with fake downloads, a small engine and an in-memory file system.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import path from 'node:path';
import { Readable } from 'node:stream';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import Analysis from '../../../../codegen/layouts/codegen-layout-analysis-data-js.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { LAYOUTS, hash, shardOf, books, measuring } from './lib/count-tables.cjs';

const { loadTool, memoryFs } = loader;
const TOOL = 'imports/import-count-tables.cjs';
const EXPOSE = ['archiveOf', 'booksCounts', 'main', 'option'];
const SOURCES = repoPaths.abs('corpus.common', 'count_table_sources.json');
const REGISTER = repoPaths.abs('corpus.common', 'register.json');
const DATA = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
const { exports: Import } = loadTool(TOOL);
const engine = Analysis.loadEngine();
const plain = (value) => JSON.parse(JSON.stringify(value));
const empty = () => ({ chars: {}, bigrams: {}, trigrams: {}, words: {} });

// ===============================
// ======= 1/ Google Books =======
// ===============================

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
			'../../codegen/layouts/codegen-layout-analysis-data-js.cjs': {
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

test('equal counts come in n-gram order whatever order they were read in', () => {
	const chars = { a: 1, b: 1, c: 1 };
	const reversed = { c: 1, b: 1, a: 1 };
	for (const given of [chars, reversed])
		assert.deepEqual(
			Import.prune({ chars: given, bigrams: {}, trigrams: {} }, 0).tables.chars.map(([key]) => key),
			['a', 'b', 'c']
		);
});
