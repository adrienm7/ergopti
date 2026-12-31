// tools/test/mutation/tools/modules/word-sources.test.js

/**
 * ==============================================================================
 * MODULE: Word Sources Tests
 * DESCRIPTION:
 * Reads planted word lists, message counts and frozen texts with the libraries of the
 * dictionaries ({tools.lib}): inflected-words.cjs, published-words.cjs and
 * word-context-inputs.cjs.
 *
 * ROOT CAUSE ENCODED:
 * These files are downloaded: one that is not the pinned one must stop the build,
 * and a page of an error must never be kept as if it were the file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import zlib from 'node:zlib';

import inflected from '../../../../lib/inflected-words.cjs';
import published from '../../../../lib/published-words.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import inputs from '../../../../lib/word-context-inputs.cjs';

const { tmpTree } = createRequire(import.meta.url)('../build/lib/tmp-tree.cjs');
const lower = (word) => (/^\p{L}+$/u.test(word) ? word.toLowerCase() : null);

test('the lists of a language are read from the folder or the repository, and pinned', (t) => {
	const folder = tmpTree(t, 'word-lists-', { 'a.txt': 'Bois\n', 'none.txt': 'x' });
	const packed = zlib.gzipSync('Pierre\n');
	fs.writeFileSync(path.join(folder, 'b.txt.gz'), packed);
	// A path is of the repository, wherever the downloads are.
	const committed = path.relative(repoPaths.REPO_ROOT, path.join(folder, 'subtitles.txt'));
	fs.writeFileSync(path.join(folder, 'subtitles.txt'), 'bois 3\neau 1\n');
	const pin = (name) => inputs.sha256(fs.readFileSync(path.join(folder, name)));
	const source = {
		rules: { min_sentences: 1 },
		inputs: [
			{ name: 'a.txt', role: 'words', sha256: pin('a.txt') },
			{ name: 'b.txt.gz', role: 'words', sha256: pin('b.txt.gz') },
			{ name: 'subtitles.txt', path: committed, role: 'subtitles', sha256: pin('subtitles.txt') },
			{ name: 'none.txt', role: 'sentences', sha256: pin('none.txt') }
		]
	};
	assert.deepEqual(
		[...inflected.listedWords(source, folder, lower)],
		[
			['bois', 750_000],
			['pierre', 0],
			['x', 250_000]
		],
		'both lists of one role are known'
	);
	source.inputs[1].sha256 = 'f'.repeat(64);
	assert.throws(() => inflected.listedWords(source, folder, lower), {
		message: `${path.join(folder, 'b.txt.gz')}: SHA-256 ${pin('b.txt.gz')}, pinned ${'f'.repeat(64)}`
	});
});

test('a language without published words is refused by name', () => {
	assert.throws(() => published.packedWords('zz'), { message: 'no published words for « zz »' });
});

test('messages leave out a word only accents tell from another one', (t) => {
	const folder = tmpTree(t, 'messages-', {
		'counts.json': JSON.stringify({ words: { a: 6, Chat: 3, eau: 1 } })
	});
	const template = path.relative(repoPaths.REPO_ROOT, path.join(folder, 'counts.json'));
	const cut = { elisions: [], ligature: false };
	const shares = inputs.readMessageShares(template, 0.5, cut, ['a', 'à', 'chat', 'eau']);
	assert.deepEqual(
		[...shares],
		[
			['chat', 0.15],
			['eau', 0.05]
		]
	);
	assert.equal(inputs.readMessageShares(undefined, 0.5, cut, []).size, 0);
});

test('an input is downloaded once, and an error page is never kept', async (t) => {
	const folder = path.join(tmpTree(t, 'inputs-'), 'texts');
	const input = {
		file: 'x.txt',
		url: 'https://inputs.invalid/x',
		bytes: 6,
		sha256: inputs.sha256('b\na\nb\n')
	};
	const asked = [];
	const answers = [
		{ ok: false, status: 503 },
		{ ok: true, arrayBuffer: async () => new TextEncoder().encode('b\na\nb\n').buffer }
	];
	t.mock.method(globalThis, 'fetch', async (url) => {
		asked.push(url);
		return answers.shift();
	});
	await assert.rejects(inputs.readInput(input, folder), {
		message: 'https://inputs.invalid/x: HTTP 503'
	});
	assert.equal(fs.existsSync(folder), false, 'nothing is written');
	assert.deepEqual(await inputs.readInput(input, folder), ['b', 'a']);
	assert.deepEqual(await inputs.readInput(input, folder), ['b', 'a']);
	assert.deepEqual(asked, [input.url, input.url], 'the third reading takes the file');
	await assert.rejects(inputs.readInput({ ...input, sha256: 'other' }, folder), /pinned other$/);
	await assert.rejects(inputs.readInput({ ...input, bytes: 7 }, folder), /: 6 bytes, pinned 7$/);
	assert.ok(folder.startsWith(fs.realpathSync(os.tmpdir())));
});

test('an input is fetched only from an address that names its version', () => {
	for (const url of [
		'https://object.pouta.csc.fi/OPUS-Tatoeba/v2023-04-12/mono/fr.txt.gz',
		'https://object.pouta.csc.fi/OPUS-GlobalVoices/v2018q4/mono/de.txt.gz',
		'https://huggingface.co/datasets/OpenLLM-France/Claire/resolve/a3bc5bb4799533dd748512e181475007a3bb4331/FR/a.txt',
		'https://github.com/adrienm7/ergopti/releases/download/word-inputs-2026-12/german-nouns-7b34ca76.csv.gz'
	]) {
		assert.equal(inputs.isFixedAddress(url), true, url);
	}
	for (const url of [
		'https://raw.githubusercontent.com/gambolputty/german-nouns/main/german_nouns/nouns.csv',
		'https://kaikki.org/dictionary/Dutch/kaikki.org-dictionary-Dutch.jsonl',
		'https://object.pouta.csc.fi/OPUS-Tatoeba/latest/mono/fr.txt.gz',
		'https://huggingface.co/datasets/OpenLLM-France/Claire/resolve/main/FR/a.txt',
		'https://github.com/adrienm7/ergopti/releases/latest/download/a.gz',
		'http://object.pouta.csc.fi/OPUS-Tatoeba/v2023-04-12/mono/fr.txt.gz'
	]) {
		assert.equal(inputs.isFixedAddress(url), false, url);
	}
});
