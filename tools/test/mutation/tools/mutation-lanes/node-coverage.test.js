// tools/test/mutation/tools/mutation-lanes/node-coverage.test.js

/**
 * ==============================================================================
 * MODULE: Coverage Reading of the Node Lane
 * DESCRIPTION:
 * What V8 reports becomes, per repository script, the ranges a check executed.
 * A range lost here is a mutant judged by no check; a range invented is a
 * check run for nothing, or a false survivor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { readNodeCoverage, scriptOwner } from '../../../../mutation/node-coverage.cjs';

const posix = process.platform === 'win32' && 'POSIX file modes';

/** Runs a body with a temporary folder, resolved so paths compare. */
function inFolder(body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-coverage-')));
	try {
		return body(base);
	} finally {
		fs.chmodSync(base, 0o700);
		fs.rmSync(base, { recursive: true, force: true });
	}
}

/** Writes files under a root. */
function write(root, files) {
	for (const [file, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	}
}

const range = (startOffset, endOffset, count) => ({ startOffset, endOffset, count });

/** One script of a report: its whole text first, then inner ranges. */
const script = (file, length, ...inner) => ({
	url: pathToFileURL(file).href,
	functions: [{ ranges: [range(0, length, 1)] }, { ranges: inner }]
});

/** The name V8 gives the report of one process. */
const report = (pid) => `coverage-${pid}-1700000000000-0.json`;

/** Writes one process's report. */
function publish(folder, name, result) {
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(path.join(folder, name), JSON.stringify({ result }));
}

/** The ranges alone of what was read. */
const ranged = (found) =>
	Object.fromEntries(Object.entries(found).map(([file, { ranges }]) => [file, { ranges }]));

/** A repository of one 20-character script, in a sandbox. */
function sample(base, files = { 'a/x.cjs': 'x'.repeat(20) }) {
	const root = path.join(base, 'real');
	const sandbox = path.join(base, 'box');
	write(root, files);
	write(sandbox, files);
	const owner = scriptOwner(root, Object.keys(files));
	return { root, sandbox, owner, folder: path.join(base, 'v8') };
}

/** Reads the coverage of reports written for a one-script repository. */
function read(reports, options) {
	return inFolder((base) => {
		const made = sample(base, options);
		reports(made).forEach((result, index) => publish(made.folder, report(index + 1), result));
		const log = path.join(base, 'loaded');
		return ranged(
			readNodeCoverage({ folder: made.folder, log, owner: made.owner, root: made.sandbox })
		);
	});
}

test('inner ranges unpaint and repaint what outer ones painted', () => {
	const found = read(({ sandbox }) => [
		[script(path.join(sandbox, 'a/x.cjs'), 20, range(2, 12, 0), range(5, 8, 3))]
	]);
	assert.deepEqual(found, {
		'a/x.cjs': {
			ranges: [
				[0, 2],
				[5, 8],
				[12, 20]
			]
		}
	});
});

test('a range ending before the script does not run to its end', () => {
	const found = read(({ sandbox }) => [
		[script(path.join(sandbox, 'a/x.cjs'), 20, range(10, 20, 0))]
	]);
	assert.deepEqual(found, { 'a/x.cjs': { ranges: [[0, 10]] } });
});

test('a script nothing executed has no range', () => {
	const found = read(({ sandbox }) => [
		[script(path.join(sandbox, 'a/x.cjs'), 20, range(0, 20, 0))]
	]);
	assert.deepEqual(found, { 'a/x.cjs': { ranges: [] } });
});

test('what two processes executed adds up', () => {
	const found = read(({ sandbox }) => {
		const file = path.join(sandbox, 'a/x.cjs');
		return [
			[script(file, 20, range(5, 20, 0))],
			[script(file, 20, range(0, 15, 0), range(15, 20, 1))]
		];
	});
	assert.deepEqual(found, {
		'a/x.cjs': {
			ranges: [
				[0, 5],
				[15, 20]
			]
		}
	});
});

test('a longer compiled text keeps the ranges of the file', () => {
	const found = read(({ sandbox }) => [
		[script(path.join(sandbox, 'a/x.cjs'), 31, range(4, 6, 0))]
	]);
	assert.deepEqual(found, {
		'a/x.cjs': {
			ranges: [
				[0, 4],
				[6, 20]
			]
		}
	});
});

test('a shorter text of the sandbox file counts the whole file', () => {
	const found = read(({ sandbox }) => [
		[script(path.join(sandbox, 'a/x.cjs'), 19, range(0, 19, 0))]
	]);
	assert.deepEqual(found, { 'a/x.cjs': { ranges: [[0, 20]] } });
});

test('a copy counts when it is as long as the file, not when shorter', () => {
	const copy = (length) =>
		read(({ folder }) => [[script(path.join(folder, 'tmp', 'a', 'x.cjs'), length)]]);
	assert.deepEqual(copy(20), { 'a/x.cjs': { ranges: [[0, 20]] } });
	assert.deepEqual(copy(19), {});
});

test('a script outside the repository, or with another folder, is ignored', () => {
	const found = read(({ sandbox }) => [
		[
			script(path.join(sandbox, 'a/other.cjs'), 20),
			script(path.join(sandbox, 'b/x.cjs'), 20),
			script(path.join(sandbox, 'ba/x.cjs'), 20),
			{ url: 'node:internal/x.cjs', functions: [] }
		]
	]);
	assert.deepEqual(found, {});
});

test('two scripts of one name are told apart by their folders', () => {
	const found = read(({ sandbox }) => [[script(path.join(sandbox, 'b/x.cjs'), 5)]], {
		'a/x.cjs': 'x'.repeat(8),
		'b/x.cjs': 'x'.repeat(5)
	});
	assert.deepEqual(found, { 'b/x.cjs': { ranges: [[0, 5]] } });
});

test('a check that ran no process left no coverage', () => {
	inFolder((base) => {
		const { owner, sandbox, folder } = sample(base);
		assert.deepEqual(readNodeCoverage({ folder, log: 'none', owner, root: sandbox }), {});
	});
});

test('a sandbox reached through a link still owns its shortened scripts', { skip: posix }, () => {
	inFolder((base) => {
		const { owner, sandbox, folder } = sample(base);
		const link = path.join(base, 'link');
		fs.symlinkSync(sandbox, link);
		publish(folder, report(1), [script(path.join(sandbox, 'a/x.cjs'), 3)]);
		const found = ranged(readNodeCoverage({ folder, log: 'none', owner, root: link }));
		assert.deepEqual(found, { 'a/x.cjs': { ranges: [[0, 20]] } });
	});
});

test('reports closed by a tight umask are still read', { skip: posix }, () => {
	inFolder((base) => {
		const { owner, sandbox, folder } = sample(base);
		publish(folder, report(1), [script(path.join(sandbox, 'a/x.cjs'), 20)]);
		fs.chmodSync(path.join(folder, report(1)), 0o000);
		fs.chmodSync(folder, 0o000);
		const found = ranged(readNodeCoverage({ folder, log: 'none', owner, root: sandbox }));
		assert.deepEqual(found, { 'a/x.cjs': { ranges: [[0, 20]] } });
		assert.equal(fs.statSync(folder).mode & 0o777, 0o700);
		assert.equal(fs.statSync(path.join(folder, report(1))).mode & 0o777, 0o600);
	});
});

test('the length of a script is read once and kept', () => {
	inFolder((base) => {
		const { root, owner } = sample(base);
		const own = path.join(root, 'a/x.cjs');
		assert.deepEqual(owner(own, 20, base), { file: 'a/x.cjs', length: 20, whole: false });
		fs.writeFileSync(own, 'x');
		assert.deepEqual(owner(own, 20, base), { file: 'a/x.cjs', length: 20, whole: false });
	});
});

test("the repository's own path wins over a suffix", () => {
	inFolder((base) => {
		const root = path.join(base, 'real');
		write(root, { 'x.cjs': 'x', 'real/x.cjs': 'xx' });
		const owner = scriptOwner(root, ['real/x.cjs', 'x.cjs']);
		assert.equal(owner(path.join(root, 'x.cjs'), 1, base).file, 'x.cjs');
	});
});

test('each script of a shared name keeps its own place, lengths counted in characters', () => {
	const files = { 'a/x.cjs': 'é'.repeat(4), 'b/x.cjs': 'x'.repeat(5) };
	const found = read(({ sandbox }) => [[script(path.join(sandbox, 'a/x.cjs'), 4)]], files);
	assert.deepEqual(found, { 'a/x.cjs': { ranges: [[0, 4]] } });
});

/**
 * What is said of a script some processes evaluated.
 * @param {number[][]} runs For each process, how often it evaluated and how often the hook gave it.
 */
function served(runs, length = 20) {
	return inFolder((base) => {
		const { owner, sandbox, folder } = sample(base);
		const file = path.join(sandbox, 'a/x.cjs');
		const rows = [];
		runs.forEach(([evaluated, given], index) => {
			publish(
				folder,
				report(index + 1),
				Array.from({ length: evaluated }, () => script(file, length))
			);
			for (let turn = 0; turn < given; turn += 1)
				rows.push(`${index + 1}\t${pathToFileURL(file).href}\n`);
		});
		const log = path.join(base, 'loaded');
		if (rows.length > 0) fs.writeFileSync(log, rows.join(''));
		const { disk, loaded } = readNodeCoverage({ folder, log, owner, root: sandbox })['a/x.cjs'];
		return { disk, loaded };
	});
}

const ONLY_HOOK = { disk: false, loaded: true };
const BOTH = { disk: true, loaded: true };

test('a script the hook gave every time it ran needs no mutant on disk', () => {
	assert.deepEqual(served([[1, 1]]), ONLY_HOOK);
	assert.deepEqual(
		served([
			[2, 2],
			[1, 1]
		]),
		ONLY_HOOK
	);
});

test('a script run more often than the hook gave it needs the mutant on disk', () => {
	assert.deepEqual(served([[1, 0]]), { disk: true, loaded: false });
	assert.deepEqual(served([[2, 1]]), BOTH);
	assert.deepEqual(
		served([
			[1, 1],
			[1, 0]
		]),
		BOTH
	);
	// A load by one process says nothing of another.
	assert.deepEqual(
		served([
			[0, 1],
			[1, 0]
		]),
		{ disk: true, loaded: false }
	);
});

test('a shortened script needs the disk, however it was loaded', () => {
	assert.deepEqual(served([[1, 1]], 19), BOTH);
});

test('a name from the repository is the one file ending with it, or none', () => {
	inFolder((base) => {
		const { root } = sample(base, { 'a/lib/x.cjs': 'x', 'b/other/x.cjs': 'x' });
		const owner = scriptOwner(root, ['a/lib/x.cjs', 'b/other/x.cjs']);
		assert.equal(owner('lib/x.cjs', 1, base).file, 'a/lib/x.cjs');
		assert.equal(owner('gone/x.cjs', 1, base), null);
	});
});
