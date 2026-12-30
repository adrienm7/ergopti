// tools/test/ci_readers/false_greens_command.test.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Command Tests
 * DESCRIPTION:
 * find-false-greens.cjs is a ratchet: without the counts it compares with, or without the
 * tests it scans, it was green. A damaged baseline, a count the baseline lacks, a mistyped
 * pattern and an empty tree are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const Finder = require('../find-false-greens.cjs');

const BASELINE = path.join(__dirname, '..', 'false-greens-baseline.json');
const COUNTS = JSON.parse(fs.readFileSync(BASELINE, 'utf8'));
const EXTENSIONS = { windows: '.ahk', macos: '.lua', linux: '.lua' };
const TAUTOLOGY = 'assert_true(true)\n';

/**
 * Runs the command over three small trees and a baseline of its own.
 * @param {object} t The test.
 * @param {{args?: string[], baseline?: string|null, macos?: string|null}} [options] The arguments,
 *   the baseline's text, null for none, and the text of the one macOS test, null for none.
 * @returns {{status: number, output: string, written: string|null}}
 */
function run(t, { args = [], baseline = JSON.stringify(COUNTS), macos = '-- a\n' } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-false-greens-'));
	const trees = Finder.TREES.map((tree) => ({ ...tree }));
	const [read, exists, write] = [fs.readFileSync, fs.existsSync, fs.writeFileSync];
	const kept = [console.log, console.error];
	const lines = [];
	let written = null;
	try {
		for (const tree of Finder.TREES) {
			tree.dir = path.join(root, tree.name);
			fs.mkdirSync(tree.dir);
			const text = tree.name === 'macos' ? macos : '\n';
			if (text !== null) write(path.join(tree.dir, `test_a${EXTENSIONS[tree.name]}`), text);
		}
		fs.readFileSync = (file, ...rest) => {
			if (file !== BASELINE) return read(file, ...rest);
			if (baseline === null) throw Object.assign(new Error('no such file'), { code: 'ENOENT' });
			return baseline;
		};
		fs.existsSync = (file) => (file === BASELINE ? baseline !== null : exists(file));
		fs.writeFileSync = (file, text, ...rest) => {
			if (file !== BASELINE) return write(file, text, ...rest);
			written = text;
		};
		console.log = (text) => lines.push(text);
		console.error = (text) => lines.push(text);
		const status = Finder.main(args);
		return { status, output: lines.join('\n'), written };
	} finally {
		[fs.readFileSync, fs.existsSync, fs.writeFileSync] = [read, exists, write];
		[console.log, console.error] = kept;
		Finder.TREES.forEach((tree, at) => Object.assign(tree, trees[at]));
		fs.rmSync(root, { recursive: true, force: true });
	}
}

test('a clean tree is within its baseline, and a new occurrence is over it', (t) => {
	const clean = run(t);
	assert.equal(clean.status, 0);
	assert.match(clean.output, /within baseline \(0 vs 0\)/);
	const over = run(t, { macos: TAUTOLOGY });
	assert.equal(over.status, 1);
	assert.match(over.output, /1 new occurrence\(s\) above baseline/);
	assert.match(over.output, /macos\/test_a\.lua:1/);
});

for (const [name, baseline, message] of [
	['is missing', null, /no such file/],
	['is damaged', '{"tautology": 0,', /JSON/],
	['is no object', 'null', /no count of tautology/],
	['lacks a count', JSON.stringify({ ...COUNTS, tautology: undefined }), /no count of tautology/],
	[
		'holds a count that is no number',
		JSON.stringify({ ...COUNTS, tautology: 'many' }),
		/no count of tautology/
	],
	[
		'holds a count below zero',
		JSON.stringify({ ...COUNTS, 'bare-try': -1 }),
		/no count of bare-try/
	]
])
	test(`a baseline that ${name} is refused, though nothing is over it`, (t) => {
		assert.throws(() => run(t, { baseline, macos: TAUTOLOGY }), message);
	});

test('an argument the command does not know is refused', (t) => {
	for (const argument of ['--pattern=tautologies', '--pattern=', '--lists', 'tautology'])
		assert.throws(() => run(t, { args: [argument], macos: TAUTOLOGY }), {
			message: `unknown argument ${argument}`
		});
});

test('one pattern is judged alone', (t) => {
	assert.equal(run(t, { args: ['--pattern=tautology'], macos: TAUTOLOGY }).status, 1);
	assert.equal(run(t, { args: ['--pattern=dead-test'], macos: TAUTOLOGY }).status, 0);
});

test('a tree without a test is refused', (t) => {
	assert.throws(() => run(t, { macos: null }), { message: /no test of macos in / });
});

test('the baseline is written with the counts of the scan', (t) => {
	const { status, written } = run(t, {
		args: ['--update-baseline'],
		macos: TAUTOLOGY,
		baseline: null
	});
	assert.equal(status, 0);
	assert.equal(written, `${JSON.stringify({ ...COUNTS, tautology: 1 }, null, '\t')}\n`);
});
