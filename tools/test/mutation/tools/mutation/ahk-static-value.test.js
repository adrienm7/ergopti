// tools/test/mutation/tools/mutation/ahk-static-value.test.js

/**
 * ==============================================================================
 * MODULE: Code Only A Static Value Runs
 * DESCRIPTION:
 * AutoHotkey computes a « static » value once a process, so only the first test of a
 * process enters what the value calls. The other tests of its function would compute it
 * too, alone: a mutant there must meet them all, or a test that kills it by hand never
 * judges it and the report names a survivor that is none.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { Coverage } from '../../../../mutation/ahk-coverage.cjs';
import { AhkLane } from '../../../../mutation/ahk-lane.cjs';
import { onceValues } from '../../../../mutation/ahk-once.cjs';
import { instrument, readReached } from '../../../../mutation/ahk-recorder.cjs';
import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';

const OWNER = [
	'Owner(A) {',
	'\tstatic Table := Build() ; once',
	'\treturn Table[A]',
	'}',
	'Alone() => 1',
	''
].join('\n');
const HELPER = ['Build() {', '\treturn Deep()', '}', 'Deep() => Map()', 'Other() => 2', ''].join(
	'\n'
);
const FILES = ['one.ahk', 'two.ahk', 'three.ahk'];

/** The sources of a lane, numbered as it numbers them. */
function sourcesOf(texts) {
	let next = 1;
	return new Map(
		Object.entries(texts).map(([file, source]) => {
			const functions = listFunctions(source);
			return [file, { source, functions, ids: functions.map(() => next++), paths: [file] }];
		})
	);
}

/** The number of a function. */
const idOf = (sources, name) => {
	for (const { functions, ids } of sources.values()) {
		const at = functions.findIndex((entry) => entry.name === name);
		if (at !== -1) return ids[at];
	}
	throw new Error(`no function ${name}`);
};

/**
 * Measures three test files in one process: all enter Owner but the last, and the first
 * one alone sees its static value computed.
 */
async function measured(
	cache,
	selected,
	{ texts = { 'owner.ahk': OWNER, 'helper.ahk': HELPER } } = {}
) {
	const sources = sourcesOf(texts);
	const id = (name) => idOf(sources, name);
	const coverage = new Coverage({ cache, hashes: new Map(), killStates: (file) => file });
	const asked = [];
	coverage.fill = async (left, _sources, keep) => {
		asked.push(left);
		const once = new Map([[id('Owner'), new Set([0, id('Build'), id('Deep')])]]);
		left.forEach((file, index) => {
			const reached = file === 'three.ahk' ? [id('Alone')] : [id('Owner')];
			if (index === 0) reached.push(id('Build'), id('Deep'));
			keep(file, [{ file, test: file, ms: 1, reached }], [], index === 0 ? once : undefined);
		});
	};
	await coverage.measure(FILES, sources, selected);
	const entering = (name) => (coverage.tests.get(id(name)) || []).map(({ file }) => file).sort();
	return { asked, coverage, entering, sources, id };
}

test('every test of a function counts for what its static value runs', async () => {
	const { entering, coverage, id } = await measured(new Map(), ['helper.ahk']);
	assert.deepEqual(entering('Build'), ['one.ahk', 'two.ahk']);
	assert.deepEqual(entering('Deep'), ['one.ahk', 'two.ahk'], 'and for what that calls');
	assert.deepEqual(entering('Other'), []);
	assert.deepEqual(
		[...coverage.once.get(id('Build'))].map(({ file }) => file),
		['two.ahk'],
		'the one that saw it computed is no addition'
	);
});

test('a kept coverage is completed by one test file, and only once', async () => {
	const cache = new Map();
	await measured(cache, ['helper.ahk']);
	// What the earlier tool kept: neither what the values entered nor that it was asked.
	for (const [key, value] of cache) {
		if (key.startsWith('once:')) cache.delete(key);
		delete value.told;
	}
	const completed = await measured(cache, ['helper.ahk']);
	assert.deepEqual(completed.asked, [['one.ahk']]);
	assert.deepEqual(completed.entering('Build'), ['one.ahk', 'two.ahk']);
	assert.deepEqual((await measured(cache, ['helper.ahk'])).asked, []);
});

test('a kept coverage without any such value is asked nothing', async () => {
	const texts = { 'owner.ahk': OWNER, 'helper.ahk': HELPER, 'apart.ahk': 'Apart() => 3\n' };
	const cache = new Map();
	await measured(cache, ['apart.ahk'], { texts });
	for (const [key, value] of cache) {
		if (key.startsWith('once:')) cache.delete(key);
		delete value.told;
	}
	assert.deepEqual((await measured(cache, ['apart.ahk'], { texts })).asked, []);
});

test('a chain of static values counts to its end', async () => {
	const chain =
		'First() {\n\tstatic A := Second()\n}\nSecond() {\n\tstatic B := Third()\n}\nThird() => 1\n';
	const sources = sourcesOf({ 'chain.ahk': chain });
	const id = (name) => idOf(sources, name);
	const coverage = new Coverage({
		cache: new Map(),
		hashes: new Map(),
		killStates: (file) => file
	});
	coverage.fill = async (left, _sources, keep) => {
		// The first test enters Second by itself, so that First never sees Third entered.
		const once = new Map([
			[id('Second'), new Set([0, id('Third')])],
			[id('First'), new Set([0, id('Second')])]
		]);
		const reached = [[id('Second'), id('Third')], [id('First'), id('Second')], []];
		left.forEach((file, at) =>
			keep(
				file,
				[{ file, test: file, ms: 1, reached: reached[at] }],
				[],
				at === 0 ? once : undefined
			)
		);
	};
	await coverage.measure(FILES, sources, ['chain.ahk']);
	assert.deepEqual(
		coverage.tests.get(id('Third')).map(({ file }) => file),
		['one.ahk', 'two.ahk']
	);
});

test('a quick look gives a mutant the tests no batch could ask', async () => {
	const { coverage, sources } = await measured(new Map(), ['helper.ahk']);
	const mutant = { file: 'helper.ahk', start: HELPER.indexOf('return Deep'), source: HELPER };
	const lane = new AhkLane({
		quick: true,
		suite: 's',
		cache: new Map(),
		killStates: (file) => file,
		sources,
		coverage
	});
	lane.batches.met.add(mutant);
	lane.batches.likeliest = () => [];
	const asked = () =>
		lane
			.stages(mutant)
			.stages.flat()
			.map(({ file }) => file);
	assert.deepEqual(asked(), ['two.ahk']);
	coverage.once = new Map();
	assert.deepEqual(asked(), []);
});

test('what each static value enters is read apart from the tests', () => {
	const { tests, once } = readReached('1\t4\nonce\t4\t0\nonce\t4\t7\nonce\t5\t0\n2\t4\n');
	assert.deepEqual(
		[...once].map(([id, entered]) => [id, [...entered]]),
		[
			[4, [0, 7]],
			[5, [0]]
		]
	);
	assert.deepEqual(
		[...tests],
		[
			[1, [4]],
			[2, [4]]
		]
	);
});

test('only a static value of a function that calls something is noted', () => {
	const source = [
		'class Box {',
		'\tstatic Held := Made()',
		'\tstatic Size(X) {',
		'\t\tstatic',
		'\t\tstatic One := 1, Two := Pair(1, 2)',
		'\t\t\t. "z", Last := [3]',
		'\t\tlocal Four := Made()',
		'\t}',
		'}',
		'static Top := Made()'
	].join('\n');
	const functions = listFunctions(source);
	assert.deepEqual(
		onceValues(source, functions).map(({ owner, start, end }) => [
			functions[owner].name,
			source.slice(start, end)
		]),
		[['Size', 'Pair(1, 2)\n\t\t\t. "z"']]
	);
});

test('a value stays itself while it says when it is computed', () => {
	const told = (step) => `IsSet(MutationReached) ? MutationReached(1, ${step}) : 0`;
	assert.ok(
		instrument(OWNER, listFunctions(OWNER), [1, 2]).includes(
			`static Table := [${told(1)}, (Build()\n), ${told(-1)}][2] ; once\n`
		)
	);
});
