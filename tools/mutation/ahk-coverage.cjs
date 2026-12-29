// tools/mutation/ahk-coverage.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Function Coverage
 * DESCRIPTION:
 * AutoHotkey has no line hook, so this writes a copy of a source file whose
 * functions report that a test entered them.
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
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { keptPath, runnerPath } = require('../lib/drivers/driver-tests.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { childInclude, forgetChildren, tellChildren, TOLD } = require('./ahk-child.cjs');
const { runTests } = require('./ahk-process.cjs');
const { RedTests } = require('./ahk-red.cjs');
const { isTest } = require('./ahk-runner.cjs');

const RECEIVER = 'MutationReached';
const CHILD = 'MutationChild';
const REACHED = 'ERGOPTI_MUTATION_REACHED';
const CHILD_LOG = '.child.';
// Test files of one coverage process, and how long it may take.
const COVERAGE_FILES = 12;
const COVERAGE_LIMIT_MS = 600000;
const COVERAGE_FORMAT = 6;
const QUOTED_OUTPUT = 2000;
const QUOTED_FAULT = 300;

const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);

/**
 * Makes every function of a source report its entry.
 * @param {string} source File text.
 * @param {object[]} functions Its functions, from listFunctions.
 * @param {number[]} ids What each reports.
 * @param {string} include The line that brings what a child script is told.
 * @returns {string} The reporting source.
 */
function instrument(source, functions, ids, include) {
	if (functions.length === 0) return source;
	// A child may load several of these files: each names its own class.
	const child = `${CHILD}${ids[0]}`;
	const edits = functions.flatMap(({ body, end, arrow }, index) => {
		const report = `${RECEIVER}(${ids[index]})`;
		const outside = `${child}.Reach(${ids[index]})`;
		if (!arrow) {
			const other = `else if IsSet(${child})\n${outside}`;
			return [{ at: body, text: `\nif IsSet(${RECEIVER})\n${report}\n${other}\n` }];
		}
		const either = `IsSet(${RECEIVER}) ? ${report} : IsSet(${child}) ? ${outside} : 0`;
		return [
			{ at: body, text: ` (${either},` },
			{ at: end, text: ')' }
		];
	});
	const text = edits
		.sort((left, right) => right.at - left.at)
		.reduce((made, { at, text: added }) => made.slice(0, at) + added + made.slice(at), source);
	return `${text}\n${include}\n${childReporter(child)}`;
}

/**
 * What a script without the recorder reports with: each function once, in a log
 * of its own. A fixture can answer the calls of Windows itself, so the report
 * uses none it could have replaced: it asks which writer is still the built-in one.
 * Its own names are like no other: a child under « #Warn All » says on its output that
 * a local hides a global, be it a function of AutoHotkey, and its test then fails.
 */
function childReporter(name) {
	return [
		`class ${name} {`,
		'\tstatic Seen := Map()',
		'\tstatic Reach(Id) {',
		`\t\tif this.Seen.Has(Id) || ${TOLD}.Log == ""`,
		'\t\t\treturn',
		'\t\tthis.Seen[Id] := true',
		`\t\tMutationLog := ${TOLD}.Log . "${CHILD_LOG}" . A_ScriptHwnd, MutationLast := A_LastError`,
		'\t\tMutationAppend := FileAppend, MutationOpen := FileOpen',
		'\t\tif MutationAppend.IsBuiltIn',
		'\t\t\tMutationAppend(Id . "`n", MutationLog, "UTF-8-RAW")',
		'\t\telse if MutationOpen.IsBuiltIn',
		'\t\t\tMutationOpen(MutationLog, "a", "UTF-8-RAW").Write(Id . "`n")',
		'\t\telse',
		'\t\t\tthrow Error("A fixture that replaces both FileAppend and FileOpen hides what it enters.")',
		'\t\tA_LastError := MutationLast',
		'\t}',
		'}',
		''
	].join('\n');
}

/**
 * The runner's own code. It writes « where, function » lines: where is the
 * ordinal of the test running, or the file the script had just loaded.
 */
const RECORDER = [
	'global MUTATION_REACHED := Map(), MUTATION_TEST := 0, MUTATION_FILE := EnvGet("ERGOPTI_MUTATION_REACHED")',
	`${RECEIVER}(Id) {`,
	'\tMUTATION_REACHED[Id] := true',
	'}',
	'MutationWrite(Where) {',
	'\tglobal MUTATION_REACHED',
	'\tLines := ""',
	'\tfor Id in MUTATION_REACHED',
	'\t\tLines .= Where . "`t" . Id . "`n"',
	'\tMUTATION_REACHED := Map()',
	'\tif (Lines != "")',
	'\t\tFileAppend(Lines, MUTATION_FILE, "UTF-8-RAW")',
	'}',
	'MutationNextTest(*) {',
	'\tglobal MUTATION_TEST',
	'\tMutationWrite(MUTATION_TEST ? MUTATION_TEST : "loading")',
	'\tMUTATION_TEST += 1',
	'}',
	''
].join('\n');
const HOOK = 'TEST_STATE_PUT_BACK := ProcessStatePutBack';
const TEST_INCLUDE = /^#Include (\S+)$/gm;

/** Adds the recorder to a runner. */
function recording(runner) {
	if (!runner.includes(HOOK)) throw new Error('run_all.ahk no longer puts the state back per test');
	const each = `TEST_STATE_PUT_BACK := (*) => (MutationNextTest(), ProcessStatePutBack())\nOnExit(MutationNextTest)`;
	const text = runner
		.replace(/^\uFEFF/, '')
		.replace(HOOK, each)
		.replace(TEST_INCLUDE, (line, file) =>
			isTest(file) ? `MutationWrite("loading")\n${line}\nMutationWrite("${file}")` : line
		);
	return `\uFEFF${RECORDER}${text}`;
}

/**
 * Reads what a recording runner wrote.
 * @param {string} log Its lines.
 * @returns {{tests: Map<number, number[]>, files: Map<string, number[]>, loading: number[]}}
 *   The functions entered by each test ordinal, by each test file as it loaded,
 *   and by the rest of the script as it loaded.
 */
function readReached(log) {
	const tests = new Map();
	const files = new Map();
	const loading = [];
	for (const line of log.split('\n').filter(Boolean)) {
		const [where, id] = line.split('\t');
		if (where === 'loading') loading.push(Number(id));
		else {
			const [map, key] = /^\d+$/.test(where) ? [tests, Number(where)] : [files, where];
			map.set(key, [...(map.get(key) || []), Number(id)]);
		}
	}
	return { tests, files, loading };
}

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

/**
 * Reads the logs of one run.
 * @param {string} folder Where the runner and its child scripts wrote.
 * @param {string} name The runner's own log.
 * @returns {{reached: object, outside: number[]}} What readReached says of the
 *   runner's log, and the functions the child scripts entered.
 */
function readLogs(folder, name) {
	const read = (file) => fs.readFileSync(path.join(folder, file), 'utf8');
	const files = fs.readdirSync(folder);
	const outside = files
		.filter((file) => file.startsWith(`${name}${CHILD_LOG}`))
		.flatMap((file) => read(file).split('\n').filter(Boolean).map(Number));
	return { reached: readReached(files.includes(name) ? read(name) : ''), outside };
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
				wanted.every((source) => isOf(this.cache.get(pair(file, source)), tests, source.hash))
			);
		};
		const left = files.filter((file) => !known(file));
		// What the driver enters as it loads is the same beside every test: one is enough.
		const fresh = (source) => (file) =>
			left.includes(file) || this.cache.get(pair(file, source)).hash === source.hash;
		if (!wanted.every((source) => files.some(fresh(source)))) left.push(files[0]);
		if (left.length > 0)
			await this.fill(left, every, (file, tests, loading) => {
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
		for (const file of files) {
			const tests = this.cache.get(own(file)).map((test) => ({ ...test, file }));
			this.all.push(...tests);
			for (const test of this.cache.get(`${own(file)}:failing`) || []) {
				console.log(`  windows: ${file}: « ${test} » fails without any mutant and judges nothing`);
				this.noteRed(file, test);
			}
			for (const source of wanted) {
				const shared = this.cache.get(pair(file, source));
				if (shared.hash === source.hash) this.read(source, tests, shared);
			}
		}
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
				const { tests, loading } = await this.run(batch, worker);
				for (const file of batch) keep(file, tests, loading);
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
		return { tests, loading: [...loading] };
	}

	/** Runs each file of a batch alone, so that what a child enters names its own file. */
	async runApart(batch, worker) {
		const parts = [];
		for (const file of batch) parts.push(await this.run([file], worker));
		return {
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
	instrument,
	readLogs,
	readReached,
	recording,
	share
};
