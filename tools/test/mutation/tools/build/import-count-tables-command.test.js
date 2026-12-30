// tools/test/mutation/tools/build/import-count-tables-command.test.js

/**
 * ==============================================================================
 * MODULE: Count Table File And Command Behaviour Tests
 * DESCRIPTION:
 * The table file with its pruning check, and the command: archives, options,
 * pins and refusals, with fake processes and an in-memory file system.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import os from 'node:os';
import path from 'node:path';
import { Readable } from 'node:stream';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import Analysis from '../../../../codegen/layouts/codegen-layout-analysis-data-js.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { LAYOUTS, hash, shardOf, books, measuring } from './lib/count-tables.cjs';

const { Exit, loadTool, memoryFs } = loader;
const TOOL = 'imports/import-count-tables.cjs';
const EXPOSE = ['archiveOf', 'booksCounts', 'main', 'option'];
const SOURCES = repoPaths.abs('corpus.common', 'count_table_sources.json');
const REGISTER = repoPaths.abs('corpus.common', 'register.json');
const DATA = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
const { exports: Import } = loadTool(TOOL);
const engine = Analysis.loadEngine();

// ============================
// ======= 1/ The table =======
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
// ======= 2/ The command =======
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
			'../../codegen/layouts/codegen-layout-analysis-data-js.cjs': {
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
