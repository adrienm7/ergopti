// tools/test/mutation/tools/mutation-ahk/coverage.test.js

/**
 * ==============================================================================
 * MODULE: Which Tests Enter Which Function
 * DESCRIPTION:
 * How the test files are measured, what is concluded of a process that ends before
 * its last test, and what an earlier run still says of a file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { childFile, tellChildren } from '../../../../mutation/ahk-child.cjs';
import { Coverage, listDigest } from '../../../../mutation/ahk-coverage.cjs';
import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';
import { digest } from '../../../../mutation/digest.cjs';
import { skip, withClock, withWine } from './lib/fake-wine.js';
import { saying } from './lib/said.js';
import { inFolder } from './lib/suite.js';

const SUITE = 'suite';
const at = (name) => `${SUITE}/unit/${name}.ahk`;
const below = (name) => `unit/${name}.ahk`;

/** Sources as a lane numbers them: one function each unless the text holds more. */
function sourcesOf(texts) {
	let next = 1;
	return new Map(
		Object.entries(texts).map(([file, source]) => {
			const functions = listFunctions(source);
			return [file, { source, functions, ids: functions.map(() => next++), paths: [file] }];
		})
	);
}

/** A coverage over one copy, whose processes run one after the other. */
const coverageIn = (root, more = {}) => {
	fs.mkdirSync(path.join(root, SUITE), { recursive: true });
	return new Coverage({
		suite: SUITE,
		roots: [root],
		cache: new Map(),
		hashes: new Map(),
		killStates: () => 'state',
		runner: { write: (files) => `TEST_STATE_PUT_BACK := ProcessStatePutBack ; ${files}\n` },
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		},
		...more
	});
};

/** What one process recorded: its results by name, and what each entered. */
const recorded = (results, more = {}) => ({
	results: results.map(([file, name, status = 'pass', detail = '']) => ({
		file: below(file),
		test: name,
		status,
		detail,
		ms: 1
	})),
	output: '',
	outside: [],
	...more,
	reached: { tests: new Map(), files: new Map(), loading: [], once: new Map(), ...more.reached }
});

/** Measures some files whose processes answer in turn; gives what each process was asked. */
const measured = (names, answers) =>
	inFolder(async (root) => {
		const coverage = coverageIn(root);
		const asked = [];
		coverage.record = async (worker, runner, files, only) => {
			assert.match(fs.readFileSync(runner, 'utf8'), /MutationNextTest\(\), ProcessStatePutBack/);
			assert.ok(path.dirname(runner) === path.join(root, SUITE), runner);
			asked.push(`${files.join()}${only ? `: ${only}` : ''}`);
			return answers.shift();
		};
		const { lines, value } = await saying(() => coverage.run(names.map(at), 0));
		assert.deepEqual(fs.readdirSync(path.join(root, SUITE)), [], 'the runner is gone');
		return {
			asked,
			lines,
			tests: value.tests.map((one) => `${one.file} ${one.test}: ${one.reached}`),
			loading: value.loading,
			once: [...value.once].map(([id, entered]) => `${id}: ${[...entered]}`),
			failing: [...coverage.failing].map(([file, tests]) => `${file}: ${[...tests]}`)
		};
	});

test('a process gives what each test, each file and the helpers entered', async () => {
	const answer = recorded(
		[
			['a', 'one'],
			['b', 'two']
		],
		{
			reached: {
				tests: new Map([
					[1, [4]],
					[2, [5, 4]]
				]),
				files: new Map([
					[below('b'), [6]],
					['support/helper.ahk', [7]]
				]),
				loading: [8],
				once: new Map([[4, new Set([5])]])
			}
		}
	);
	assert.deepEqual(await measured(['a', 'b'], [answer]), {
		asked: ['unit/a.ahk,unit/b.ahk'],
		lines: [],
		tests: [`${at('a')} one: 4`, `${at('b')} two: 5,4,6`],
		loading: [8, 7],
		once: ['4: 5'],
		failing: []
	});
});

test('the tests after one that ends the process run without it', async () => {
	const first = recorded(
		[
			['a', 'one'],
			['a', 'ends', 'unfinished'],
			['a', 'two', 'unfinished'],
			['a', 'three', 'unfinished']
		],
		{
			reached: {
				tests: new Map([
					[1, [4]],
					[2, [9]]
				]),
				once: new Map([[4, new Set([5])]])
			}
		}
	);
	const second = recorded(
		[
			['a', 'two'],
			['a', 'three']
		],
		{
			reached: { tests: new Map([[2, [5]]]), once: new Map([[4, new Set([6])]]) }
		}
	);
	assert.deepEqual(await measured(['a'], [first, second]), {
		asked: ['unit/a.ahk', 'unit/a.ahk: two,three'],
		lines: ['  windows: unit/a.ahk: « ends » is red under coverage: it ended the process'],
		tests: [`${at('a')} one: 4`, `${at('a')} two: `, `${at('a')} three: 5`],
		loading: [],
		once: ['4: 5,6'],
		failing: [`${at('a')}: ends`]
	});
	const cut = recorded([
		['a', 'ends', 'unfinished'],
		['a', 'last', 'unfinished']
	]);
	const { asked } = await measured(['a'], [cut, recorded([['a', 'last']])]);
	assert.deepEqual(asked, ['unit/a.ahk', 'unit/a.ahk: last']);
	const last = recorded([
		['a', 'one'],
		['a', 'ends', 'unfinished']
	]);
	assert.deepEqual((await measured(['a'], [last])).asked, ['unit/a.ahk'], 'none is left after it');
});

test('every red test of a file is named, its reason cut at 300 characters', async () => {
	const answer = recorded([
		['a', 'one', 'fail', 'x'.repeat(301)],
		['a', 'two', 'fail', 'gone']
	]);
	const { lines, failing } = await measured(['a'], [answer]);
	assert.deepEqual(failing, [`${at('a')}: one,two`]);
	assert.deepEqual(lines, [
		`  windows: unit/a.ahk: « one » is red under coverage: ${'x'.repeat(300)}`,
		'  windows: unit/a.ahk: « two » is red under coverage: gone'
	]);
});

test('files whose child scripts entered something are measured one by one', async () => {
	const one = (name, id) =>
		recorded([[name, `test ${name}`]], {
			outside: id ? [id, id] : [],
			reached: {
				tests: new Map([[1, [1]]]),
				loading: [id + 20],
				once: new Map([[id, new Set([3])]])
			}
		});
	const together = recorded(
		[
			['a', 'test a'],
			['b', 'test b']
		],
		{ outside: [7] }
	);
	assert.deepEqual(await measured(['a', 'b'], [together, one('a', 7), one('b', 0)]), {
		asked: ['unit/a.ahk,unit/b.ahk', 'unit/a.ahk', 'unit/b.ahk'],
		lines: [],
		tests: [`${at('a')} test a: 1,7`, `${at('b')} test b: 1`],
		loading: [27, 20],
		once: ['7: 3', '0: 3'],
		failing: []
	});
});

test('a file that ran nothing is said, or stops the lane when it did not load', async () => {
	const { lines, tests } = await measured(['a'], [recorded([])]);
	assert.deepEqual(lines, ['  windows: unit/a.ahk registers no test of its own']);
	assert.deepEqual(tests, []);
	const output = `a.ahk (3) : ==> Missing operand.${'y'.repeat(2000)}`;
	await assert.rejects(measured(['a'], [recorded([], { output })]), {
		message: `the coverage of unit/a.ahk ran nothing without any mutant:\n${'y'.repeat(2000)}`
	});
	const apart = await measured(['a', 'b'], [recorded([]), recorded([['a', 'one']]), recorded([])]);
	assert.deepEqual(apart.asked.slice(1), ['unit/a.ahk', 'unit/b.ahk']);
});

const TEXTS = { 'one.ahk': 'One() => 1\n', 'two.ahk': 'Two() => 2\n' };

/** Runs « measure » over some files, whose processes enter every function; gives their sizes. */
const filled = (count, look = () => {}) =>
	inFolder(async (root) => {
		const coverage = coverageIn(root);
		const names = Array.from({ length: count }, (_, index) => at(`t${index}`));
		const sizes = [];
		coverage.run = async (batch) => {
			sizes.push(batch.length);
			tellChildren(root);
			look(root);
			const tests = batch.map((file) => ({ file, test: file, ms: 1, reached: [1] }));
			return { tests, loading: [2], once: new Map() };
		};
		const sources = sourcesOf(TEXTS);
		const { lines } = await saying(() => coverage.measure(names, sources, ['one.ahk', 'two.ahk']));
		for (const [file, text] of Object.entries(TEXTS))
			assert.equal(fs.readFileSync(path.join(root, file), 'utf8'), text, 'the source is back');
		assert.ok(!fs.existsSync(childFile(root)));
		return { sizes, lines, coverage };
	});

test('twelve files share a process, over sources that report', async () => {
	const seen = [];
	const { sizes, lines, coverage } = await filled(13, (root) =>
		seen.push(fs.readFileSync(path.join(root, 'two.ahk'), 'utf8'))
	);
	assert.deepEqual([sizes, lines], [[12, 1], ['  windows: measuring what 13 test file(s) reach']]);
	assert.match(seen[0], /MutationReached\(2\)/);
	assert.deepEqual([...coverage.loading], [2]);
	assert.equal(coverage.tests.get(1).length, 13);
	assert.deepEqual((await filled(12)).sizes, [12]);
});

/** Measures one test file over what an earlier run kept; gives what it asked and concluded. */
async function kept(
	cache,
	{ source = TEXTS['one.ahk'], failing = [], hashes = new Map(), reached = [1] } = {}
) {
	const coverage = new Coverage({ suite: SUITE, cache, hashes, killStates: () => 'narrow' });
	const asked = [];
	coverage.fill = async (left, _sources, keep) => {
		asked.push(...left);
		for (const file of left) {
			coverage.failing.set(file, new Set(failing));
			keep(file, [{ file, test: 'one', ms: 1, reached }], [1]);
		}
	};
	const { lines } = await saying(() =>
		coverage.measure([at('a')], sourcesOf({ 'one.ahk': source }), ['one.ahk'])
	);
	return { asked, lines, loading: [...coverage.loading], red: coverage.red.lines().length };
}

test('a file with a red test is asked once, and its red test named each time', async () => {
	const cache = new Map();
	const first = await kept(cache, { failing: ['broken'] });
	const second = await kept(cache);
	const words = `  windows: ${at('a')}: « broken » fails without any mutant and judges nothing`;
	assert.deepEqual([first.asked, first.lines, first.red], [[at('a')], [words], 2]);
	assert.deepEqual([second.asked, second.lines, second.red], [[], [words], 2]);
});

test('the caches kept so far are read, whatever state named them', async () => {
	const cache = new Map();
	await kept(cache, { failing: ['broken'] });
	assert.ok(cache.has(`coverage:6:${at('a')}:narrow`), [...cache.keys()].join('\n'));
	const wide = new Map([...cache].map(([key, value]) => [key.replace(':narrow', ':wide'), value]));
	const hashes = new Map([[at('a'), 'wide']]);
	const over = await kept(new Map(wide), { hashes });
	assert.deepEqual([over.asked, over.lines.length], [[], 1], 'its red test is taken over too');
	const both = new Map([...cache, [`coverage:6:${at('a')}:wide`, [{ test: 'old', ms: 1 }]]]);
	assert.deepEqual((await kept(both, { hashes })).asked, [], 'never over what is newer');
	// An earlier tool kept no list of the red tests.
	wide.delete(`coverage:6:${at('a')}:wide:failing`);
	const part = await kept(wide, { hashes });
	assert.deepEqual(part.asked, []);
	assert.ok(![...wide.values()].includes(undefined), 'nothing is made up for what is missing');
});

test('a changed source nobody enters is measured by one file, for what loads', async () => {
	const cache = new Map();
	const text = 'One() => 1\nTwo() => 2\n';
	await kept(cache, { source: text, reached: [] });
	const changed = await kept(cache, { source: `; new\n${text}`, reached: [] });
	assert.deepEqual([changed.asked, changed.loading], [[at('a')], [1]]);
});

test('what an older state of a source loaded says nothing of the new one', async () => {
	const names = [at('a'), at('b')];
	const cache = new Map();
	const run = async (source, loads) => {
		const coverage = new Coverage({
			suite: SUITE,
			cache,
			hashes: new Map(),
			killStates: () => 'k'
		});
		coverage.fill = async (left, _sources, keep) => {
			for (const file of left) keep(file, [{ file, test: 'one', ms: 1, reached: [] }], loads);
		};
		await saying(() => coverage.measure(names, sourcesOf({ 'one.ahk': source }), ['one.ahk']));
		return [...coverage.loading];
	};
	assert.deepEqual(await run('One() => 1\nTwo() => 2\n', [2]), [2]);
	assert.deepEqual(
		await run('Two() => 2\nOne() => 1\n', [1]),
		[1],
		'the second file was not asked'
	);
});

test('two lists of tests that only read alike are not the same', () => {
	const of = (...names) => listDigest(names.map((name) => ({ test: name })));
	assert.notEqual(of('ab', 'c'), of('a', 'bc'));
	assert.equal(of('ab', 'c'), digest('ab\nc'));
});

const NOTES = `const env = (name) => unix(process.env['ERGOPTI_' + name]);
const log = env('MUTATION_REACHED');
fs.writeFileSync(given('--dump-plan'), 'g\\tunit/a.ahk\\tone\\n');
`;

/** Records one run that plays some lines. */
const record = (play, look = () => {}) =>
	withWine(NOTES + play, async (session, folder) => {
		const coverage = coverageIn(folder, { session });
		const runner = path.join(folder, SUITE, 'runner.ahk');
		const result = await coverage.record(0, runner, [below('a')], null);
		look(folder);
		assert.deepEqual(fs.readdirSync(session.root), [], 'its logs are gone');
		return result;
	});

test('a run and its child scripts are told of one log, read at the end', { skip }, async () => {
	const { results, reached, outside, output } = await record(
		`fs.writeFileSync(log, '1\\t4\\n');
		fs.writeFileSync(log + '.child.12', '9\\n');
		fs.writeFileSync(env('AHK_RESULTS_FILE'), 'ok 1 - one\\n');
		console.log(JSON.stringify([text('../mutation_told.ahk').includes(process.env.ERGOPTI_MUTATION_REACHED),
			path.dirname(path.dirname(log)) === path.join(process.cwd(), '..', 'session')]));`
	);
	assert.deepEqual(
		results.map(({ test: name, status }) => [name, status]),
		[['one', 'pass']]
	);
	assert.deepEqual([...reached.tests], [[1, [4]]]);
	assert.deepEqual([outside, JSON.parse(output)], [[9], [true, true]]);
});

test('a coverage process may take ten minutes', { skip }, () =>
	withClock(async (clock) => {
		const later = (ms, wait) => setTimeout(() => (clock.ms += ms), wait);
		later(600000, 300);
		const ends = await record(`setTimeout(() => fs.writeFileSync('ended', ''), 700);`, (folder) =>
			assert.ok(fs.existsSync(path.join(folder, SUITE, 'ended')), 'it ended by itself')
		);
		assert.equal(ends.results.length, 1);
		later(600001, 300);
		await record(`setTimeout(() => fs.writeFileSync('ended', ''), 5000);`, (folder) =>
			assert.ok(!fs.existsSync(path.join(folder, SUITE, 'ended')), 'it was ended')
		);
	})
);
