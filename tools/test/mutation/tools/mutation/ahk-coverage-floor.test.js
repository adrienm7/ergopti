// tools/test/mutation/tools/mutation/ahk-coverage-floor.test.js

/**
 * ==============================================================================
 * MODULE: AutoHotkey Coverage Floor Behavior
 * DESCRIPTION:
 * A source with more lines no test runs than the floor lists is named, as is one
 * whose floor can go down; a measure that is not whole is refused; and the floor
 * of the repository says why for every line only a real Windows runs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import floorTool from '../../../../mutation/ahk-coverage-floor.cjs';

const { REPO_ROOT, rel } = repoPaths;
const { judgeFloor, shrunk, totals, wholeSources } = floorTool;
const measured = (file, lines, ...missedLines) => ({ file, lines, missedLines });
const floor = (files, unsteady = {}) => ({ files, unsteady, real_windows: [] });

test('a source that loses a line is named with its lines, whatever another one gains', () => {
	const sources = [measured('a.ahk', 9, 3, 7), measured('b.ahk', 9)];
	const { worse, better } = judgeFloor(sources, floor({ 'a.ahk': 1, 'b.ahk': 4 }));
	assert.deepEqual(worse, ['a.ahk: 2 lines no test runs, 1 allowed (lines 3, 7)']);
	assert.deepEqual(better, ['b.ahk: 0 lines no test runs, the floor still says 4']);
});

test('a source the floor does not list is run whole', () => {
	assert.equal(judgeFloor([measured('new.ahk', 5, 2)], floor({})).worse.length, 1);
	assert.deepEqual(judgeFloor([measured('new.ahk', 5)], floor({})), { worse: [], better: [] });
});

test('only the first lines of a long list are printed', () => {
	const lines = Array.from({ length: 30 }, (_, index) => index + 1);
	const [sentence] = judgeFloor([measured('a.ahk', 40, ...lines)], floor({})).worse;
	assert.match(sentence, /30 lines no test runs, 0 allowed \(lines 1, .*, 20, …\)$/);
});

test('a line that depends on the speed of the host neither passes nor lowers the floor', () => {
	const kept = floor({ 'a.ahk': 3 }, { 'a.ahk': { lines: 2, reason: 'a timer' } });
	assert.deepEqual(judgeFloor([measured('a.ahk', 9, 1)], kept), { worse: [], better: [] });
	assert.equal(judgeFloor([measured('a.ahk', 9)], kept).better.length, 1);
	assert.equal(judgeFloor([measured('a.ahk', 9, 1, 2, 3, 4)], kept).worse.length, 1);
});

test('a source that left the driver leaves the floor', () => {
	const old = floor({ 'gone.ahk': 2 });
	assert.deepEqual(judgeFloor([], old).better, ['gone.ahk: listed and no longer shipped']);
	assert.deepEqual(shrunk([], old).files, {});
});

test('the floor takes every count that fell and none that rose', () => {
	const sources = [measured('a.ahk', 9, 1), measured('b.ahk', 9, 1, 2), measured('c.ahk', 9)];
	const next = shrunk(sources, floor({ 'a.ahk': 4, 'b.ahk': 1, 'c.ahk': 1 }));
	assert.deepEqual(next.files, { 'a.ahk': 1, 'b.ahk': 1 });
	assert.deepEqual(next.measured, { lines: 27, run: 24 });
	assert.deepEqual(totals(sources), next.measured);
	const slow = floor({ 'a.ahk': 4 }, { 'a.ahk': { lines: 1, reason: 'a timer' } });
	assert.deepEqual(shrunk([sources[0]], slow).files, { 'a.ahk': 2 });
});

test('a measure that is not whole is refused', () => {
	const run = (form, loadFailures = [], notRun = []) => ({ form, loadFailures, notRun });
	const entry = `${products.name('app', 'file_stem')}.ahk`;
	const sources = ['a.ahk', entry].map((file) => measured(rel('ergoptia.windows', file), 1));
	assert.deepEqual(
		wholeSources({ runs: [run('--all'), run('--files')], sources }).map(({ file }) => file),
		['windows/a.ahk', 'entry script'],
		'a source is named from the folder of the driver, the one a user starts by its role'
	);
	for (const runs of [
		[run('--files')],
		[run('--all', ['run_all.ahk'])],
		[run('--all'), run('--files', [], ['t.ahk'])]
	])
		assert.throws(() => wholeSources({ runs, sources }), /whole|part/);
});

test('the floor of the repository gives a reason for every exception', () => {
	const file = path.join(REPO_ROOT, rel('tools.lint', 'baselines/ahk-coverage-floor.json'));
	const {
		files,
		measured: figure,
		unsteady,
		real_windows: real
	} = JSON.parse(fs.readFileSync(file, 'utf8'));
	const left = Object.values(files).reduce((sum, count) => sum + count, 0);
	assert.ok(figure.lines - figure.run <= left, 'the figure and the counts are one measure');
	for (const [source, count] of Object.entries(files)) assert.ok(count > 0, source);
	for (const [source, { lines, reason }] of Object.entries(unsteady)) {
		assert.ok(lines > 0 && lines <= files[source] && reason.length > 20, source);
	}
	for (const { file: source, lines, reason } of real) {
		assert.ok(lines > 0 && lines <= files[source], `${source}: more lines than are left`);
		assert.ok(reason.length > 20, source);
	}
});
