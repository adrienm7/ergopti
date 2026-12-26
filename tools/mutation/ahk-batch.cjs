// tools/mutation/ahk-batch.cjs

/**
 * ==============================================================================
 * MODULE: Batch Judge
 * DESCRIPTION:
 * Judges the woven mutants of one script in one AutoHotkey process: for each
 * one it switches the mutant on and runs the tests that can see it.
 *
 * FEATURES & RATIONALE:
 * 1. A kill is believed only when the same test fails with the mutant, passes
 *    at once without it and fails again with it: what an earlier mutant left in
 *    memory cannot make that pattern.
 * 2. A test that stays red without the mutant shows damaged memory: the process
 *    ends there and the mutants left get another one.
 * 3. A mutant no test kills here keeps a doubt, since a value remembered from
 *    before can hide it. The lane gives it a process of its own.
 * 4. The script tries each test without any mutant before it asks it the first time, and names it
 *    first, as it names each slow test it asks. The patience of the judge covers one
 *    test and not all of them, and one that never ends is left out by its name.
 * 5. A test that fails there without any mutant is left out of the next batches
 *    of that source (ahk-fitness.cjs), and a mutant only meets the tests that
 *    evaluate its place (ahk-judge.cjs). Every script notes all the places of its
 *    source, whichever mutants it holds, so the next processes need no other try.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const wine = require('../test/lib/wine-host.cjs');
const { childFile, childInclude, forgetChildren, tellChildren } = require('./ahk-child.cjs');
const { composeBatches } = require('./ahk-compose.cjs');
const { ANY, Fitness } = require('./ahk-fitness.cjs');
const { judging } = require('./ahk-judge.cjs');
const { runScript } = require('./ahk-process.cjs');
const { placeFinder, weave } = require('./ahk-weave.cjs');
const { KillOrder } = require('./kill-order.cjs');
const { listMutants } = require('./mutants.cjs');

// A mutant silent for this long, beyond its tests' own time, seems to run for ever.
// It is only set aside: its own process, far more patient, gives the verdict.
const SILENCE_MS = 5000;
const PATIENCE = 3;
const LOADING_MS = 120000;
// The runs of a test before it judges its first mutant.
const TRIES = 2;
// The runs of a test that kills a mutant.
const PROOFS = 4;
// A test below the first time runs before the others, however near these are, and
// one beyond the second runs after them, whatever it killed.
const QUICK_MS = 100;
const LONG_MS = 3000;
// The test time a mutant may take in the first round.
const BATCH_TEST_MS = 2000;
const QUOTED_OUTPUT = 300;

/**
 * Judges some mutants in one process.
 * @param {object} session Open wine-host session.
 * @param {object} desktop One of its desktops.
 * @param {{runner: string, told: string, budget: number}} scripts Absolute paths of a
 *   judging runner and of the file its child scripts read (ahk-child.cjs), and the time
 *   each mutant may take there in milliseconds, 0 without a limit.
 * @param {{file: string, test: string, ms: number, tries?: number}[]} tests Every test the
 *   batch needs; file is below tests/, and tries is how often it runs without any mutant.
 * @param {{number: number, place: number, tests: number[]}[]} mutants Their switch
 *   numbers, their places, and the indexes of their tests in the order to run them.
 * @param {(index: number, reached: string) => void} learn Told at once each test that can
 *   judge, with the places it evaluates (ahk-fitness.cjs): it outlives a run that is stopped.
 * @returns {Promise<{states: Map<number, string>, killers: Map<number, {index: number, by: string}>, capped: Map<number, {left: number, tried: number}>, stopped: number|null, trying: number|null, running: number|null, suspect: number|null, tried: Map<number, string>, unusable: Map<number, {kind: string, why: string, early: boolean}>, places: number[]|null, refusedLine: number|null, output: string}>}
 *   states holds the settled mutants, killers which test killed one and whether the test itself
 *   failed or the runner found what it left, capped how many tests the time of one
 *   left out and the milliseconds it spent on tries; stopped is the one the process ended on;
 *   trying is the index of the test it ended on without any mutant, running that of
 *   the slow one it ended on with one, suspect that of a test this process had not tried
 *   and that failed without its mutant; tried are those that can judge; unusable gives,
 *   by index, the failed run and the message of each test that fails there without
 *   any mutant, and whether it did before any mutant ran; places is what a probe tells, null when it is unknown.
 */
async function judgeBatch(session, desktop, { runner, told, budget }, tests, mutants, learn) {
	const dir = fs.mkdtempSync(path.join(session.root, 'batch-'));
	const at = (name) => path.join(dir, name);
	// The suite's own key of a test file (_TestFileKey).
	const key = (file) => file.toLowerCase();
	fs.writeFileSync(
		at('tests.txt'),
		tests
			.map(
				({ file, test, ms, tries = TRIES }) => `${tries}\t${paceOf(ms)}\t${key(file)}\t${test}\n`
			)
			.join('')
	);
	fs.writeFileSync(
		at('plan.txt'),
		mutants
			.map(
				(mutant) => `${mutant.number}\t${mutant.place}\t${mutant.tests.map((index) => index + 1)}\n`
			)
			.join('')
	);
	let size = -1;
	let progress = Date.now();
	let limit = LOADING_MS;
	const read = () =>
		fs.existsSync(at('steps.txt')) ? fs.readFileSync(at('steps.txt'), 'utf8') : '';
	let learned = 0;
	const steps = () => {
		const result = readSteps(read());
		for (const [index, reached] of [...result.tried].slice(learned)) learn(index, reached);
		learned = result.tried.size;
		return result;
	};
	const { output } = await runScript(session, desktop, runner, {
		dir,
		env: {
			ERGOPTI_MUTATION_TESTS: wine.windowsPath(at('tests.txt')),
			ERGOPTI_MUTATION_PLAN: wine.windowsPath(at('plan.txt')),
			ERGOPTI_MUTATION_STEPS: wine.windowsPath(at('steps.txt')),
			ERGOPTI_MUTATION_TOLD: wine.windowsPath(told),
			ERGOPTI_MUTATION_BUDGET: String(budget),
			ERGOPTI_AHK_RESULTS_FILE: wine.windowsPath(at('results.tap'))
		},
		stop: () => {
			const now = fs.existsSync(at('steps.txt')) ? fs.statSync(at('steps.txt')).size : 0;
			if (now !== size) {
				[size, progress] = [now, Date.now()];
				limit = limitAfter(steps(), tests);
			}
			return Date.now() - progress > limit ? 'silence' : null;
		}
	});
	const result = steps();
	fs.rmSync(dir, { recursive: true, force: true });
	return { ...result, refusedLine: refusedLine(output), output };
}

/** The pace of a test: 1 for the quick ones, 3 for the long ones. */
function paceOf(ms) {
	if (ms <= QUICK_MS) return 1;
	return ms <= LONG_MS ? 2 : 3;
}

/**
 * How long the script may stay silent after the steps it wrote: while it loads,
 * tries one test, runs a slow one against a mutant, or runs all the quick ones.
 */
function limitAfter({ ready, trying, running }, tests) {
	if (trying !== null) return LOADING_MS + TRIES * PATIENCE * tests[trying].ms;
	if (!ready) return LOADING_MS;
	const quick = tests.reduce((total, { ms }) => total + (ms <= QUICK_MS ? ms : 0), 0);
	return SILENCE_MS + PATIENCE * PROOFS * (running === null ? quick : tests[running].ms);
}

/** Reads the lines a judging runner wrote. */
function readSteps(steps) {
	const states = new Map();
	const capped = new Map();
	const unusable = new Map();
	const killers = new Map();
	let stopped = null;
	let trying = null;
	let running = null;
	let suspect = null;
	const tried = new Map();
	let places = null;
	const ready = /^ready$/m.test(steps);
	const absent = steps.startsWith('absent');
	// The script may still be writing the last line.
	for (const line of steps.split('\n').slice(0, -1).filter(Boolean)) {
		const [number, state, kind, why] = line.split('\t');
		if (!state) continue;
		[trying, running] = [null, null];
		if (number === 'trying') trying = Number(state) - 1;
		else if (number === 'tried') tried.set(Number(state) - 1, kind);
		else if (number === 'suspect') [suspect, stopped] = [Number(state) - 1, null];
		else if (number === 'unusable')
			unusable.set(Number(state) - 1, { kind, why, early: states.size === 0 });
		else if (number === 'slots') places = state === 'unknown' ? null : state.split(',').map(Number);
		else if (state === 'started') stopped = Number(number);
		else if (state === 'running') running = Number(kind) - 1;
		else if (['killed', 'survived', 'capped'].includes(state)) {
			if (state === 'capped')
				capped.set(Number(number), { left: Number(kind), tried: Number(why) });
			if (state === 'killed') killers.set(Number(number), { index: Number(kind) - 1, by: why });
			states.set(Number(number), state);
			stopped = null;
		}
	}
	const ended = { stopped, trying, running, suspect };
	return { states, capped, killers, ...ended, ready, absent, unusable, tried, places };
}

/** The line AutoHotkey refused to load the script for, or null. */
function refusedLine(output) {
	const refusal = /\((\d+)\) : ==> /.exec(output);
	return refusal ? Number(refusal[1]) : null;
}

/** Judges the mutants of a lane, many in each process. */
class BatchJudge {
	/** @param {object} parts session, roots, tree, suite, runner, reaching and each of the lane. */
	constructor(parts) {
		Object.assign(this, parts);
		this.order = new KillOrder();
		// The mutants every usable test entering their code let live.
		this.met = new Set();
		this.fitness = new Fitness(this.cache, { get: (file) => this.killStates(file) });
		// The place of each woven mutant in its source.
		this.places = new Map();
		// Of each source, where its mutants are and which places every script notes.
		this.sites = new Map();
	}

	/** The places of a source that hold a mutant, and how to find the one of a mutant. */
	site({ file, source }) {
		if (!this.sites.has(file)) {
			const at = placeFinder(source);
			const every = listMutants(source, path.extname(file).slice(1)).map(at);
			this.sites.set(file, { at, noted: new Set(every.filter((place) => place !== undefined)) });
		}
		return this.sites.get(file);
	}

	/** Whether a test may kill a mutant, by the places it is known to evaluate. */
	mayKill(mutant, test) {
		return this.fitness.mayKill(mutant, test, this.site(mutant).at(mutant));
	}

	/** The tests a batch may give a mutant, in their order. */
	asked(mutant) {
		return this.sorted(mutant).filter((test) => this.mayKill(mutant, test));
	}

	/**
	 * Judges most of some mutants: first with their likeliest tests, then, those
	 * still alive, with every test that enters their code.
	 * @param {{mutant: object}[]} jobs The mutants.
	 * @param {(job: object, state: string, left: number, killer: [string, string]) => void} record Told « killed »,
	 *   « survived », or « capped » with the number of tests its time left out, and the file
	 *   of the test that killed it with its state; a
	 *   mutant it is told nothing of needs its own process.
	 * @param {number|null} deadline Epoch milliseconds after which no batch starts.
	 */
	async settle(jobs, record, deadline) {
		const every = (mutant) => this.asked(mutant);
		const likeliest = (mutant) => this.likeliest(mutant, this.asked(mutant));
		const alive = [];
		const first = (job, state, _capped, killer) =>
			state !== 'killed' && !this.met.has(job.mutant)
				? alive.push(job)
				: record(job, state, undefined, killer);
		await this.round(jobs, likeliest, first, deadline);
		// A mutant that spent its time trying tests is judged again after the others: they are tried now.
		const again = [];
		const last = (job, state, capped, killer) => record(job, state, capped?.left, killer);
		const second = (job, state, capped, killer) =>
			capped?.tried > 0 ? again.push(job) : last(job, state, capped, killer);
		await this.round(alive, every, second, deadline);
		await this.round(again, every, last, deadline);
		await this.probeAll([...this.met]);
	}

	/** Judges some mutants once, with the tests chosen for each. */
	async round(jobs, choose, record, deadline) {
		const files = new Map();
		for (const job of jobs)
			if (this.reaching(job.mutant)[0].length > 0)
				files.set(job.mutant.file, [...(files.get(job.mutant.file) || []), job]);
		const batches = [...files.values()].flatMap((list) => {
			const [{ mutant: any }] = list;
			return composeBatches(
				list,
				({ mutant }) => choose(mutant),
				(test) => this.price(any, test),
				this.budget || Infinity
			);
		});
		await this.each(batches, async (batch, worker) => {
			const left = [batch];
			while (left.length > 0 && !(deadline && Date.now() > deadline))
				left.unshift(...(await this.settleOnce(worker, left.shift(), choose, record)));
		});
	}

	/** What a test costs a process of a source: its tries once, and its run for each mutant it can kill. */
	price(mutant, test) {
		const tries = this.fitness.tries(mutant, test, TRIES);
		// Nobody knows yet which mutants an unknown one can kill.
		return { trial: tries * test.ms, run: tries === TRIES ? 0 : test.ms };
	}

	/** The usable tests entering a mutant's function: the quick ones, the nearest first, then the others, the cheapest first. */
	sorted(mutant) {
		const usable = this.fitness.usable(mutant, this.reaching(mutant)[0]);
		const sorted = this.order.sort(mutant.file, usable, (test) => test);
		const quick = sorted.filter(({ ms }) => ms <= QUICK_MS);
		const others = sorted.filter(({ ms }) => ms > QUICK_MS);
		return [...quick, ...others.sort((left, right) => left.ms - right.ms)];
	}

	/** Runs, once and in a fresh process, each « once » test some mutant still doubts. */
	async probeAll(mutants) {
		const wanted = new Map();
		for (const mutant of mutants)
			for (const test of this.fitness.unprobed(mutant, this.reaching(mutant)[0]))
				wanted.set(this.fitness.key(mutant, test), [mutant, test]);
		await this.each([...wanted.values()], async ([mutant, test], worker) =>
			this.fitness.probed(mutant, test, await this.probe(worker, mutant, test))
		);
	}

	/** The places of a source one test evaluates in a process of its own, or null. */
	async probe(worker, { file, source, paths }, test) {
		const every = listMutants(source, path.extname(file).slice(1));
		const { text } = weave(source, every, childInclude(this.roots[worker]), true);
		const listed = [{ ...this.listed(test), tries: 1 }];
		const { places } = await this.launch(worker, { file, source, paths }, text, listed, []);
		return places;
	}

	/** The tests that can still kill a mutant the batches let live. */
	doubts(mutant) {
		return this.fitness.doubts(mutant, this.places.get(mutant), this.reaching(mutant)[0]);
	}

	/** A test as a runner names it, its file below the suite. */
	listed({ file, test, ms }) {
		return { file: path.posix.relative(this.suite, file), test, ms };
	}

	/**
	 * The tests entering a mutant's function, the nearest first, within a batch's
	 * time. A test too long for it leaves its place to the next ones.
	 * @param {object} mutant The mutant.
	 * @param {object[]} [sorted] The tests to choose from, in their order.
	 */
	likeliest(mutant, sorted = this.sorted(mutant)) {
		let left = BATCH_TEST_MS;
		const fitting = sorted.filter(({ ms }) => {
			if (ms > left) return false;
			left -= ms;
			return true;
		});
		return fitting.length > 0 ? fitting : sorted.slice(0, 1);
	}

	/**
	 * Runs one process, and returns the lists of mutants other processes can
	 * still judge. The mutant that ended it is left out, as is the one the
	 * script does not load with.
	 */
	async settleOnce(worker, jobs, choose, record) {
		const cloth = weave(
			jobs[0].mutant.source,
			jobs.map(({ mutant }) => mutant),
			childInclude(this.roots[worker]),
			false,
			this.site(jobs[0].mutant).noted
		);
		// What this process learns changes what the next one is given.
		const tests = new Map(jobs.map((job) => [job, choose(job.mutant)]));
		const result = await this.run(worker, jobs, tests, cloth);
		const site = this.site(jobs[0].mutant);
		if (!site.bare && refusesNote(cloth, result)) {
			// The mutants load without these notes, and any test may then reach any place.
			this.sites.set(jobs[0].mutant.file, { ...site, bare: true, noted: new Set() });
			return [jobs];
		}
		for (const [number, state] of result.states) {
			const job = jobs[number - 1];
			const usable = this.fitness.usable(job.mutant, this.reaching(job.mutant)[0]);
			const judged = new Set(tests.get(job));
			const met = (test) => judged.has(test) || !this.mayKill(job.mutant, test);
			if (state === 'survived' && usable.every(met)) this.met.add(job.mutant);
			record(job, state, result.capped.get(number), this.killer(result, number));
		}
		const lists = [cloth.full, ...openMutants(cloth, result)];
		// The same mutants again only without the test this process ended on, or once it is tried.
		const again = result.trying !== null || result.suspect !== null;
		return lists
			.filter((list) => list.length > 0 && (again || list.length < jobs.length))
			.map((list) => list.map((index) => jobs[index]));
	}

	/** Runs the woven mutants once, and notes the tests that cannot judge them. */
	async run(worker, jobs, chosen, { text, woven, places }) {
		const [{ mutant }] = jobs;
		const tests = new Map();
		const mutants = woven.map((index) => {
			const list = chosen.get(jobs[index]);
			for (const test of list) if (!tests.has(test)) tests.set(test, tests.size);
			const place = places.get(index);
			this.places.set(jobs[index].mutant, place);
			return { number: index + 1, place, tests: list.map((test) => tests.get(test)) };
		});
		const known = [...tests.keys()];
		const { fitness } = this;
		const listed = known.map((test) => ({
			...this.listed(test),
			tries: fitness.tries(mutant, test, TRIES)
		}));
		const { bare } = this.site(mutant);
		const learn = (index, reached) => fitness.learn(mutant, known[index], bare ? ANY : reached);
		const result = await this.launch(worker, mutant, text, listed, mutants, learn);
		if (result.suspect !== null) fitness.suspect(mutant, known[result.suspect]);
		// A test that hangs by itself would end every process on its first mutant.
		else if (result.stopped !== null && result.states.size === 0)
			for (const index of mutants.find(({ number }) => number === result.stopped)?.tests || [])
				fitness.suspect(mutant, known[index]);
		if (result.trying !== null)
			fitness.note(mutant, known[result.trying], 'endless', '', result.states.size === 0);
		for (const [index, { kind, why, early }] of result.unusable)
			fitness.note(mutant, known[index], kind, why, early);
		return { ...result, tests: known };
	}

	/** The file of the test that killed a mutant, with the state its failure depends on. */
	killer({ killers, tests }, number) {
		if (!killers.has(number)) return undefined;
		const { index, by } = killers.get(number);
		const { file } = tests[index];
		// What the runner found left behind depends on the whole of it.
		return [file, by === 'test' ? this.killStates(file) : this.hashes.get(file)];
	}

	/** Runs a woven source once beside the test files it needs, and puts the source back. */
	async launch(worker, mutant, text, listed, mutants, learn = () => {}) {
		const at = (file) => path.join(this.roots[worker], file);
		const runner = at(path.posix.join(this.suite, `mutation_batch_${worker}.ahk`));
		const files = [...new Set(listed.map(({ file }) => file))].sort();
		const start = mutants.length > 0 ? 'MutationJudge' : 'MutationProbe';
		fs.writeFileSync(runner, judging(this.runner.write(files), start));
		this.tree.write(worker, mutant.paths, text);
		tellChildren(this.roots[worker]);
		const scripts = { runner, told: childFile(this.roots[worker]), budget: this.budget || 0 };
		try {
			const desktop = this.session.desktops[worker];
			return await judgeBatch(this.session, desktop, scripts, listed, mutants, learn);
		} finally {
			forgetChildren(this.roots[worker]);
			this.tree.write(worker, mutant.paths, mutant.source);
			// A mutant can delete the runner itself.
			fs.rmSync(runner, { force: true });
			const mended = this.tree.mend(worker);
			if (mended.length > 0)
				console.log(
					`  windows: mutants of ${mutant.file} changed ${mended.length} driver files, put back: ${mended[0]}`
				);
		}
	}
}

/** Whether a script did not load for a line that only notes a place. */
const refusesNote = ({ owners }, { refusedLine: line }) =>
	line !== null && owners[line - 1]?.length === 0;

/** The two halves of a list, or nothing of a single mutant: it is judged alone. */
function halves(list) {
	const middle = Math.ceil(list.length / 2);
	return list.length > 1 ? [list.slice(0, middle), list.slice(middle)] : [];
}

/**
 * The woven mutants another process can still judge after one ended, as the
 * lists to run. One mutant the script does not load with never condemns the
 * others: its line names a few, and halves of those find it. A test that never
 * ends condemns none of them. A source this process never loads leaves all its
 * mutants to processes of their own.
 */
function openMutants(
	{ woven, owners },
	{ states, stopped, trying = null, suspect = null, absent, refusedLine: line, output }
) {
	if (absent) return [];
	if (trying !== null || suspect !== null) return [woven.filter((index) => !states.has(index + 1))];
	if (line !== null) {
		const guilty = new Set(owners[line - 1] || woven);
		return [woven.filter((index) => !guilty.has(index)), ...halves([...guilty])];
	}
	if (woven.length > 0 && states.size === 0 && stopped === null) {
		const said = output.trim().slice(-QUOTED_OUTPUT);
		console.log(`  windows: a batch of ${woven.length} mutants judged none: ${said}`);
		return halves(woven);
	}
	return [woven.filter((index) => !states.has(index + 1) && index + 1 !== stopped)];
}

module.exports = { BatchJudge, limitAfter, openMutants, paceOf, readSteps, refusedLine };
