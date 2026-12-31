// tools/mutation/ahk-lane.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Mutation Lane
 * DESCRIPTION:
 * Runs the Windows driver's unit tests against the mutants of its sources,
 * under Wine.
 *
 * FEATURES & RATIONALE:
 * 1. The tests of a mutant are those measured entering the function around it
 *    (ahk-coverage.cjs), quickest first, then all of them when the code runs as
 *    the script loads. Nothing else is compiled (ahk-runner.cjs).
 * 2. Most mutants are killed many to a process (ahk-batch.cjs), and each such kill
 *    is proved by its test alone, in a fresh process. A mutant no batch kills gets
 *    a process of its own, where nothing an earlier one left can hide it.
 * 3. A test counts only when it passes without any mutant, in the same company
 *    and on this host, so neither a test Wine cannot pass nor one that needs
 *    an earlier test ever kills a mutant. The report names the files of those
 *    that fail without one.
 * 4. A mutant that does not compile is discarded; one that raises while the
 *    script loads is killed. Wine sometimes ends a process by itself, and a test
 *    can fail once on a loaded host: a kill counts only when the same test fails
 *    again with the mutant and passes without it (ahk-confirm.cjs).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { keptPath, runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { BatchJudge } = require('./ahk-batch.cjs');
const { childInclude, forgetChildren, tellChildren } = require('./ahk-child.cjs');
const { confirmKill, passed, readOutcome } = require('./ahk-confirm.cjs');
const { Coverage } = require('./ahk-coverage.cjs');
const { ownersBeyond } = require('./ahk-once.cjs');
const { runTests } = require('./ahk-process.cjs');
const { openRunner } = require('./ahk-runner.cjs');
const { functionAt, listFunctions } = require('./ahk-syntax.cjs');
const { weave } = require('./ahk-weave.cjs');
const { digest } = require('./digest.cjs');
const { withFixtures } = require('./fixtures.cjs');
const { stateNotes } = require('./kept-kills.cjs');
const { memo } = require('./memo.cjs');
const { applyMutant } = require('./mutants.cjs');
const { twins } = require('./sandbox.cjs');
const { TreeGuard } = require('./ahk-tree.cjs');

// The quickest tests judge first; most mutants never meet the others.
const FIRST_STAGE_MS = 1000;
// The tests beyond this time wait for a stage of their own: few mutants live that long.
const SECOND_STAGE_MS = 30000;
// A mutant is given this many times its tests' own time, plus a margin for a busy host.
const PATIENCE = 4;
const MARGIN_MS = 15000;
const BASELINE_LIMIT_MS = 600000;
const QUOTED_FAULT = 300;
const TEST_NAME = /^test_.*\.ahk$/;

const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');

/** Splits tests, quickest first, into two short stages and the rest: none is left out. */
function stagesOf(tests) {
	const sorted = [...tests].sort((left, right) => left.ms - right.ms);
	const stages = [[], [], []];
	let spent = 0;
	for (const test of sorted) {
		spent += test.ms;
		if (spent <= FIRST_STAGE_MS || stages[0].length === 0) stages[0].push(test);
		else stages[spent <= SECOND_STAGE_MS ? 1 : 2].push(test);
	}
	return stages.filter((stage) => stage.length > 0);
}

/** The functions of the mutated files, each with the number it reports. */
function numberFunctions(mutated, files) {
	// Counted from 1: the recorder keeps 0 for a value set once.
	const numbered = [];
	return new Map(
		mutated.map((file) => {
			const source = read(file);
			const functions = listFunctions(source);
			const ids = functions.map((found) => numbered.push(found));
			return [file, { paths: twins(file, files), source, functions, ids }];
		})
	);
}

/**
 * The driver's sources outside a module whose static values run code of it: the tests of
 * their functions can kill a mutant there (ahk-once.cjs).
 * @param {string[]} covered The sources of the module.
 * @param {string[]} files Every file of the tree.
 * @param {string[]} driver Those of the driver.
 */
function beyondModule(covered, files, driver) {
	const own = new Set(covered.flatMap((file) => twins(file, files)));
	const isOther = (file) =>
		file.endsWith('.ahk') && !/\/(?:tests|vendor)\//.test(file) && !own.has(file);
	return ownersBeyond(
		new Map(driver.filter(isOther).map((file) => [file, read(file)])),
		covered.map(read)
	);
}

/**
 * A file without the test files it includes: run_all.ahk names every one, and a
 * test runs beside its own few, so a new test elsewhere changes nothing for it.
 */
const withoutTestList = (text) => text.replace(/^#Include (?:unit|meta)\/\S+\r?\n/gm, '');

/** The state of each test file with everything it runs beside, and the fixtures it names. */
function hashFiles(suite, chosen, runner) {
	const fixturesOf = runner.fixtures();
	const textHash = memo((file) => digest(withoutTestList(read(path.posix.join(suite, file)))));
	return new Map(
		chosen.map((file) => {
			const below = path.posix.relative(suite, file);
			const beside = digest(runner.dependencies(below).map(textHash).join());
			return [file, withFixtures(beside, fixturesOf(below))];
		})
	);
}

/**
 * Keeps, of some stages, the tests a time budget pays for: always the first one.
 * @param {object[][]} stages Lists of tests, the quickest first.
 * @param {number} budget Milliseconds, 0 without a limit.
 * @returns {{stages: object[][], left: number}} What runs, and how many tests do not.
 */
function capStages(stages, budget) {
	if (!budget) return { stages, left: 0 };
	let spent = 0;
	let left = 0;
	const kept = stages.map((stage) =>
		stage.filter(({ ms }) => {
			const fits = spent === 0 || spent + ms <= budget;
			if (fits) spent += Math.max(ms, 1);
			else left += 1;
			return fits;
		})
	);
	return { stages: kept.filter((stage) => stage.length > 0), left };
}

class AhkLane {
	// A kill of this lane says which test made it: see « --rejudge-unnamed ».
	namesKillers = true;

	/** @param {object} parts session, roots, tree, suite, runner, hashes, sources, coverage and each. */
	constructor(parts) {
		Object.assign(this, parts);
		this.baselines = new Map();
		this.told = new Set();
		this.batches = new BatchJudge({
			...parts,
			reaching: (mutant) => this.reaching(mutant),
			prove: (worker, mutant, test) => this.prove(worker, mutant, test)
		});
	}

	hashOf(file) {
		return this.hashes.get(file);
	}

	/**
	 * Where a test file is now; nothing for one no longer there. One that moved beside its
	 * module since is the same test: its state tells whether it changed.
	 */
	placeOf(file) {
		return [file, keptPath(file)].find((at) => this.hashes.has(at));
	}

	/** The state a kill by a test of this file depends on; nothing for a file no longer there. */
	killStateOf(file) {
		const at = this.placeOf(file);
		return at && this.killStates(at);
	}

	/** Notes the statements behind the state of a test file that killed, for a later run to compare. */
	noteKiller(file) {
		const at = this.placeOf(file);
		if (at) this.notes(path.posix.relative(this.suite, at));
	}

	/** The statements a kill by a test file depends on now; nothing for a file no longer there. */
	statementsOf(file) {
		const at = this.placeOf(file);
		if (!at) return undefined;
		return [...this.states.shared(), ...this.states.own(path.posix.relative(this.suite, at))];
	}

	loads(list) {
		return list.map(() => true);
	}

	/**
	 * The tests a mutant can change: those entering its function, else any of its
	 * file; then every other one when its code runs as the script loads.
	 */
	reaching(mutant) {
		const { functions, ids } = this.sources.get(mutant.file);
		const around = functionAt(functions, mutant.start);
		const entered = (id) => this.coverage.tests.get(id) || [];
		const near = new Set(
			ids.filter((_, at) => !around || functions[at] === around).flatMap(entered)
		);
		if (around && !this.coverage.loading.has(ids[functions.indexOf(around)]))
			return [[...near], []];
		return [[...near], this.coverage.all.filter((test) => !near.has(test))];
	}

	/** The tests whose process computes a static value entering a mutant's function: no batch asks them. */
	once(mutant) {
		const { functions, ids } = this.sources.get(mutant.file);
		const around = functionAt(functions, mutant.start);
		return [...((around && this.coverage.once.get(ids[functions.indexOf(around)])) || [])];
	}

	select(_paths, mutant) {
		const tests = this.reaching(mutant).flat();
		return [...new Set(tests.map(({ file }) => file))].sort();
	}

	/** Judges many mutants to a process; see BatchJudge.settle. A capped one is not judged. */
	settle(jobs, record, deadline) {
		const beside = ({ mutant }) => this.reaching(mutant)[1].length;
		return this.batches.settle(
			jobs,
			(job, state, left, killer, named) =>
				state === 'capped'
					? record(job, 'not judged', left + beside(job))
					: record(job, state, undefined, killer, named),
			deadline
		);
	}

	launch(worker, stage, options) {
		const files = [
			...new Set(stage.map(({ file }) => path.posix.relative(this.suite, file)))
		].sort();
		const name = `mutation_${digest(files.join('\n'))}.ahk`;
		const file = path.join(this.roots[worker], this.suite, name);
		if (!fs.existsSync(file)) fs.writeFileSync(file, this.runner.write(files));
		const names = stage.map(({ test }) => test);
		return runTests(this.session, this.session.desktops[worker], file, {
			files,
			names,
			...options
		});
	}

	/** Measures, without a mutant, which tests of a stage pass here together. */
	baseline(worker, stage) {
		const key = JSON.stringify(stage.map(({ file, test }) => [file, test]));
		if (!this.baselines.has(key)) {
			const run = this.launch(worker, stage, { limitMs: BASELINE_LIMIT_MS });
			this.baselines.set(
				key,
				run.then((result) => ({
					names: passed(result),
					ms: result.ms,
					why: new Map(result.tests.map(({ test, status, detail }) => [test, detail || status]))
				}))
			);
		}
		return this.baselines.get(key);
	}

	/** Runs one stage against the source in place, and reads how it ended. */
	async judgeStage(worker, stage, { names, ms }) {
		const limitMs = ms * PATIENCE + MARGIN_MS;
		const result = await this.launch(worker, stage, { watched: names, limitMs });
		return readOutcome(result, names);
	}

	/**
	 * The runs of a mutant judged alone, and how many tests they leave out. A quick
	 * look keeps, once the batches gave it every test they can, to its likeliest tests
	 * and to those no batch could ask, and leaves out those that only load beside it.
	 */
	stages(mutant) {
		const [near, beside] = this.reaching(mutant);
		if (!this.quick) return { stages: [near, beside].flatMap(stagesOf), left: 0 };
		if (!this.batches.met.has(mutant)) return { stages: stagesOf(near), left: beside.length };
		const doubted = this.batches.doubts(mutant);
		this.batches.fitness.count(mutant, doubted);
		const doubts = [...new Set([...doubted, ...this.once(mutant)])];
		// A test that fails alone without any mutant is not asked again.
		const useful = doubts.filter((test) => !this.told.has(test));
		const stages = [this.batches.likeliest(mutant), ...stagesOf(useful)];
		return {
			stages: stages.filter((stage) => stage.length > 0),
			left: beside.length + doubts.length - useful.length
		};
	}

	/**
	 * Gives one mutant its own processes, stage by stage until one kills it. It is
	 * a survivor only once every test that can change it has judged it: a test that
	 * fails beside others without any mutant runs again apart, and one that still
	 * fails, or that was left out, makes it « not judged ».
	 */
	async judgeMutant(worker, mutant, tests) {
		let state = 'survived';
		let kill = null;
		const planned = this.stages(mutant);
		const paid = capStages(planned.stages, this.budget);
		let left = planned.left + paid.left;
		const waiting = [...paid.stages];
		for (let stage = waiting.shift(); stage; stage = waiting.shift()) {
			const expected = await this.baseline(worker, stage);
			const failing = stage.filter(({ test }) => !expected.names.has(test));
			if (failing.length > 0 && failing.length < stage.length) waiting.push(failing);
			else if (failing.length > 1) {
				// All of them: one may have ended the process of the others.
				const middle = Math.ceil(stage.length / 2);
				waiting.push(stage.slice(0, middle), stage.slice(middle));
				continue;
			} else if (failing.length > 0) {
				left += failing.length;
				this.tell(failing, expected.why);
				continue;
			}
			const verdict = await this.judgeConfirmed(worker, mutant, stage, expected);
			state = verdict.state;
			if (state === 'survived') continue;
			if (state !== 'unstable') {
				kill = verdict.test === null ? stage : stage.filter(({ test }) => test === verdict.test);
				kill = this.namedKill(kill, verdict.test);
				break;
			}
			// The others judge without the test that is red by itself.
			const others = stage.filter(({ test }) => verdict.test !== null && test !== verdict.test);
			left += stage.length - others.length;
			if (others.length > 0) waiting.unshift(others);
			state = 'survived';
		}
		if (state === 'survived' && left > 0)
			return { state: 'not judged', tests, left, capped: paid.left > 0 };
		return { state, tests, ...kill };
	}

	/** Runs one stage with a text in place of the source of a mutant, then puts the source back. */
	async runWith(worker, mutant, text, stage, expected) {
		this.tree.write(worker, mutant.paths, text);
		try {
			return await this.judgeStage(worker, stage, expected);
		} finally {
			this.tree.write(worker, mutant.paths, mutant.source);
			this.tree.mend(worker);
		}
	}

	/**
	 * Whether a test that killed a mutant among others also fails with it alone, in a fresh
	 * process, where it passes without it. Nothing an earlier run remembered is there.
	 */
	async prove(worker, mutant, test) {
		const expected = await this.baseline(worker, [test]);
		if (!expected.names.has(test.test)) return false;
		const run = (text) => this.runWith(worker, mutant, text, [test], expected);
		let { state } = await run(applyMutant(mutant.source, mutant));
		// A statement a batch only switches off can leave no valid script once it is removed.
		if (state === 'invalid') state = await this.proveWoven(worker, mutant, run);
		// « lost »: it failed as the process ended, before anybody saw it. A time limit proves nothing.
		return state === 'killed' || state === 'lost';
	}

	/**
	 * The state of a mutant woven alone into its source, and on from the first line of the
	 * script; nothing for one that has no place there.
	 */
	async proveWoven(worker, mutant, run) {
		const root = this.roots[worker];
		const { text, woven } = weave(mutant.source, [mutant], childInclude(root));
		if (woven.length === 0) return undefined;
		tellChildren(root, '', 1);
		try {
			return (await run(text)).state;
		} finally {
			forgetChildren(root);
		}
	}

	/** Whether the test a kept kill names proves it; one no longer measured proves nothing. */
	async proveKill(worker, mutant, { file, test }) {
		const found = this.coverage.all.find((one) => one.file === file && one.test === test);
		return found !== undefined && this.prove(worker, mutant, found);
	}

	/** Judges one stage with the mutant; a kill is confirmed with it and without it. */
	async judgeConfirmed(worker, mutant, stage, expected) {
		const run = (text, names) => this.runWith(worker, mutant, text, stage, { ...expected, names });
		const changed = applyMutant(mutant.source, mutant);
		return confirmKill({
			names: expected.names,
			withMutant: (names) => run(changed, names),
			without: (names) => run(mutant.source, names),
			tell: (test, why) => {
				const at = `${mutant.file}:${mutant.line}`;
				console.log(`  windows: ${at}: « ${test} » ${why}: an unstable test, no kill`);
				this.coverage.noteRed(stage.find((entry) => entry.test === test).file, test);
			}
		});
	}

	/** The judges of a confirmed kill, and the file and test the report names. */
	namedKill(stage, test) {
		const files = [...new Set(stage.map(({ file }) => file))];
		return {
			killers: files.map((file) => [file, this.hashOf(file)]),
			killer: { file: files.join(', '), test: test ?? '(the script raises as it loads)' }
		};
	}

	/** Names, once, the tests that fail without any mutant, and why: they judge nothing. */
	tell(failing, why) {
		for (const { file, test } of failing.filter((test) => !this.told.has(test))) {
			// Its process can end before it, or on it.
			const reason = (why.get(test) || 'it gave no result').slice(0, QUOTED_FAULT);
			console.log(
				`  windows: ${file}: « ${test} » fails without any mutant and judges nothing: ${reason}`
			);
			this.coverage.noteRed(file, test);
		}
		failing.forEach((test) => this.told.add(test));
	}

	dispose() {
		this.batches.fitness.summary().forEach((line) => console.log(line));
		this.coverage.red.lines().forEach((line) => console.log(line));
		this.session.dispose();
	}
}

/** Prepares the lane: opens one desktop per worker and measures the coverage. */
async function openAhkLane({ tests, files, mutated, covered, roots, cache, each, quick, budget }) {
	const suite = path.posix.join(rel('ergoptia.windows'), 'tests');
	const wanted = files.filter(
		(file) => runnerPath(file).startsWith(`${suite}/unit/`) && tests(file)
	);
	const below = (file) => path.posix.relative(suite, file);
	const named = wanted.filter((file) => TEST_NAME.test(path.posix.basename(file)));
	const runner = openRunner(path.join(REPO_ROOT, suite), named.map(below));
	// A test file is one that registers tests: some have another name.
	const chosen = wanted.filter(
		(file) => named.includes(file) || runner.registering.has(below(file))
	);
	if (chosen.length === 0) throw new Error('the windows lane selects no unit test file');
	const hashes = hashFiles(suite, chosen, runner);
	const folders = [rel('ergoptia.windows'), rel('ergoptia.shared')];
	const watched = files.filter((file) =>
		folders.some((folder) => runnerPath(file).startsWith(`${folder}/`))
	);
	const measured = [...covered, ...beyondModule(covered, files, watched)];
	const sources = numberFunctions(measured, files);
	const session = wine.openSession(roots.length);
	const states = runner.killStates();
	const killStates = (file) => states.state(below(file));
	cache.carry(new Map(chosen.map((file) => [states.former(below(file)), killStates(file)])));
	const parts = { session, roots, suite, runner, hashes, killStates, cache, each };
	const coverage = new Coverage(parts);
	try {
		await coverage.measure(chosen, sources, mutated);
	} catch (error) {
		session.dispose();
		throw error;
	}
	const tree = new TreeGuard(REPO_ROOT, roots, watched);
	const notes = memo(stateNotes(cache, states));
	const own = { sources, coverage, tree, quick, budget, states, notes };
	return new AhkLane({ ...parts, ...own });
}

module.exports = { AhkLane, capStages, openAhkLane, stagesOf, withoutTestList };
