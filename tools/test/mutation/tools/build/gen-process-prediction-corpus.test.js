// tools/test/mutation/tools/build/gen-process-prediction-corpus.test.js

/**
 * ==============================================================================
 * MODULE: Process Prediction Corpus Generator Tests
 * DESCRIPTION:
 * Runs gen-process-prediction-corpus.lua on a copy of its inputs in a temporary
 * folder, so the committed corpus is never written: the copy must give it byte
 * for byte, from any working directory, and every vector must be complete.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { rel } = require('../../../../lib/repo-paths.cjs');
const { REPO, runLua } = require('./lib/lua-script.cjs');
const { CORPUS, SCRIPT, copy } = require('./lib/process-prediction-copy.cjs');
const { tmpTree } = require('./lib/tmp-tree.cjs');

const MOUNTED = rel('ergoptia.shared', 'tests/corpus/llm/process_prediction_vectors.json');

/** Runs the copy's generator and returns what it wrote and printed. */
function generate(root, script = path.join(root, SCRIPT), cwd = root) {
	fs.rmSync(path.join(root, CORPUS), { force: true });
	const { status, stdout, stderr } = runLua([script], cwd);
	assert.equal(status, 0, stderr);
	assert.equal(stdout, '', 'nothing but the corpus file carries the JSON');
	return { written: fs.readFileSync(path.join(root, CORPUS)), stderr };
}

test('the committed inputs give the committed corpus byte for byte', (t) => {
	const committed = fs.readFileSync(path.join(REPO, CORPUS));
	const { written } = generate(copy(t));
	assert.equal(written.toString(), committed.toString());
	assert.ok(written.equals(committed));
});

test('it writes the package corpus, never the mounted copy the next generation replaces', (t) => {
	const root = copy(t);
	const mounted = path.join(root, MOUNTED);
	fs.mkdirSync(path.dirname(mounted), { recursive: true });
	generate(root);
	assert.equal(fs.existsSync(mounted), false);
});

test('it runs from any working directory, by an absolute or a relative path', (t) => {
	const root = copy(t);
	const folder = path.dirname(SCRIPT);
	const elsewhere = tmpTree(t, 'corpus-cwd-');
	const expected = generate(root).written;
	for (const [script, cwd] of [
		[path.join(root, SCRIPT), elsewhere],
		[SCRIPT, root],
		[path.basename(SCRIPT), path.join(root, folder)],
		[path.join(path.basename(folder), path.basename(SCRIPT)), path.join(root, path.dirname(folder))]
	])
		assert.ok(generate(root, script, cwd).written.equals(expected), `${script} from ${cwd}`);
});

test('a script path spelled with backslashes, as Windows gives it, finds its root', (t) => {
	const root = copy(t);
	const script = `${path.join(root, path.dirname(SCRIPT))}\\${path.basename(SCRIPT)}`;
	// Windows reads this as the script itself; elsewhere it names a file of its own.
	if (path.sep === '/') fs.copyFileSync(path.join(root, SCRIPT), script);
	const { written } = generate(root, script);
	assert.ok(written.equals(fs.readFileSync(path.join(REPO, CORPUS))));
});

test('every vector carries its inputs and, unless discarded, the physical answer', (t) => {
	const { written, stderr } = generate(copy(t));
	const { vectors, version } = JSON.parse(written);
	assert.equal(version, 1);
	assert.equal(new Set(vectors.map(({ id }) => id)).size, vectors.length);
	const types = { deletes: 'number', to_type: 'string', nw: 'string' };
	const flags = ['has_corrections', 'disable_bold'];
	for (const vector of vectors) {
		for (const key of ['full_text', 'tail_text', 'block'])
			assert.equal(typeof vector[key], 'string', `${vector.id} ${key}`);
		for (const key of ['min_words', 'max_words'])
			assert.ok(Number.isInteger(vector[key]), `${vector.id} ${key}`);
		const { is_nil: discarded, ...answer } = vector.expected;
		if (discarded) assert.deepEqual(answer, {}, vector.id);
		else {
			assert.deepEqual(Object.keys(answer), [...Object.keys(types), ...flags], vector.id);
			for (const [key, type] of Object.entries(types)) assert.equal(typeof answer[key], type);
			for (const key of flags) assert.equal(typeof answer[key], 'boolean');
		}
	}
	const summary = stderr.split('\n').filter((line) => line.startsWith('  '));
	assert.equal(summary.length, vectors.length, 'one summary line per vector');
	for (const [index, { id, expected }] of vectors.entries()) {
		assert.ok(summary[index].startsWith(`  ${id.padEnd(32)} -> `), summary[index]);
		assert.equal(summary[index].endsWith('nil (discarded)'), expected.is_nil, id);
		if (!expected.is_nil)
			assert.ok(summary[index].includes(` -> deletes=${expected.deletes} to_type="`), id);
	}
	const end = `\\nWrote ${vectors.length} vectors to .*\\.json\\nRun npm run gen .*\\n$`;
	assert.match(stderr, new RegExp(end));
});

// A parser standing in for the shared one reaches the answers the real one never
// gives: characters JSON must escape, absent fields and no answer at all.
const STAND_IN = `local M = {}
local seen = 0
function M.process_prediction(full_text, tail_text, block, limits)
	seen = seen + 1
	if seen == 1 then
		return { deletes = 3, to_type = 'a"b\\\\c\\nd\\re\\tf', nw = 'x\\\\"', has_corrections = 1, disable_bold = true }
	end
	if seen == 2 then return {} end
	if seen == 3 then return nil end
	return { deletes = limits.max_words, to_type = full_text, nw = block, has_corrections = false }
end
return M
`;

test('each field of an answer reaches the corpus, escaped, with its defaults', (t) => {
	const { written, stderr } = generate(copy(t, STAND_IN));
	const { vectors } = JSON.parse(written);
	const [first, empty, none, ...echoed] = vectors.map(({ expected }) => expected);
	assert.deepEqual(first, {
		is_nil: false,
		deletes: 3,
		to_type: 'a"b\\c\nd\re\tf',
		nw: 'x\\"',
		has_corrections: true,
		disable_bold: true
	});
	assert.deepEqual(empty, {
		is_nil: false,
		deletes: 0,
		to_type: '',
		nw: '',
		has_corrections: false,
		disable_bold: false
	});
	assert.deepEqual(none, { is_nil: true });
	for (const [index, expected] of echoed.entries()) {
		const vector = vectors[index + 3];
		assert.equal(expected.deletes, vector.max_words, 'the word limit of the vector is passed on');
		assert.equal(expected.to_type, vector.full_text);
		assert.equal(expected.nw, vector.block);
	}
	assert.match(stderr, /-> deletes=0 to_type="" nw=""\n/);
});
