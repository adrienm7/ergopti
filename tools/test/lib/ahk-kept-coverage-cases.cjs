// tools/test/lib/ahk-kept-coverage-cases.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Kept Between Runs, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the measure of the tests of the
 * AutoHotkey lane: it takes most of an hour, so a run only measures again the test
 * files that changed, whichever source file it is asked about.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Coverage } = require('../../mutation/ahk-coverage.cjs');

const SOURCES = new Map(
	['a.ahk', 'b.ahk'].map((file, index) => [
		file,
		{
			source: `${file}() {\n}\n`,
			functions: [{ name: 'whole', start: 0, end: 0 }],
			ids: [index + 1],
			paths: []
		}
	])
);
const FILES = ['one.ahk', 'two.ahk'];

/** Runs the tool once over some sources, and tells which test files it measured. */
async function run(kept, selected, { whole = 'w', own = {}, text = {} } = {}) {
	const coverage = new Coverage({
		cache: { get: (key) => kept.get(key), set: (key, value) => kept.set(key, value) },
		hashes: { get: (file) => `${whole} ${own[file] || ''} ${file}` },
		killStates: (file) => `${own[file] || 'n'} ${file}`
	});
	let measured = [];
	coverage.fill = async (left, sources, keep) => {
		measured = left;
		// Each test enters the function of both sources.
		const ids = sources.flatMap((source) => source.ids);
		for (const file of left) keep(file, [{ file, test: file, ms: 1, reached: ids }], []);
	};
	const sources = new Map(
		[...SOURCES].map(([file, entry]) => [file, { ...entry, source: text[file] || entry.source }])
	);
	await coverage.measure(FILES, sources, selected);
	const enters = [...coverage.tests].map(
		([id, tests]) => `${id}: ${tests.map(({ file }) => file)}`
	);
	return { measured, enters };
}

/** Runs every case. */
async function checkKeptCoverage() {
	const kept = new Map();
	const first = await run(kept, ['a.ahk']);
	assert.deepEqual(first, { measured: FILES, enters: ['1: one.ahk,two.ahk'] });
	const second = await run(kept, ['b.ahk']);
	assert.deepEqual(second, { measured: [], enters: ['2: one.ahk,two.ahk'] }, 'of another file');
	const merged = await run(kept, ['a.ahk'], { whole: 'merged' });
	assert.deepEqual(merged.measured, [], 'a change none of the tests names');
	const changed = await run(kept, ['a.ahk'], { own: { 'two.ahk': 'changed' } });
	assert.deepEqual(changed.measured, ['two.ahk'], 'a changed test');
	const rewritten = await run(kept, ['a.ahk'], { text: { 'a.ahk': 'a.ahk() {\n\tb\n}\n' } });
	assert.deepEqual(rewritten.measured, FILES, 'a changed source they enter');

	// The earlier tool made some tests red by itself: a file it kept a red test of is asked again.
	const earlier = new Map();
	await run(earlier, ['a.ahk']);
	const reds = new Map(
		[...earlier].map(([key, value]) => {
			const { told: _told, ...pair } = value;
			if (key.endsWith(':failing')) return [key, key.includes('two.ahk') ? ['red'] : []];
			return [key, value.told ? pair : value];
		})
	);
	assert.deepEqual((await run(reds, ['a.ahk'])).measured, ['two.ahk']);
	assert.deepEqual((await run(reds, ['a.ahk'])).measured, [], 'once');

	// The caches of the earlier tool kept it under the whole state.
	const old = new Map(
		[...kept].map(([key, value]) => [key.replace(/:n (\w+\.ahk)/, ':w  $1'), value])
	);
	assert.ok([...old.keys()].some((key) => key.includes(':w  one.ahk')));
	assert.deepEqual((await run(old, ['b.ahk'])).measured, []);
	assert.deepEqual((await run(old, ['b.ahk'], { whole: 'merged' })).measured, [], 'taken over');
}

module.exports = { checkKeptCoverage };
