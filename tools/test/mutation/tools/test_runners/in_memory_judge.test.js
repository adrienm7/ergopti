// tools/test/mutation/tools/test_runners/in_memory_judge.test.js

/**
 * ==============================================================================
 * MODULE: The Judge Of The In-Memory Mutation Measure
 * DESCRIPTION:
 * Whose word makes a mutant killed: a case sure of itself, or a run in new
 * processes; and that no case is left out between the likeliest and the groups.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const { applyMutant } = require('../../../../mutation/mutants.cjs');
const { parses } = require('../../../../mutation/node-mutants.cjs');

const TEXT = '0123456789'.repeat(10);
/** A mutant that turns one digit of the text into a letter. */
const mutant = (at, letter = 'a') => ({
	start: at,
	end: at + 1,
	reach: at,
	line: at,
	original: TEXT[at],
	replacement: letter
});
const everywhere = [[0, TEXT.length]];

/**
 * Judges mutants with workers that answer from a rule.
 * @param {object} options
 * @param {function(string, string): boolean} options.reds Whether a case is red on a text.
 * @param {function(string): boolean} [options.sure] Whether the red of a case is sure.
 * @param {function(string, string[]): boolean} [options.fresh] What new processes say.
 * @param {string[]} [options.hangs] The cases that end their process.
 */
async function judged(
	mutants,
	ids,
	{
		reds,
		sure = () => true,
		fresh = () => true,
		hangs = [],
		first = 25,
		ranges = {},
		loads = () => true,
		count = 1
	}
) {
	const asked = [];
	const kept = new Map();
	const logged = [];
	const freshly = [];
	const { SharedJudge } = load(tool('mutation', 'in-memory', 'judge.cjs'), {
		fakes: {
			'../mutants.cjs': { applyMutant },
			'../node-mutants.cjs': { parses: loads },
			'./fresh.cjs': {
				runFresh: async (_, text, tests) => (
					freshly.push([text, tests]),
					{ red: fresh(text, tests) }
				)
			},
			'./rank.cjs': {
				Ranking: class {
					order = (_, list) => [...list];
					record = (line, id) => asked.push(['record', line, id]);
				}
			}
		}
	}).exports;
	const worker = {
		async ask({ text, ids: list, all = false }) {
			asked.push([all ? 'survey' : 'judge', list, text]);
			const red = [];
			for (const id of list) {
				if (hangs.includes(id) && reds(text, id))
					return { red: all ? [...red.slice(0, 0), id] : [id], sure: false, ended: id };
				if (!reds(text, id)) continue;
				if (!all) return { red: [id], sure: sure(id), ended: null };
				red.push(id);
			}
			return { red, sure: true, ended: null };
		}
	};
	const cases = new Map(
		ids.map((id) => [id, { name: id, text: '', ms: 1, ranges: ranges[id] ?? everywhere }])
	);
	const judge = new SharedJudge({
		...{ source: 'the source', text: TEXT, cases, first },
		workers: Array(count).fill(worker),
		keep: (one, verdict) => kept.set(one, verdict),
		log: (line) => logged.push(line)
	});
	await judge.judge(mutants);
	return { verdicts: mutants.map((one) => kept.get(one)), asked, logged, freshly };
}
const surveys = ({ asked }) => asked.filter(([kind]) => kind === 'survey');

test('a red case that is sure kills, a mutant all are green on survives', async () => {
	const one = mutant(5);
	const two = mutant(6);
	const { verdicts, asked, freshly, logged } = await judged([one, two], ['t::a', 't::b'], {
		reds: (text, id) => id === 't::b' && text[5] === 'a'
	});
	assert.deepEqual(verdicts, [{ state: 'killed', by: 't::b' }, { state: 'survived' }]);
	assert.deepEqual(asked[0], ['judge', ['t::a', 't::b'], applyMutant(TEXT, one)]);
	assert.deepEqual(
		asked.filter(([kind]) => kind === 'record'),
		[['record', 5, 't::b']]
	);
	assert.deepEqual([freshly, logged], [[], ['2 settled by the likeliest cases, 0 left']]);
});

test('a text that does not load is no mutant', async () => {
	const { verdicts, asked } = await judged([mutant(5)], ['t::a'], {
		reds: () => true,
		loads: () => false
	});
	assert.deepEqual([verdicts, asked], [[{ state: 'invalid' }], []]);
});

test('only the cases that execute the place are asked', async () => {
	const ranges = {
		't::a': [[0, 5]],
		't::b': [[5, 6]],
		't::c': [[6, 9]],
		't::d': [
			[0, 1],
			[4, 7]
		],
		't::e': []
	};
	const { asked } = await judged([mutant(5)], Object.keys(ranges), { reds: () => false, ranges });
	assert.deepEqual(
		asked.map(([, ids]) => ids),
		[['t::b', 't::d']]
	);
	const nowhere = await judged([mutant(50)], ['t::a'], { reds: () => true, ranges });
	assert.deepEqual([nowhere.verdicts, nowhere.asked], [[{ state: 'survived' }], []]);
});

test('an unsure red is asked of new processes, on the mutant then without it', async () => {
	const one = mutant(5);
	const options = { reds: (text) => text !== TEXT, sure: () => false };
	const yes = await judged([one], ['t.js::a::b'], { ...options, fresh: (text) => text !== TEXT });
	assert.deepEqual(yes.verdicts, [{ state: 'killed', by: 't.js::a::b' }]);
	assert.deepEqual(yes.freshly, [
		[applyMutant(TEXT, one), ['t.js']],
		[TEXT, ['t.js']]
	]);
	const green = await judged([one], ['t::a', 't::b'], { ...options, fresh: () => false });
	assert.deepEqual(green.verdicts, [{ state: 'survived' }]);
	assert.equal(green.freshly.length, 2, 'green on the mutant: the text without it is not asked');
	assert.deepEqual(green.logged.slice(0, 2), [
		'line 5: not confirmed, t::a',
		'line 5: not confirmed, t::b'
	]);
	assert.deepEqual(
		green.asked.map(([, ids]) => ids),
		[['t::a', 't::b'], ['t::b']],
		'the cases after it are still asked'
	);
	const always = await judged([one], ['t::a'], { ...options, fresh: () => true });
	assert.deepEqual(always.verdicts, [{ state: 'survived' }], 'red without the mutant too');
});

test('past the likeliest cases, mutants are asked together, then each alone', async () => {
	const ids = Array.from({ length: 14 }, (_, at) => `t::${at}`);
	const mutants = [mutant(5), mutant(20), mutant(40)];
	const reds = (text, id) =>
		(text[5] === 'a' && id === 't::13') || (text[20] === 'a' && id === 't::7');
	const world = await judged(mutants, ids, { reds, first: 2 });
	assert.deepEqual(world.verdicts, [
		{ state: 'killed', by: 't::13' },
		{ state: 'killed', by: 't::7' },
		{ state: 'survived' }
	]);
	const all = [40, 20, 5].reduce((text, at) => applyMutant(text, mutant(at)), TEXT);
	assert.deepEqual(
		surveys(world),
		[ids.slice(0, 6), ids.slice(6, 12), ids.slice(12)].map((list) => ['survey', list, all])
	);
	const last = world.asked.filter(([kind]) => kind === 'judge').slice(3);
	assert.deepEqual(
		last.map(([, list]) => list),
		[
			['t::7', 't::13'],
			['t::7', 't::13'],
			['t::7', 't::13']
		],
		'the red cases alone'
	);
	assert.deepEqual(world.logged, [
		'0 settled by the likeliest cases, 3 left',
		'group of 3: 2 of 14 cases red'
	]);
});

test('a chunk of one case is asked too, and longer changes stay at their place', async () => {
	const ids = Array.from({ length: 7 }, (_, at) => `t::${at}`);
	const mutants = [mutant(5, 'abc'), mutant(20, 'de')];
	const both = `${TEXT.slice(0, 5)}abc${TEXT.slice(6, 20)}de${TEXT.slice(21)}`;
	const world = await judged(mutants, ids, {
		reds: (text, id) => text.includes('de') && id === 't::6',
		first: 1
	});
	assert.deepEqual(world.verdicts, [{ state: 'survived' }, { state: 'killed', by: 't::6' }]);
	assert.ok(surveys(world).every(([, , text]) => text === both));
	assert.ok(!surveys(world).some(([, list]) => list.length === 0), 'no empty chunk is asked');
});

test('mutants that touch each other are never asked together', async () => {
	const ids = ['t::a', 't::b'];
	const wide = { ...mutant(5), end: 8, original: TEXT.slice(5, 8) };
	const world = await judged([wide, mutant(7), mutant(8), mutant(4)], ids, {
		reds: () => false,
		first: 1
	});
	const texts = [...new Set(surveys(world).map(([, , text]) => text))];
	assert.equal(texts.length, 2);

	assert.ok(
		texts.some((text) => text.startsWith('0123aa')) &&
			texts.some((text) => text === applyMutant(TEXT, mutant(7)))
	);
});

test('a group holds twenty-five mutants, those few cases reach first', async () => {
	const mutants = Array.from({ length: 27 }, (_, at) => mutant(at * 2));
	const ranges = { 't::a': everywhere, 't::b': everywhere, 't::c': [[0, 40]] };
	const world = await judged(mutants, Object.keys(ranges), { reds: () => false, first: 1, ranges });
	assert.deepEqual(world.logged.slice(1), [
		'group of 25: 0 of 3 cases red',
		'group of 2: 0 of 3 cases red'
	]);
	const [first] = surveys(world);
	assert.equal(first[2][52], 'a', 'one reached by two cases is in the first group');
});

test('a group that turns too many cases red is halved', async () => {
	const ids = Array.from({ length: 40 }, (_, at) => `t::${at}`);
	const mutants = [mutant(0), mutant(2), mutant(4)];
	const reds = (text, id) => text[2] === 'a' && Number(id.slice(3)) >= 5;
	const world = await judged(mutants, ids, { reds, first: 1 });
	assert.deepEqual(
		world.verdicts.map(({ state }) => state),
		['survived', 'killed', 'survived']
	);
	const groups = world.logged.filter((line) => line.startsWith('group'));
	assert.deepEqual(
		groups,
		['group of 2: 0 of 40 cases red', 'group of 1: 35 of 40 cases red'],
		'one alone has no limit'
	);
	const few = await judged(mutants, ids, {
		reds: (text, id) => text[2] === 'a' && Number(id.slice(3)) >= 10,
		first: 1
	});
	assert.equal(few.logged[1], 'group of 3: 30 of 40 cases red');
	const past = (text, id) => text[2] === 'a' && Number(id.slice(3)) >= 9;
	const over = await judged(mutants, ids, { reds: past, first: 1 });
	assert.equal(over.logged[1], 'group of 2: 0 of 40 cases red', 'thirty-one are too many');
	const pair = await judged(mutants.slice(1), ids, { reds, first: 1 });
	assert.deepEqual(pair.logged.slice(1), [
		'group of 1: 35 of 40 cases red',
		'group of 1: 0 of 40 cases red'
	]);
	const last = (text, id) => {
		const at = Number(id.slice(3));
		return text[2] === 'a' && ((at >= 5 && at < 35) || at === 39);
	};
	const late = await judged(mutants, ids, { reds: last, first: 1 });
	assert.equal(late.logged[1], 'group of 2: 0 of 40 cases red', 'the rest is still asked at 30');
	const many = Array.from({ length: 300 }, (_, at) => `t::${at}`);
	const share = await judged(mutants, many, {
		reds: (text, id) => text[2] === 'a' && Number(id.slice(3)) >= 264,
		first: 1
	});
	assert.equal(share.logged[1], 'group of 3: 36 of 300 cases red');
	const more = await judged(mutants, many, {
		reds: (text, id) => text[2] === 'a' && Number(id.slice(3)) >= 263,
		first: 1
	});
	assert.equal(more.logged[1], 'group of 2: 0 of 300 cases red');
});

test('a group whose text does not load is halved until it does', async () => {
	const mutants = [mutant(0), mutant(2)];
	const world = await judged(mutants, ['t::a', 't::b'], {
		reds: () => false,
		first: 1,
		loads: (text) => !(text[0] === 'a' && text[2] === 'a')
	});
	assert.deepEqual(world.verdicts, [{ state: 'survived' }, { state: 'survived' }]);
	assert.deepEqual(world.logged.slice(1), [
		'group of 1: 0 of 2 cases red',
		'group of 1: 0 of 2 cases red'
	]);
});

test('the cases a hang left unanswered are asked again without it', async () => {
	const ids = Array.from({ length: 6 }, (_, at) => `t::${at}`);
	const reds = (text, id) => text[5] === 'a' && (id === 't::3' || id === 't::1');
	const world = await judged([mutant(5)], ids, { reds, hangs: ['t::3'], first: 1 });
	assert.deepEqual(
		surveys(world).map(([, list]) => list),
		[ids, ids.filter((id) => id !== 't::3')]
	);
	assert.deepEqual(world.verdicts, [{ state: 'killed', by: 't::1' }]);
	assert.equal(world.logged[1], 'group of 1: 2 of 6 cases red');
});

/** Judges mutants in new processes only. */
async function freshly(mutants, runs, { now } = {}) {
	const asked = [];
	const kept = [];
	const { judgeFresh } = load(tool('mutation', 'in-memory', 'judge.cjs'), {
		globals: now && { Date: { now } },
		fakes: {
			'../node-mutants.cjs': { parses: (text) => !text.includes('!') && parses('1') },
			'./fresh.cjs': { runFresh: async (...given) => (asked.push(given), runs(given[1])) }
		}
	}).exports;
	const answer = judgeFresh(
		{
			source: { file: 'a.js' },
			text: TEXT,
			tests: ['t'],
			keep: (_, verdict) => kept.push(verdict),
			workers: 1
		},
		mutants
	);
	return answer.then(
		() => ({ asked, kept }),
		(error) => ({ asked, kept, error: error.message })
	);
}
const BROKEN = `throw new Error('a mutant reaches the tests');\n${TEXT}`;

test('new processes are proved on the text and on a broken one before they judge', async () => {
	const runs = (text) =>
		text === TEXT
			? { red: false }
			: text === BROKEN || text[5] === 'a'
				? { red: true, by: 'x' }
				: { red: false };
	const { asked, kept } = await freshly([mutant(5), mutant(6), mutant(7, '!')], runs);
	assert.deepEqual(kept, [
		{ state: 'killed', by: 'x' },
		{ state: 'survived' },
		{ state: 'invalid' }
	]);
	assert.deepEqual(
		asked.slice(0, 2).map(([, text]) => text),
		[TEXT, BROKEN]
	);
	assert.deepEqual(asked[2].slice(2), [['t'], 20000], 'twenty seconds at least');
	assert.equal(asked.length, 4);
	assert.deepEqual(await freshly([], runs), { asked: [], kept: [] });
	assert.equal(
		(await freshly([mutant(5)], () => ({ red: true, by: 'x' }))).error,
		'a.js: red without a mutant (x)'
	);
	assert.equal(
		(await freshly([mutant(5)], () => ({ red: false }))).error,
		'a.js: its tests do not read the text served'
	);
});

test('a run may last eight times the unchanged one', async () => {
	let time = 0;
	const { asked } = await freshly([mutant(6)], (text) => ({ red: text === BROKEN }), {
		now: () => (time += 5000)
	});
	assert.equal(asked[2][3], 40000);
});
