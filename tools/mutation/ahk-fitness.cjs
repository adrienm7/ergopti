// tools/mutation/ahk-fitness.cjs

/**
 * ==============================================================================
 * MODULE: Tests Fit For A Batch
 * DESCRIPTION:
 * Remembers, for each mutated source, which tests can judge many mutants in one
 * process and which cannot, so no batch tries again what an earlier one learned.
 *
 * FEATURES & RATIONALE:
 * 1. A « once » test passes on its first run in a process and fails on the next
 *    ones. It runs a single time in a fresh process, which tells the places of the
 *    source it evaluates: it can kill no other mutant, and only those it reaches
 *    are given a process of their own for it.
 * 2. A test that fails at once, or never ends, says nothing of what it reaches:
 *    every mutant of a function it enters meets it in a process of its own.
 * 3. A test that can judge is kept with the places it evaluates: the next batches
 *    neither try it again nor give it a mutant of another place. One that then
 *    fails without its mutant is tried again in every process of this run.
 * 4. What is learned is kept beside the verdicts, for one state of the source, of
 *    the test with all it names (ahk-kill-state.cjs), and of this tool.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const TOOL = ['ahk-fitness.cjs', 'ahk-judge.cjs', 'ahk-weave.cjs'];
const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);
const TOOL_STATE = digest(
	TOOL.map((file) => fs.readFileSync(path.join(__dirname, file), 'utf8')).join('\n')
);

// The places of a test whose child script loads the source: nobody counts them.
const ANY = 'any';

/** Whether a place is in the « first-last » ranges a batch wrote. */
function holds(reached, place) {
	if (reached === ANY) return true;
	return reached.split(',').some((range) => {
		const [first, last] = range.split('-').map(Number);
		return first <= place && place <= last;
	});
}

/** What the batches learned of the tests of each source. */
class Fitness {
	/**
	 * @param {{get: Function, set: Function}} cache Where it is kept between runs.
	 * @param {Map<string, string>} hashes The state of each test file.
	 */
	constructor(cache, hashes) {
		this.cache = cache;
		this.hashes = hashes;
		this.sources = new Map();
		this.states = new Map();
		// The places of each test that already passed twice in a batch of a source.
		this.fits = new Map();
		this.suspects = new Set();
		this.doubted = new Set();
		this.sent = new Map();
	}

	key({ file, source }, test, kind = 'unfit') {
		if (!this.states.has(file)) this.states.set(file, digest(source));
		const name = `${test.file}:${this.hashes.get(test.file)}:${test.test}`;
		return `${kind}:${TOOL_STATE}:${file}:${this.states.get(file)}:${name}`;
	}

	/** What is known against a test for the source of a mutant, or undefined. */
	unfit(mutant, test) {
		const key = this.key(mutant, test);
		if (!this.sources.has(key)) this.sources.set(key, this.cache.get(key));
		return this.sources.get(key);
	}

	/** Keeps the places of a test that can judge the mutants of a source together: all it ever evaluated. */
	learn(mutant, test, reached) {
		this.doubted.delete(this.key(mutant, test));
		const known = this.reached(mutant, test);
		const ranges = new Set([...(known?.split(',') || []), ...reached.split(',')]);
		const every = ranges.has(ANY) ? ANY : [...ranges].join();
		if (every === known) return;
		const key = this.key(mutant, test, 'fit');
		this.fits.set(key, every);
		this.cache.set(key, every);
	}

	/** The places of such a test, or undefined when no batch tried it. */
	reached(mutant, test) {
		const key = this.key(mutant, test, 'fit');
		if (!this.fits.has(key)) this.fits.set(key, this.cache.get(key));
		return this.fits.get(key);
	}

	/** Whether a test may kill a mutant of a place, as far as is known. */
	mayKill(mutant, test, place) {
		const reached = this.reached(mutant, test);
		return reached === undefined || place === undefined || holds(reached, place);
	}

	/** Takes back that a test needs no try: it failed without any mutant. */
	suspect(mutant, test) {
		this.suspects.add(this.key(mutant, test));
	}

	/** Asks for one more try of a test: it may be what ended the last processes. */
	doubt(mutant, test) {
		this.doubted.add(this.key(mutant, test));
	}

	/**
	 * How often a process runs a test without any mutant before it judges.
	 * @param {number} unknown The tries of a test no batch knows.
	 */
	tries(mutant, test, unknown) {
		if (this.reached(mutant, test) === undefined) return unknown;
		const key = this.key(mutant, test);
		return this.suspects.has(key) || this.doubted.has(key) ? 1 : 0;
	}

	/** The tests of a list the batches of that source may run. */
	usable(mutant, tests) {
		return tests.filter((test) => !this.unfit(mutant, test));
	}

	/**
	 * Notes why a test cannot judge the mutants of a source together, and says it.
	 * @param {object} mutant Any mutant of the source.
	 * @param {{file: string, test: string}} test The test.
	 * @param {'first'|'second'|'endless'} kind The run it failed, or that it never ended.
	 * @param {string} why Its message.
	 * @param {boolean} lasting Whether to keep it for the next runs: once some mutants
	 *   ran, what they left in memory may be the cause.
	 */
	note(mutant, test, kind, why, lasting) {
		this.keep(mutant, test, { kind, why, lasting });
		const how =
			kind === 'endless' ? 'never ends without any mutant' : `fails its ${kind} run: ${why}`;
		console.log(`  windows: woven ${mutant.file}: « ${test.test} » (${test.file}) ${how}`);
	}

	keep(mutant, test, fault) {
		const key = this.key(mutant, test);
		this.sources.set(key, fault);
		if (fault.lasting) this.cache.set(key, fault);
	}

	/** The « once » tests of a source whose places are not known yet, each once. */
	unprobed(mutant, tests) {
		return tests.filter((test) => {
			const fault = this.unfit(mutant, test);
			return fault?.kind === 'second' && fault.places === undefined;
		});
	}

	/** Keeps the places a « once » test evaluates, or null when they cannot be told. */
	probed(mutant, test, places) {
		this.keep(mutant, test, { ...this.unfit(mutant, test), places });
	}

	/**
	 * The tests of a list no batch could ask about a mutant and that may kill it: the
	 * « once » ones evaluating its place, and those of which nothing is known.
	 */
	doubts(mutant, place, tests) {
		return tests.filter((test) => {
			const fault = this.unfit(mutant, test);
			if (fault?.kind !== 'second') return fault !== undefined;
			return !fault.places || fault.places.includes(place);
		});
	}

	/** Counts, for each unfit test, a mutant that runs apart because of it. */
	count(mutant, tests) {
		for (const test of tests) {
			const fault = this.unfit(mutant, test);
			const name = `« ${test.test} » (${test.file}), ${fault.kind === 'second' ? 'once' : fault.kind}: ${fault.why}`;
			this.sent.set(name, (this.sent.get(name) || 0) + 1);
		}
	}

	/** The lines that sum up what the unfit tests cost. */
	summary() {
		const rows = [...this.sent].sort(([, left], [, right]) => right - left);
		return rows.length === 0
			? []
			: [
					`  windows: ${rows.length} test(s) cannot judge a batch; the mutants each sent apart:`,
					...rows.map(([name, count]) => `    ${count} for ${name}`)
				];
	}
}

module.exports = { ANY, Fitness };
