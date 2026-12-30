// tools/test/mutation/tools/build/build-dictionaries-run.test.js

/**
 * ==============================================================================
 * MODULE: Dictionary Build Run Mutation Suite
 * DESCRIPTION:
 * The write and check runs of the builder over an in-memory tree and each
 * reported problem.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { load, memoryFs } from './lib/load-module.js';
import {
	ROOT,
	TOOL_REL,
	SOURCES,
	CHARSET,
	NEIGHBOURS,
	sha256,
	CHARSET_TEXT,
	builder,
	section,
	HEADER,
	LEXIQUE,
	EN_TXT,
	FR_TXT,
	WORDS,
	COUNTS,
	tree,
	english,
	french
} from './lib/dictionaries.js';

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
	assert.ok(en.startsWith('# common/dictionary/data/dictionaries/en.txt\n'));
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
			(file) => `build-dictionaries: ${path.relative(ROOT, file)} is stale: run node ${TOOL_REL}`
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
		'build-dictionaries: out/fr.txt does not match its pinned SHA-256 (rebuild with --lexique or --inputs)';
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
		const tool = load('generators/build-dictionaries.cjs', {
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
