// tools/mutation/in-memory/judge.cjs

/**
 * ==============================================================================
 * MODULE: Verdicts of the In-Memory Judge
 * DESCRIPTION:
 * Gives each mutant of a source its verdict: with shared processes, first by the
 * likeliest cases, then by groups; or with processes of its own.
 *
 * FEATURES & RATIONALE:
 * 1. A kill needs a case red on the mutant and green on the original text. When
 *    the shared process cannot vouch for it (a hang, an end, an error outside the
 *    case, a red on the original), its test file decides in new processes.
 * 2. A survivor has met every case that executes its place. Trying them one
 *    mutant at a time would take days, so a group is applied at once, every case
 *    runs on it, and each mutant then meets alone the cases it turned red. A
 *    group that turns too many red is cut in two.
 * 3. In a group one mutant can hide another: a survivor means no case saw it
 *    there, which the reader of the equivalents must still explain.
 * ==============================================================================
 */

'use strict';

const { applyMutant } = require('../mutants.cjs');
const { parses } = require('../node-mutants.cjs');
const { runFresh } = require('./fresh.cjs');
const { Ranking } = require('./rank.cjs');

const GROUP_SIZE = 25;
/** Cases of a group asked for at once. */
const CHUNK = 6;
/** A group turning more cases red than this says little of each mutant. */
const MANY_RED = 30;
const MANY_SHARE = 0.12;
/** A run of its own is ended past this many times the time of the unchanged one. */
const FRESH_FACTOR = 8;
const FRESH_MIN_MS = 20000;

const fileOf = (id) => id.slice(0, id.indexOf('::'));
const overlap = (left, right) => left.start < right.end && right.start < left.end;

/** Runs job(item, worker) over the items, one at a time per worker. */
async function each(items, workers, job) {
	let next = 0;
	await Promise.all(
		workers.map(async (worker) => {
			while (next < items.length) await job(items[next++], worker);
		})
	);
}

class SharedJudge {
	/**
	 * @param {object} options
	 * @param {{root: string, file: string}} options.source
	 * @param {string} options.text The original text.
	 * @param {Map<string, {name: string, text: string, ms: number, ranges: number[][]}>} options.cases The green cases, by id.
	 * @param {object[]} options.workers Opened Worker objects (pool.cjs).
	 * @param {function(object, object): void} options.keep Told each mutant and its verdict.
	 * @param {number} options.first How many cases each mutant meets before the groups.
	 * @param {function(string): void} options.log
	 */
	constructor(options) {
		Object.assign(this, options);
		this.ranking = new Ranking(this.text, this.cases);
	}

	/** The cases that execute a mutant's place. */
	covering({ reach }) {
		return [...this.cases]
			.filter(([, { ranges }]) => ranges.some(([start, end]) => start <= reach && reach < end))
			.map(([id]) => id);
	}

	/** Whether a file of cases is red on the mutant and green without it, in new processes. */
	async confirmed(text, id) {
		const tests = [fileOf(id)];
		if (!(await runFresh(this.source, text, tests)).red) return false;
		return !(await runFresh(this.source, this.text, tests)).red;
	}

	/** The case that kills a mutant among these, or null. */
	async killer(mutant, ids, worker) {
		const text = applyMutant(this.text, mutant);
		let rest = ids;
		while (rest.length > 0) {
			const { red, sure } = await worker.ask({ text, ids: rest });
			if (red.length === 0) return null;
			const [id] = red;
			if (sure || (await this.confirmed(text, id))) return id;
			this.log(`line ${mutant.line}: not confirmed, ${id}`);
			rest = rest.slice(rest.indexOf(id) + 1);
		}
		return null;
	}

	settle(mutant, by) {
		if (by) this.ranking.record(mutant.line, by);
		this.keep(mutant, by ? { state: 'killed', by } : { state: 'survived' });
	}

	/** @param {object[]} mutants Those no kept verdict settles. */
	async judge(mutants) {
		const alive = [];
		await each(mutants, this.workers, async (mutant, worker) => {
			if (!parses(applyMutant(this.text, mutant))) return this.keep(mutant, { state: 'invalid' });
			const cover = this.covering(mutant);
			const likely = this.ranking.order(mutant.line, cover).slice(0, this.first);
			const by = await this.killer(mutant, likely, worker);
			if (by || likely.length === cover.length) this.settle(mutant, by);
			else alive.push({ mutant, cover });
		});
		this.log(
			`${mutants.length - alive.length} settled by the likeliest cases, ${alive.length} left`
		);
		for (const group of this.groups(alive)) await this.judgeGroup(group);
	}

	/** Mutants that do not touch each other, those few cases reach together. */
	groups(alive) {
		const groups = [];
		const sorted = [...alive].sort((left, right) => left.cover.length - right.cover.length);
		for (const entry of sorted) {
			const open = groups.find(
				(group) =>
					group.length < GROUP_SIZE && !group.some((other) => overlap(entry.mutant, other.mutant))
			);
			if (open) open.push(entry);
			else groups.push([entry]);
		}
		return groups;
	}

	/** The cases a text turns red among these, or null past `limit` of them. */
	async reds(text, ids, limit) {
		const red = new Set();
		const chunks = [];
		for (let at = 0; at < ids.length; at += CHUNK) chunks.push(ids.slice(at, at + CHUNK));
		await each(chunks, this.workers, async (chunk, worker) => {
			for (let rest = chunk; rest.length > 0 && red.size <= limit; ) {
				const answer = await worker.ask({ text, ids: rest, all: true });
				for (const id of answer.red) red.add(id);
				// The cases before the one it ended on answered nothing: each is asked again alone.
				rest = answer.ended ? rest.filter((id) => id !== answer.ended) : [];
			}
		});
		return red.size > limit ? null : red;
	}

	async judgeGroup(group) {
		const ids = [...new Set(group.flatMap(({ cover }) => cover))];
		const text = group
			.map(({ mutant }) => mutant)
			.sort((left, right) => right.start - left.start)
			.reduce(applyMutant, this.text);
		const limit = group.length > 1 ? Math.max(MANY_RED, ids.length * MANY_SHARE) : Infinity;
		const red = parses(text) ? await this.reds(text, ids, limit) : null;
		if (!red) {
			for (const half of [0, 1]) await this.judgeGroup(group.filter((_, at) => at % 2 === half));
			return;
		}
		await each(group, this.workers, async ({ mutant, cover }, worker) => {
			const mine = cover.filter((id) => red.has(id));
			this.settle(mutant, await this.killer(mutant, mine, worker));
		});
		this.log(`group of ${group.length}: ${red.size} of ${ids.length} cases red`);
	}
}

/**
 * Judges mutants with processes of their own.
 * @param {object} options source, text and keep as above; tests: the files run; workers: how many at once.
 * @param {object[]} mutants
 * @throws {Error} When the tests are red on the original text, or blind to a broken one.
 */
async function judgeFresh({ source, text, tests, keep, workers }, mutants) {
	if (mutants.length === 0) return;
	const started = Date.now();
	const base = await runFresh(source, text, tests);
	const limit = Math.max(FRESH_MIN_MS, (Date.now() - started) * FRESH_FACTOR);
	if (base.red) throw new Error(`${source.file}: red without a mutant (${base.by})`);
	const broken = `throw new Error('a mutant reaches the tests');\n${text}`;
	if (!(await runFresh(source, broken, tests)).red)
		throw new Error(`${source.file}: its tests do not read the text served`);
	await each(mutants, Array.from({ length: workers }), async (mutant) => {
		const mutated = applyMutant(text, mutant);
		if (!parses(mutated)) return keep(mutant, { state: 'invalid' });
		const { red, by } = await runFresh(source, mutated, tests, limit);
		keep(mutant, red ? { state: 'killed', by } : { state: 'survived' });
	});
}

module.exports = { SharedJudge, judgeFresh, each, fileOf };
