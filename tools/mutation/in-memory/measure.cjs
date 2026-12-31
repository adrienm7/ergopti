// tools/mutation/in-memory/measure.cjs

/**
 * ==============================================================================
 * MODULE: Measure of a Lot in Memory
 * DESCRIPTION:
 * Judges every mutant of the sources of a lot with its node:test files, and says
 * which are killed, listed as equivalent, or open.
 *
 * FEATURES & RATIONALE:
 * 1. For a lot whose one check is too slow to judge a mutant: the tests are run
 *    by case, not by check, and the sources are never written.
 * 2. Two ways, chosen per source by the lot. « memory »: shared processes, for a
 *    large page each case evaluates again. « fresh »: processes of its own, for a
 *    small source, and for one its tests evaluate once as they load.
 * 3. The replay draws kills at random and asks for each again in new processes:
 *    what the shared ones said is checked by the plain runner.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { applyMutant } = require('../mutants.cjs');
const { listNodeMutants } = require('../node-mutants.cjs');
const { runFresh } = require('./fresh.cjs');
const { SharedJudge, each, fileOf, judgeFresh } = require('./judge.cjs');
const { Worker, trace } = require('./pool.cjs');
const { Journal, Verdicts, digest, namesOf, readEquivalents } = require('./store.cjs');

const FIRST_CASES = 25;
const MODES = ['memory', 'fresh'];

/** Items drawn at random, all of them when there are fewer. */
function draw(items, count) {
	const left = [...items];
	const drawn = [];
	while (drawn.length < count && left.length > 0)
		drawn.push(...left.splice(Math.floor(Math.random() * left.length), 1));
	return drawn;
}

/** The test files of a source: those of the lot's folders and files its pattern names. */
function testsOf(root, places, pattern) {
	const wanted = new RegExp(pattern);
	const found = places.flatMap((place) =>
		fs.statSync(path.join(root, place)).isDirectory()
			? fs
					.readdirSync(path.join(root, place))
					.filter((name) => /\.[cm]?js$/.test(name))
					.sort()
					.map((name) => path.posix.join(place, name))
			: [place]
	);
	const tests = found.filter((test) => wanted.test(test));
	if (tests.length === 0) throw new Error(`no test file matches ${pattern}`);
	return tests;
}

/** One source of a lot, and everything its measure reads. */
class Subject {
	constructor(lot, { file, mode, tests }) {
		if (!MODES.includes(mode)) throw new Error(`${file}: the mode is ${MODES.join(' or ')}`);
		this.lot = lot;
		this.file = file;
		this.mode = mode;
		this.source = { root: lot.root, file: lot.expand(file) };
		this.text = fs.readFileSync(path.join(lot.root, this.source.file), 'utf8');
		this.tests = testsOf(lot.root, lot.tests.map(lot.expand), tests);
		this.texts = new Map(
			this.tests.map((test) => [test, fs.readFileSync(path.join(lot.root, test), 'utf8')])
		);
		this.stamps = new Map([...this.texts].map(([test, text]) => [test, digest(text)]));
		this.mutants = listNodeMutants(this.text);
		this.folder = path.join(lot.cache, this.source.file.replaceAll('/', '__'));
		const all = digest([...this.stamps].join());
		// A kill by a case rests on its file alone; any other verdict on every test.
		this.verdicts = new Verdicts(
			path.join(this.folder, 'verdicts.jsonl'),
			this.text,
			({ state, by }) =>
				(state === 'killed' && mode === 'memory' && this.stamps.get(fileOf(by))) || all
		);
	}

	open() {
		return this.mutants.filter((mutant) => !this.verdicts.of(mutant));
	}

	/** The cases of every test file and what each executes, traced when not kept. */
	async cases(workers, log) {
		const journal = new Journal(path.join(this.folder, 'trace.jsonl'));
		const about = (test) => `${this.verdicts.hash}:${this.stamps.get(test)}`;
		const kept = new Map(journal.rows().map((row) => [row.test, row]));
		const missing = this.tests.filter((test) => kept.get(test)?.about !== about(test));
		if (missing.length > 0) log(`tracing ${missing.length} test files`);
		await each(missing, Array.from({ length: workers }), async (test) => {
			const row = { test, about: about(test), cases: await trace(this.source, test) };
			journal.add([row]);
			kept.set(test, row);
		});
		const cases = new Map();
		for (const test of this.tests)
			for (const { traced, ms, red, ranges } of kept.get(test).cases) {
				if (red) throw new Error(`${traced}: red without a mutant (${red})`);
				const name = traced.slice(test.length + 2);
				cases.set(traced, { name, text: this.texts.get(test), ms, ranges });
			}
		return cases;
	}

	async judge({ workers, first = FIRST_CASES, sample = Infinity, log }) {
		const open = draw(this.open(), sample);
		if (open.length === 0) return;
		log(`${this.file}: ${open.length} mutants to judge`);
		const { source, text, tests } = this;
		const keep = (mutant, verdict) => this.verdicts.keep(mutant, verdict);
		if (this.mode === 'fresh') return judgeFresh({ source, text, tests, keep, workers }, open);
		const cases = await this.cases(workers, log);
		const shared = Array.from(
			{ length: workers },
			() => new Worker({ ...source, tests }, (id) => cases.get(id).ms)
		);
		await Promise.all(shared.map((worker) => worker.open()));
		try {
			await new SharedJudge({ source, text, cases, workers: shared, keep, first, log }).judge(open);
		} finally {
			for (const worker of shared) worker.close();
		}
	}

	/** The counts of the source, and the rows that keep it from being done. */
	summary(equivalents) {
		const names = namesOf(this.file, this.mutants);
		const counts = { killed: 0, equivalent: 0, open: 0, unjudged: 0 };
		const wrong = [];
		this.mutants.forEach((mutant, index) => {
			const { state } = this.verdicts.of(mutant) || { state: 'unjudged' };
			const listed = equivalents.has(names[index]);
			// A mutant that does not load is no mutant of the program.
			if (state === 'invalid') return;
			if (listed && state === 'killed') wrong.push(`listed as equivalent, killed: ${names[index]}`);
			if (listed && state === 'survived') counts.equivalent += 1;
			else counts[state === 'survived' ? 'open' : state] += 1;
			if (!listed && state === 'survived') wrong.push(`open: ${names[index]}`);
		});
		const known = new Set(names);
		for (const name of equivalents.keys())
			if (name.startsWith(`${this.file}\t`) && !known.has(name))
				wrong.push(`listed as equivalent, no such mutant: ${name}`);
		return { file: this.file, mutants: this.mutants.length, ...counts, wrong };
	}

	/** Kills drawn at random, each asked for again in new processes. */
	async replay(count, workers) {
		const killed = this.mutants
			.map((mutant) => ({ mutant, verdict: this.verdicts.of(mutant) }))
			.filter(({ verdict }) => verdict?.state === 'killed');
		const drawn = draw(killed, count);
		const refuted = [];
		await each(drawn, Array.from({ length: workers }), async ({ mutant, verdict }) => {
			const tests = this.mode === 'memory' ? [fileOf(verdict.by)] : this.tests;
			const { red } = await runFresh(this.source, applyMutant(this.text, mutant), tests);
			if (!red) refuted.push(`line ${mutant.line}: ${mutant.original} -> ${mutant.replacement}`);
		});
		return { file: this.file, replayed: drawn.length, refuted };
	}
}

/**
 * Measures a lot.
 * @param {object} lot root, cache, expand (a path template to a repository path), tests, sources, equivalents (the text of its TSV).
 * @param {object} options workers; only: part of a source's path; again: forget the kept verdicts; report: judge nothing; sample: mutants judged, drawn at random; replay: kills to ask for again; first: cases tried before the groups; log.
 * @returns {Promise<{summaries: object[], replays: object[]}>}
 */
async function measure(lot, options) {
	const equivalents = readEquivalents(lot.equivalents);
	const summaries = [];
	const replays = [];
	const chosen = lot.sources.filter(({ file }) => file.includes(options.only || ''));
	// No source at all would read as every source done.
	if (chosen.length === 0)
		throw new Error(
			options.only ? `no source of the lot is named ${options.only}` : 'the lot names no source'
		);
	for (const entry of chosen) {
		const place = path.join(lot.cache, lot.expand(entry.file).replaceAll('/', '__'));
		if (options.again) fs.rmSync(place, { recursive: true, force: true });
		const subject = new Subject(lot, entry);
		if (!options.report) await subject.judge(options);
		summaries.push(subject.summary(equivalents));
		if (options.replay) replays.push(await subject.replay(options.replay, options.workers));
	}
	return { summaries, replays };
}

module.exports = { measure };
