// tools/mutation/swift-lane.cjs

/**
 * ==============================================================================
 * MODULE: Swift Mutation Lane
 * DESCRIPTION:
 * Runs the launcher's own Swift tests against one mutant, on Linux.
 *
 * FEATURES & RATIONALE:
 * 1. Every mutant the compiler accepts sits behind a switch in one or two test
 *    programs (swift/woven-build.cjs), so a verdict needs no compilation. A raw
 *    value of an enumeration must be a literal: it gets a build of its own.
 * 2. The woven code tells which mutants each test reaches, in the launcher's own
 *    workers too, so a mutant runs only those tests, the quickest first.
 * 3. A mutant runs in a cage (swift/cage.sh): the launcher ends processes and
 *    removes folders, and a mutant may name the wrong ones.
 * 4. A test that needs a Mac is named in swift/needs-mac-tests.json and judges
 *    nothing. A mutant that leads a test to a call only a Mac answers is not run:
 *    a stand-in may not answer for the code under test.
 * 5. Tests share a process, and one may disturb the next. A run counts against a
 *    mutant only if it passes without it: 24 of the 448 runs behind the kills of
 *    the keyboard guardian did not.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { activate, caged, listTests, stage } = require('./swift/cage.cjs');
const { SPLIT, macOnlyLines } = require('./swift/prepare-package.cjs');
const Woven = require('./swift/woven-build.cjs');
const { DEAD } = require('./verdicts.cjs');

const NEEDS_MAC = path.join(__dirname, 'swift/needs-mac-tests.json');
const SOURCES = path.join(Woven.LAUNCHER, 'Sources', Woven.MODULE);
const TESTS = path.join(Woven.LAUNCHER, 'Tests', Woven.TESTS);
const PROGRAM = { program: Woven.MODULE, bundle: Woven.BUNDLE };
const LACKING = 'needs a Mac';
const TEST_TIMEOUT_MS = 60000;
const MIN_TIMEOUT_MS = 10000;
const TIMEOUT_FACTOR = 10;
// Beyond a few seconds of tests, twice their time and this much more is already late: their
// usual times are measured alone and hold one start each, which a common run has once.
const TIMEOUT_MARGIN_MS = 20000;
// The first run of a mutant holds the tests that end within this time together;
// each following run may last this many times longer.
const FIRST_RUN_MS = 500;
const RUN_GROWTH = 6;
// The names of a run are one argument of its program, and Linux refuses to start a
// program with an argument of 32 pages (MAX_ARG_STRLEN), its closing zero counted.
const MAX_NAMES_BYTES = 32 * 4096 - 1;

const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);
const swiftFiles = (folder) =>
	fs
		.readdirSync(folder)
		.filter((name) => name.endsWith('.swift'))
		.sort()
		.map((name) => path.join(folder, name));
let opened = null;

/**
 * Splits a selection into runs that last longer and longer.
 * @param {string[]} tests Their names, in ASCII as Swift lists them.
 * @param {(id: string) => number} usual What a test lasts, in milliseconds.
 * @returns {string[][]} The runs, each of names one argument can hold.
 */
function runsOf(tests, usual) {
	const runs = [];
	let limit = FIRST_RUN_MS;
	let total = Infinity;
	let bytes = 0;
	for (const id of tests) {
		const ms = usual(id);
		const late = total + ms > limit;
		if (late || bytes + 1 + id.length > MAX_NAMES_BYTES) {
			if (late && runs.length > 0) limit *= RUN_GROWTH;
			runs.push([]);
			total = 0;
			bytes = -1;
		}
		runs.at(-1).push(id);
		total += ms;
		bytes += 1 + id.length;
	}
	return runs;
}

/**
 * Repeats a run until it passes: a failure must happen each time. A run that is late
 * once tells nothing, since the machine may have stalled for that long.
 * @param {() => Promise<{status: number | null, timedOut?: boolean, needsMac?: boolean}>} run
 * @param {number} attempts How many failures in a row make a verdict.
 * @returns {Promise<string>} What the last run says.
 */
async function judgeAttempts(run, attempts) {
	let verdict = 'survived';
	for (let attempt = 0; attempt < attempts; attempt += 1) {
		const result = await run();
		if (result.needsMac) return LACKING;
		if (!result.timedOut && result.status === 0) return 'survived';
		verdict = result.timedOut ? 'timeout' : 'killed';
	}
	return verdict;
}

/**
 * Judges a mutant by its runs. A run that fails with the mutant off as well tells
 * nothing of it: one of its tests disturbs another. Its tests then judge alone.
 * @param {string[][]} selection The runs, quickest first.
 * @param {(ids: string[]) => Promise<string>} notice What a run says over the mutant.
 * @param {(ids: string[]) => Promise<boolean>} passes Whether a run passes without it.
 * @returns {Promise<{state: string, tests: string[]}>}
 */
async function judgeRuns(selection, notice, passes) {
	const runs = [...selection];
	let lacking = false;
	for (let index = 0; index < runs.length; index += 1) {
		const ids = runs[index];
		const verdict = await notice(ids);
		const dead = DEAD.includes(verdict);
		// A test alone was measured alone, without any mutant, before all others.
		if (dead && (ids.length === 1 || (await passes(ids)))) return { state: verdict, tests: ids };
		// The run stopped before its other tests, or answers for none of them.
		if ((dead || verdict === LACKING) && ids.length > 1) runs.push(...ids.map((id) => [id]));
		else if (verdict === LACKING) lacking = true;
	}
	return { state: lacking ? 'not run' : 'survived', tests: selection.flat() };
}

/** The weaver and what it lists for the whole module, asked for once. */
function listing() {
	if (!opened) {
		const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-swift-mutation-'));
		process.once('exit', () => fs.rmSync(base, { recursive: true, force: true }));
		const weaver = Woven.buildWeaver(base);
		const files = swiftFiles(SOURCES);
		opened = { base, weaver, files, mutants: Woven.weave(weaver, files).mutants };
	}
	return opened;
}

/**
 * Lists the mutants of one Swift file of the launcher.
 * @param {string} file Repository-relative path.
 * @returns {object[]} The mutants; those only a Mac can judge are settled as not run.
 */
function listSwiftMutants(file) {
	const absolute = path.join(REPO_ROOT, file);
	const name = path.basename(file);
	const onMac = name in SPLIT.macOnlySources ? () => true : macOnlyLines(name);
	return listing()
		.mutants.filter((mutant) => mutant.path === absolute)
		.map((mutant) =>
			onMac(mutant.line) ? { ...mutant, state: 'not run', settled: true } : mutant
		);
}

/** The launcher's tests, in the woven programs. */
class SwiftLane {
	constructor({ tests, each, workers, refusals }) {
		this.base = listing().base;
		Object.assign(this, { accepts: tests, each, workers, refusals });
		this.tests = new Map();
		this.unmutated = new Map();
	}

	/** Compiles the programs and lays each out once per worker, as Xcode does. */
	compile() {
		const { weaver, files } = listing();
		const tell = (line) => console.log(`  swift: ${line}`);
		const built = Woven.buildPrograms({
			weaver,
			files,
			build: Woven.launcherBuild(this.base, this.workers),
			cache: this.refusals,
			tell
		});
		this.invalid = built.invalid;
		this.programs = built.programs.map(({ products, mutants }, index) => ({
			mutants,
			folders: Array.from({ length: this.workers }, (_, worker) =>
				stage(products, path.join(this.base, `stage-${index}-${worker}`), PROGRAM)
			)
		}));
	}

	/** Names the tests that can judge here, each with the state of what it runs. */
	name() {
		const needsMac = JSON.parse(fs.readFileSync(NEEDS_MAC, 'utf8'));
		const files = swiftFiles(TESTS);
		const declaring = new Map();
		const shared = createHash('sha256');
		for (const file of [...files, ...swiftFiles(SOURCES)]) {
			const text = fs.readFileSync(file, 'utf8');
			const classes = [...text.matchAll(/^(?:@MainActor )?(?:final )?class (\w+): XCTestCase\b/gm)];
			for (const [, name] of classes) declaring.set(name, { file, hash: digest(text) });
			if (classes.length === 0) shared.update(path.basename(file)).update(text);
		}
		const common = shared.digest('hex');
		for (const full of listTests(this.programs[0].folders[0])) {
			const known = full.slice(full.indexOf('.') + 1);
			const found = declaring.get(known.split('/')[0]);
			if (!found || known in needsMac) continue;
			const file = path.relative(REPO_ROOT, found.file).split(path.sep).join('/');
			if (this.accepts(file)) this.tests.set(full, { hash: digest(common + found.hash) });
		}
		if (this.tests.size === 0) throw new Error('the swift lane selects no test');
	}

	hashOf(id) {
		return this.tests.get(id)?.hash;
	}

	/** Runs one test without any mutant, and keeps what it reaches in each program. */
	async measure(id, worker) {
		const test = this.tests.get(id);
		test.sites = [];
		for (const { folders } of this.programs) {
			let result = null;
			for (let attempt = 0; attempt < 2 && result?.status !== 0; attempt += 1) {
				const started = Date.now();
				result = await caged(folders[worker], [id], TEST_TIMEOUT_MS, { reach: true });
				test.ms = Date.now() - started;
			}
			if (result.status !== 0 || result.needsMac)
				throw new Error(`red without any mutant: ${id}\n${result.output.slice(-2000)}`);
			test.sites.push(new Set(result.reached));
		}
	}

	/** The program that holds a mutant. */
	programOf(mutant) {
		return this.programs.findIndex(({ mutants }) => mutants.has(mutant.id));
	}

	/** The tests reaching a mutant, quickest first. */
	select(_paths, mutant) {
		if (this.invalid.has(mutant.id)) mutant.state = 'invalid';
		const program = this.programOf(mutant);
		if (program < 0 && mutant.form === 'woven') return [];
		return [...this.tests]
			.filter(([, { sites }]) => program < 0 || sites[program].has(mutant.site))
			.sort((left, right) => left[1].ms - right[1].ms)
			.map(([id]) => id);
	}

	loads(texts) {
		return texts.map(() => true);
	}

	/** Runs the tests reaching a mutant until one notices it twice. */
	async judgeMutant(worker, mutant, tests) {
		const woven = mutant.form === 'woven';
		const folder = woven
			? this.programs[this.programOf(mutant)].folders[worker]
			: this.build(mutant, worker);
		if (!folder) return { state: 'invalid', tests: [] };
		activate(folder, woven ? mutant.id : 0);
		const runs = runsOf(tests, (id) => this.tests.get(id).ms);
		const passes = (ids) => this.passes(ids, worker, folder, woven ? mutant.id : 0);
		return judgeRuns(runs, (ids) => this.notice(folder, ids), passes);
	}

	/** Whether some tests pass together at once without any mutant; asked for once per run. */
	passes(ids, worker, folder, active) {
		const key = ids.join(',');
		if (!this.unmutated.has(key)) {
			const alone = async () => {
				const clean = this.programs[0].folders[worker];
				activate(clean, 0);
				const verdict = await this.notice(clean, ids, 1);
				activate(folder, active);
				return verdict === 'survived';
			};
			this.unmutated.set(key, alone());
		}
		return this.unmutated.get(key);
	}

	/** Runs some tests over the active mutant. */
	async notice(folder, ids, attempts = 2) {
		const usual = ids.reduce((sum, id) => sum + this.tests.get(id).ms, 0);
		const timeoutMs = Math.max(
			MIN_TIMEOUT_MS,
			Math.min(usual * TIMEOUT_FACTOR, usual * 2 + TIMEOUT_MARGIN_MS)
		);
		return judgeAttempts(() => caged(folder, ids, timeoutMs), attempts);
	}

	/** Compiles the tests with one mutant written in its place. */
	build(mutant, worker) {
		const source = fs.readFileSync(mutant.path, 'utf8');
		const text = source.slice(0, mutant.start) + mutant.replacement + source.slice(mutant.end);
		const products = Woven.buildAlone(path.join(this.base, `own-${worker}`), mutant.path, text);
		return products && stage(products, path.join(this.base, `own-stage-${worker}`), PROGRAM);
	}

	dispose() {
		for (const { folders } of this.programs || [])
			for (const folder of folders) fs.rmSync(folder, { recursive: true, force: true });
	}
}

/**
 * Prepares the lane: compiles the woven programs and runs each test alone,
 * without any mutant.
 * @param {{tests: (file: string) => boolean, each: Function, workers: number}} options
 * @returns {Promise<SwiftLane>}
 */
async function openSwiftLane(options) {
	const lane = new SwiftLane(options);
	try {
		lane.compile();
		lane.name();
		await options.each([...lane.tests.keys()], (id, worker) => lane.measure(id, worker));
	} catch (error) {
		lane.dispose();
		throw error;
	}
	return lane;
}

module.exports = {
	MAX_NAMES_BYTES,
	judgeAttempts,
	judgeRuns,
	listSwiftMutants,
	openSwiftLane,
	runsOf
};
