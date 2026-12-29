// tools/mutation/ahk-coverage.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Function Coverage
 * DESCRIPTION:
 * Measures which functions each test enters, with sources that report it
 * (ahk-recorder.cjs), and keeps it from one run to the next.
 *
 * FEATURES & RATIONALE:
 * 1. A mutant can only change a test that enters the function around it. Which
 *    tests do is measured, never guessed from names: many reach a function
 *    through another one.
 * 2. A child script a test starts loads the same file without the receiver: it
 *    writes what it enters beside the parent's log. Tests of one file often share
 *    the answer of one child, so its entries count for all of them, and such a
 *    file is measured in a process of its own.
 * 3. A test that fails here judges nothing: it is kept for the lane's report.
 * 4. What a « static » value enters is entered by the first test of a process
 *    alone, and counts for every test of its function (ahk-once.cjs).
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { keptPath, runnerPath } = require('../lib/drivers/driver-tests.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { childInclude, forgetChildren, tellChildren } = require('./ahk-child.cjs');
const { addAll, OnceCredit } = require('./ahk-once.cjs');
const { runTests } = require('./ahk-process.cjs');
const { instrument, REACHED, readLogs, recording } = require('./ahk-recorder.cjs');
const { RedTests } = require('./ahk-red.cjs');

// Test files of one coverage process, and how long it may take.
const COVERAGE_FILES = 12;
const COVERAGE_LIMIT_MS = 600000;
const COVERAGE_FORMAT = 6;
const QUOTED_OUTPUT = 2000;
const QUOTED_FAULT = 300;

const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);

/**
 * What some tests enter in one source, by the ordinals of its functions: the
 * numbers they report change with the selection of sources.
 */
function share({ ids }, tests, loading) {
	const ordinals = new Map(ids.map((id, index) => [id, index]));
	const own = (list) => list.filter((id) => ordinals.has(id)).map((id) => ordinals.get(id));
	const reached = tests.map((test, at) => [at, own(test.reached)]);
	return {
		reached: reached.filter(([, functions]) => functions.length > 0),
		loading: own(loading)
	};
}

/** The state of a list of tests: what a source's coverage counts them by. */
function listDigest(tests) {
	return digest(tests.map(({ test }) => test).join('\n'));
}

/**
 * Whether the coverage kept of a source was measured with these very tests: a
 * later run for other sources can have settled fewer of them, and then the
 * numbers name other tests. A changed source is measured again only for the
 * tests that entered it: the others cannot enter it now, since what they run
 * has not changed.
 */
function isOf(shared, tests, hash) {
	if (shared === undefined || shared.of !== listDigest(tests)) return false;
	return shared.hash === hash || shared.reached.length === 0;
}

/** Whether a run without a result is that of one file that loaded and holds no test. */
function isEmpty(files, output) {
	return files.length === 1 && !/ : ==> |^not ok 0 /m.test(output);
}

/** Measures which functions each test enters. */
class Coverage {
	/** @param {object} parts session, roots, suite, runner, hashes, cache and each of the lane. */
	constructor(parts) {
		Object.assign(this, parts);
		this.all = [];
		this.tests = new Map();
		this.loading = new Set();
		// The tests that enter a function only through a static value another one may compute first.
		this.once = new Map();
		this.failing = new Map();
		this.red = new RedTests();
		this.places = new Map();
	}

	/**
	 * Reads or measures the coverage of every test file for the sources given.
	 * Each pair is kept apart, so another selection of sources reuses it. The
	 * latest state of a source is the one kept.
	 * @param {string[]} files The test files.
	 * @param {Map<string, object>} sources Every source of the module: a test that has to
	 *   run is measured over all of them, since that costs no more than over one.
	 * @param {string[]} selected Those whose mutants are judged now.
	 */
	async measure(files, sources, selected) {
		const every = [...sources].map(([file, entry]) => ({
			file,
			hash: digest(entry.source),
			...entry
		}));
		const wanted = every.filter(({ file }) => selected.includes(file));
		const once = new OnceCredit(this.cache, every, wanted);
		const read = every.filter(
			(source) => wanted.includes(source) || once.relevant.some(({ from }) => from === source)
		);
		// What a test enters depends on its own code, not on the rest of the framework.
		// It is named as the suite does, so that a test its module took keeps it.
		const at = (file, state) => `coverage:${COVERAGE_FORMAT}:${runnerPath(file)}:${state}`;
		const own = (file) => at(file, this.killStates(file));
		const pair = (file, source) => `${own(file)}:${source.file}`;
		files.forEach((file) => this.adopt(at(file, this.hashes.get(file)), own(file), every));
		// An earlier coverage made some tests red by itself (childReporter): those are asked again.
		const repaired = (file) =>
			!this.cache.get(`${own(file)}:failing`)?.length ||
			every.some((source) => this.cache.get(pair(file, source))?.told);
		const known = (file) => {
			const tests = this.cache.get(own(file));
			return (
				tests &&
				repaired(file) &&
				read.every((source) => isOf(this.cache.get(pair(file, source)), tests, source.hash))
			);
		};
		const left = files.filter((file) => !known(file));
		// What the driver enters as it loads is the same beside every test: one is enough.
		const fresh = (source) => (file) =>
			left.includes(file) || this.cache.get(pair(file, source)).hash === source.hash;
		if (!wanted.every((source) => files.some(fresh(source)))) left.push(files[0]);
		const measure = (chosen) =>
			this.fill(chosen, every, (file, tests, loading, noted = new Map()) => {
				once.keep(noted);
				const mine = tests.filter((test) => test.file === file);
				const list = mine.map(({ test, ms }) => ({ file, test, ms }));
				for (const source of every)
					this.cache.set(pair(file, source), {
						...share(source, mine, loading),
						of: listDigest(list),
						hash: source.hash,
						told: true
					});
				this.cache.set(own(file), list);
				this.cache.set(`${own(file)}:failing`, [...(this.failing.get(file) || [])]);
			});
		const kept = (file, source) => this.cache.get(pair(file, source));
		if (left.length > 0) await measure(left);
		const silent = () => once.telling(files, kept);
		for (let next = silent(); next.length > 0; next = silent()) await measure(next);
		for (const file of files) {
			const tests = this.cache.get(own(file)).map((test) => ({ ...test, file }));
			this.all.push(...tests);
			for (const test of this.cache.get(`${own(file)}:failing`) || []) {
				console.log(`  windows: ${file}: « ${test} » fails without any mutant and judges nothing`);
				this.noteRed(file, test);
			}
			for (const source of read) {
				const shared = this.cache.get(pair(file, source));
				if (shared.hash === source.hash) this.read(source, tests, shared);
			}
		}
		this.once = once.credit(this.tests);
	}

	/** Notes a test of a measured file that fails without any mutant. */
	noteRed(file, test) {
		const passing = this.all.filter((entry) => entry.file === file).map((entry) => entry.test);
		const total = new Set([...passing, ...(this.failing.get(file) || []), test]).size;
		this.red.note(file, test, total);
	}

	/** Takes over what was kept of a test file under the whole state of what runs beside it. */
	adopt(from, to, sources) {
		if (this.cache.get(to) || !this.cache.get(from)) return;
		for (const part of ['', ':failing', ...sources.map(({ file }) => `:${file}`)]) {
			const kept = this.cache.get(from + part);
			if (kept) this.cache.set(to + part, kept);
		}
	}

	/** Takes what the tests of one file enter in one source. */
	read({ ids }, tests, { reached, loading }) {
		for (const index of loading) this.loading.add(ids[index]);
		for (const [at, functions] of reached)
			for (const index of functions) {
				const id = ids[index];
				if (!this.tests.has(id)) this.tests.set(id, []);
				this.tests.get(id).push(tests[at]);
			}
	}

	/** Measures the files the cache does not know, and hands over each one's tests. */
	async fill(left, sources, keep) {
		console.log(`  windows: measuring what ${left.length} test file(s) reach`);
		const batches = [];
		for (let index = 0; index < left.length; index += COVERAGE_FILES)
			batches.push(left.slice(index, index + COVERAGE_FILES));
		this.writeSources(sources, ({ source, functions, ids }, root) =>
			instrument(source, functions, ids, childInclude(root))
		);
		this.roots.forEach((root) => tellChildren(root));
		try {
			await this.each(batches, async (batch, worker) => {
				const { tests, loading, once } = await this.run(batch, worker);
				// The files of a process share what its static values entered.
				batch.forEach((file, index) => keep(file, tests, loading, index === 0 ? once : undefined));
			});
		} finally {
			this.writeSources(sources, ({ source }) => source);
			this.roots.forEach(forgetChildren);
		}
	}

	writeSources(sources, text) {
		for (const root of this.roots)
			for (const entry of sources)
				for (const file of entry.paths) fs.writeFileSync(path.join(root, file), text(entry, root));
	}

	/** Runs one batch; what an aborted process never reached runs again without its last test. */
	async run(batch, worker) {
		const files = batch.map((file) => path.posix.relative(this.suite, file));
		const runner = path.join(this.roots[worker], this.suite, `mutation_coverage_${worker}.ahk`);
		fs.writeFileSync(runner, recording(this.runner.write(files)));
		const settled = [];
		const loading = new Set();
		const children = new Set();
		const once = new Map();
		let names = null;
		do {
			const { results, reached, outside, output } = await this.record(worker, runner, files, names);
			if (results.length === 0 && !isEmpty(files, output)) {
				// Alone, each file says whether it is the one that stops the process.
				if (files.length > 1) return this.runApart(batch, worker);
				const said = output.slice(-QUOTED_OUTPUT);
				throw new Error(`the coverage of ${files[0]} ran nothing without any mutant:\n${said}`);
			}
			if (results.length === 0) console.log(`  windows: ${files[0]} registers no test of its own`);
			// What a helper file enters as it loads can change any test beside it.
			const helpers = [...reached.files].filter(([file]) => !files.includes(file));
			for (const id of [reached.loading, ...helpers.map(([, ids]) => ids)].flat()) loading.add(id);
			outside.forEach((id) => children.add(id));
			addAll(once, reached.once);
			const open = results.findIndex(({ status }) => status === 'unfinished');
			const ended = open === -1 ? results : results.slice(0, open);
			settled.push(...this.settle(ended, reached));
			if (open !== -1) this.noteFailing(results[open]);
			names = open === -1 ? [] : results.slice(open + 1).map(({ test }) => test);
		} while (names.length > 0);
		fs.rmSync(runner, { force: true });
		if (children.size > 0 && batch.length > 1) return this.runApart(batch, worker);
		const tests = settled.map((test) => ({
			...test,
			reached: [...new Set([...test.reached, ...children])]
		}));
		return { tests, loading: [...loading], once };
	}

	/** Runs each file of a batch alone, so that what a child enters names its own file. */
	async runApart(batch, worker) {
		const parts = [];
		for (const file of batch) parts.push(await this.run([file], worker));
		const once = new Map();
		parts.forEach((part) => addAll(once, part.once));
		return {
			once,
			tests: parts.flatMap(({ tests }) => tests),
			loading: [...new Set(parts.flatMap(({ loading }) => loading))]
		};
	}

	/** Runs a recording runner once. */
	async record(worker, runner, files, names) {
		const folder = fs.mkdtempSync(path.join(this.session.root, 'reached-'));
		const log = path.join(folder, 'log.txt');
		tellChildren(this.roots[worker], wine.windowsPath(log));
		const { tests: results, output } = await runTests(
			this.session,
			this.session.desktops[worker],
			runner,
			{
				files,
				names,
				limitMs: COVERAGE_LIMIT_MS,
				env: { [REACHED]: wine.windowsPath(log) }
			}
		);
		const written = readLogs(folder, path.basename(log));
		fs.rmSync(folder, { recursive: true, force: true });
		return { results, output, ...written };
	}

	/** The place of a test file the runner names: its module may keep it. */
	tracked(file) {
		if (!this.places.has(file)) this.places.set(file, keptPath(path.posix.join(this.suite, file)));
		return this.places.get(file);
	}

	/** Keeps the name of a test that fails here, or ends the process, without any mutant. */
	noteFailing({ file, test, detail }) {
		const at = this.tracked(file);
		if (!this.failing.has(at)) this.failing.set(at, new Set());
		this.failing.get(at).add(test);
		const why = detail.slice(0, QUOTED_FAULT) || 'it ended the process';
		console.log(`  windows: ${file}: « ${test} » is red under coverage: ${why}`);
	}

	/** The passed tests with what each entered, its file's loading included. */
	settle(ended, reached) {
		return ended.flatMap(({ file, test, status, ms, detail }, index) => {
			if (status === 'fail') this.noteFailing({ file, test, detail });
			if (status !== 'pass') return [];
			const at = this.tracked(file);
			const loaded = reached.files.get(path.posix.relative(this.suite, at)) || [];
			const ids = [...(reached.tests.get(index + 1) || []), ...loaded];
			return [{ file: at, test, ms, reached: [...new Set(ids)] }];
		});
	}
}

module.exports = {
	isEmpty,
	isOf,
	listDigest,
	Coverage,
	digest,
	share
};
