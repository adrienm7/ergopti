// tools/test/mutation/tools/dev/renumber-suite-ordinals.test.js

/**
 * ==============================================================================
 * MODULE: Suite Ordinal Renumbering Tests
 * DESCRIPTION:
 * The renumbering on an in-memory features folder: the order it gives, the
 * bytes it changes, the files it leaves alone and its all-or-nothing refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

const SOURCE = tool('dev', 'coordinator', 'renumber-suite-ordinals.cjs');
const DIR = '/features';

/** A suite file, one field a line; `extra` lines sit between id and ordinal. */
const suite = (checks) =>
	`{\n\t"checks": [\n${checks
		.map(([id, ordinal, extra = []]) =>
			[`\t\t{`, `\t\t\t"id": "${id}",`, ...extra, `\t\t\t"ordinal": ${ordinal}`, '\t\t}'].join('\n')
		)
		.join(',\n')}\n\t]\n}\n`;

/** Runs the tool over the folders `{name: content|null}`, listed in that order. */
function renumber(folders, { argv = [DIR], dir = DIR } = {}) {
	const fs = fakeFs(
		Object.fromEntries(
			Object.entries(folders)
				.filter(([, content]) => content !== null)
				.map(([name, content]) => [path.join(dir, name, 'suite.json'), content])
		)
	);
	const listed = [];
	fs.readdirSync = (folder) => {
		listed.push(folder);
		return Object.keys(folders);
	};
	const console_ = fakeConsole();
	let error = null;
	try {
		load(SOURCE, {
			console: console_,
			process: fakeProcess({ argv: ['node', 'x', ...argv] }),
			fakes: { fs }
		});
	} catch (caught) {
		error = caught;
	}
	const written = Object.fromEntries(
		fs.log.map(([, file, text, encoding]) => {
			assert.equal(encoding, undefined);
			return [path.basename(path.dirname(file)), text];
		})
	);
	return { fs, listed, written, out: console_.out, error };
}

test('ordinals become contiguous, file order kept, ties broken by file name', () => {
	const run = renumber({
		b: suite([
			['b1', 2],
			['b2', 9]
		]),
		none: null,
		a: suite([
			['a1', 2],
			['a2', 1],
			['a3', 7]
		])
	});
	assert.equal(run.error, null);
	assert.deepEqual(run.listed, [DIR]);
	// Keys: a1 2, a2 2 (never before a1), b1 2, a3 7, b2 9.
	assert.equal(
		run.written.a,
		suite([
			['a1', 1],
			['a2', 2],
			['a3', 4]
		])
	);
	assert.equal(
		run.written.b,
		suite([
			['b1', 3],
			['b2', 5]
		])
	);
	assert.deepEqual(run.out, ['[OK] renumbered 5 suite check(s).']);
});

test('a numbered tree is left untouched', () => {
	const run = renumber({
		a: suite([
			['x', 1],
			['y', 2]
		]),
		b: suite([['z', 3]])
	});
	assert.deepEqual(run.fs.log, []);
	assert.deepEqual(run.out, ['[OK] renumbered 0 suite check(s).']);
});

test('only the files that change are written', () => {
	const run = renumber({ a: suite([['x', 1]]), b: suite([['y', 5]]) });
	assert.deepEqual(Object.keys(run.written), ['b']);
});

test('other one-line fields and special characters in an id are allowed', () => {
	const extra = ['\t\t\t"always": true,', '\t\t\t"run_on": "linux",'];
	const id = 'a.b*c+d?e^f$g{h}i(j)k|l[m]';
	const run = renumber({ a: suite([[id, 4, extra]]) });
	assert.equal(run.error, null);
	assert.equal(run.written.a, suite([[id, 1, extra]]));
});

test('a check matched no time or twice stops everything before any write', () => {
	const inline = '{"checks": [{"id": "q", "ordinal": 8}]}';
	const missing = renumber({ a: suite([['x', 3]]), b: inline });
	assert.equal(
		missing.error.message,
		`${path.join(DIR, 'b', 'suite.json')}: check q matched 0 times`
	);
	assert.deepEqual(missing.fs.log, []);
	const twice = renumber({
		a: suite([
			['x', 3],
			['x', 4]
		])
	});
	assert.equal(
		twice.error.message,
		`${path.join(DIR, 'a', 'suite.json')}: check x matched 2 times`
	);
});

test('without an argument the repository features folder is used', () => {
	const dir = repoPaths.abs('tools.test', 'features');
	const run = renumber({ a: suite([['x', 2]]) }, { argv: [], dir });
	assert.deepEqual(run.listed, [dir]);
	assert.equal(run.written.a, suite([['x', 1]]));
	const relative = renumber({}, { argv: ['rel'] });
	assert.deepEqual(relative.listed, [path.resolve('rel')]);
});

test('checks of one file with equal keys keep their file order', () => {
	const ids = ['p', 'q', 'r', 's'];
	const run = renumber({ a: suite(ids.map((id) => [id, 9])) });
	assert.equal(run.written.a, suite(ids.map((id, i) => [id, i + 1])));
});

// The paths are ordered, not the folder names: « x-y/ » sorts before « x/ ».
test('files are ordered by their whole path', () => {
	const run = renumber({ x: suite([['a', 1]]), 'x-y': suite([['b', 1]]) });
	assert.equal(run.error, null);
	assert.deepEqual(run.written, { x: suite([['a', 2]]) });
});
