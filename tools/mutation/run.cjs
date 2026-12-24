// tools/mutation/run.cjs

/**
 * ==============================================================================
 * MODULE: Driver Mutation Testing
 * DESCRIPTION:
 * Changes the Lua and AutoHotkey code of a module, or a Node script of the
 * tools, one small piece at a time and requires the unit tests to notice each
 * change. The other JavaScript and TypeScript modules use Stryker; this command
 * covers what it does not know or judges too slowly, with the same rule: 100 %.
 *
 * FEATURES & RATIONALE:
 * 1. Verdicts are kept in .mutation-cache/ and reused while the source file and
 *    the tests that gave them are unchanged, so a run after a new test only
 *    replays what that test can change.
 * 2. A mutant several lanes run (shared Lua) is killed by any one of them.
 * 3. A sample, a shard, a file or a budget never counts as the module's score:
 *    the summary says how many mutants were left out, and the run fails.
 *
 * USAGE:
 *   node run.cjs modules/<name>.mutation.json
 *       [--file=<repository path or glob>] [--sample=<count>] [--shard=<i>/<n>]
 *       [--workers=<count>] [--budget=<seconds>] [--report=<json>] [--list]
 *       [--check-ceiling=<seconds>] (node lane: leave out the longer checks)
 * Exit: 0 at 100 %, 1 below, 2 usage or host error.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { readConfig } = require('./config.cjs');
const { listMutants, applyMutant } = require('./mutants.cjs');
const { treeFiles, openSandboxes, twins } = require('./sandbox.cjs');
const { openLuaLane } = require('./lua-lane.cjs');
const { openNodeLane } = require('./node-lane.cjs');
const { listNodeMutants } = require('./node-mutants.cjs');

const CACHE_DIR = path.join(REPO_ROOT, '.mutation-cache');
const LOAD_BATCH = 400;
const LISTERS = {
	'.lua': (source) => listMutants(source, 'lua'),
	'.ahk': (source) => listMutants(source, 'ahk'),
	'.cjs': listNodeMutants,
	'.mjs': listNodeMutants,
	'.js': listNodeMutants
};
const PROGRESS_MS = 30000;
const DEAD = ['killed', 'timeout'];
const ALIVE = ['survived', 'uncovered'];
const REPORTED = ['file', 'line', 'state', 'operator', 'original', 'replacement', 'unrun'];
const REPORTED_TESTS = 10;
const digest = (value) => createHash('sha256').update(value).digest('hex');

/** Parses the command line. */
function parseArguments(argv) {
	const options = { workers: os.availableParallelism(), config: null };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (!argument.startsWith('--') && !options.config) options.config = argument;
		else if (['--file', '--report'].includes(name) && value) options[name.slice(2)] = value;
		else if (
			['--sample', '--workers', '--budget', '--check-ceiling'].includes(name) &&
			/^[1-9]\d*$/.test(value)
		)
			options[name.slice(2)] = Number(value);
		else if (name === '--shard' && /^[1-9]\d*\/[1-9]\d*$/.test(value))
			options.shard = value.split('/').map(Number);
		else if (argument === '--list') options.list = true;
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.config) throw new Error('name a <name>.mutation.json file');
	return options;
}

/** The verdicts of earlier runs: one append-only file per configuration. */
function openCache(name) {
	fs.mkdirSync(CACHE_DIR, { recursive: true });
	const file = path.join(CACHE_DIR, `${digest(name).slice(0, 16)}.jsonl`);
	const entries = new Map();
	if (fs.existsSync(file))
		for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
			// A killed run can leave its last line unfinished.
			if (!line.endsWith('}')) continue;
			const { key, value } = JSON.parse(line);
			entries.set(key, value);
		}
	return {
		get: (key) => entries.get(key),
		set(key, value) {
			entries.set(key, value);
			fs.appendFileSync(file, `${JSON.stringify({ key, value })}\n`);
		}
	};
}

/** Runs a job per item over the workers. */
function pool(workers) {
	return async (items, job) => {
		let next = 0;
		await Promise.all(
			Array.from({ length: workers }, async (_, worker) => {
				while (next < items.length) await job(items[next++], worker);
			})
		);
	};
}

/** Lists the mutants of every file the targets name, one entry per mutant and its lanes. */
function collect(config, files, options) {
	const chosen = new Map();
	for (const target of config.targets)
		for (const file of files.filter(target.mutate)) {
			if (options.file && !path.posix.matchesGlob(file, options.file)) continue;
			chosen.set(file, [...(chosen.get(file) || []), target.lane]);
		}
	if (chosen.size === 0) throw new Error('the configuration mutates no file');
	let mutants = [];
	for (const [file, lanes] of chosen) {
		const source = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
		const list = LISTERS[path.extname(file)];
		if (!list) throw new Error(`${file}: only Lua, AutoHotkey and Node scripts are mutated here`);
		const lines = source.split('\n');
		const paths = twins(file, files);
		const hash = digest(source).slice(0, 16);
		for (const mutant of list(source))
			mutants.push({
				...mutant,
				file,
				lanes,
				paths,
				source,
				hash,
				text: lines[mutant.line - 1].trim()
			});
	}
	const total = mutants.length;
	if (options.shard)
		mutants = mutants.filter((_, index) => index % options.shard[1] === options.shard[0] - 1);
	if (options.sample && options.sample < mutants.length) {
		const step = mutants.length / options.sample;
		mutants = Array.from(
			{ length: options.sample },
			(_, index) => mutants[Math.floor(index * step)]
		);
	}
	return { mutants, total };
}

/** Reuses the verdicts still valid and returns the mutants left to run. */
function pending(name, lane, mutants, cache) {
	const same = (list) => list.every(([file, hash]) => lane.hashOf(file) === hash);
	const todo = [];
	for (const mutant of mutants) {
		if (!mutant.lanes.includes(name) || DEAD.includes(mutant.state)) continue;
		const tests = lane.select(mutant.paths, mutant);
		const id = `${name}:${mutant.file}:${mutant.hash}:${mutant.start}:${mutant.end}:${mutant.replacement}`;
		const known = cache.get(id);
		// A new test may kill a survivor, so its whole selection must be the same.
		const complete = known?.state !== 'survived' || known.tests.length === tests.length;
		if (known && same(known.tests) && complete)
			Object.assign(mutant, { state: known.state, tests });
		else if (tests.length > 0) todo.push({ mutant, tests, id });
		else mutant.state = mutant.state || 'uncovered';
	}
	return todo;
}

/** Runs one mutant in a worker's sandbox and restores the source. */
async function judge(lane, { mutant, tests }, worker, root) {
	if (lane.judgeMutant) return lane.judgeMutant(worker, mutant, tests);
	const expected = lane.baseline && (await lane.baseline(worker, tests));
	const write = (text) => {
		for (const file of mutant.paths) fs.writeFileSync(path.join(root, file), text);
	};
	write(applyMutant(mutant.source, mutant));
	try {
		return await lane.judge(worker, tests, expected);
	} finally {
		write(mutant.source);
	}
}

/** Judges every mutant in one lane, skipping those an earlier lane killed. */
async function runLane(name, lane, mutants, { cache, roots, each, deadline }) {
	const todo = pending(name, lane, mutants, cache);
	for (let index = 0; index < todo.length; index += LOAD_BATCH) {
		const batch = todo.slice(index, index + LOAD_BATCH);
		const loads = lane.loads(batch.map(({ mutant }) => applyMutant(mutant.source, mutant)));
		batch.forEach((job, at) => (job.loads = loads[at]));
	}
	let done = 0;
	let told = Date.now();
	await each(todo, async (job, worker) => {
		const { mutant, id } = job;
		if (deadline && Date.now() > deadline) mutant.state = mutant.state || 'not run';
		else if (!job.loads) mutant.state = 'invalid';
		else {
			const { state, tests } = await judge(lane, job, worker, roots[worker]);
			Object.assign(mutant, { state, tests });
			cache.set(id, { state, tests: tests.map((file) => [file, lane.hashOf(file)]) });
			done += 1;
		}
		if (Date.now() - told > PROGRESS_MS) {
			told = Date.now();
			console.log(`  ${name}: ${done} of ${todo.length} mutants run`);
		}
	});
}

/** Takes the listed equivalents out of the survivors and names the stale entries. */
function acceptEquivalents(mutants, equivalents) {
	const used = new Set();
	for (const mutant of mutants) {
		if (!ALIVE.includes(mutant.state)) continue;
		const index = equivalents.findIndex(
			(entry) =>
				entry.file === mutant.file &&
				entry.source === mutant.text &&
				entry.original === mutant.original &&
				entry.replacement === mutant.replacement
		);
		if (index === -1) continue;
		used.add(index);
		mutant.state = 'equivalent';
	}
	return equivalents.filter((_, index) => !used.has(index));
}

/** The share of the judged mutants the tests killed, or null when none was judged. */
function score(counts) {
	const sum = (states) => states.reduce((total, state) => total + (counts[state] || 0), 0);
	const judged = sum(DEAD) + sum(ALIVE);
	return judged === 0 ? null : (100 * sum(DEAD)) / judged;
}

/** Counts mutants by state. */
function countStates(mutants) {
	const counts = {};
	for (const { state } of mutants) counts[state] = (counts[state] || 0) + 1;
	return counts;
}

/** Prints the surviving mutants, one per line. */
function printSurvivors(alive) {
	const short = (text) => text.replace(/\s+/g, ' ').slice(0, 70);
	for (const mutant of alive)
		console.log(
			`${mutant.state.toUpperCase().padEnd(9)} ${mutant.file}:${mutant.line} ${mutant.operator}: ` +
				`${short(mutant.original)} -> ${short(mutant.replacement) || '(removed)'}` +
				(mutant.unrun?.length ? ` [${mutant.unrun.length} checks not run]` : '')
		);
}

/** Prints the survivors and the score of each file, and writes the JSON report. */
function report(mutants, total, stale, options) {
	const alive = mutants.filter(({ state }) => ALIVE.includes(state));
	printSurvivors(alive);
	const percent = (value) => (value === null ? 'n/a' : `${value.toFixed(2)} %`);
	const files = {};
	for (const file of new Set(mutants.map((mutant) => mutant.file)))
		files[file] = countStates(mutants.filter((mutant) => mutant.file === file));
	console.log('');
	for (const [file, counts] of Object.entries(files))
		console.log(`${percent(score(counts)).padStart(8)}  ${file}  ${JSON.stringify(counts)}`);
	for (const entry of stale)
		console.log(`STALE equivalent: ${entry.file}: ${entry.original} -> ${entry.replacement}`);
	const states = countStates(mutants);
	const left = total - mutants.length + (states['not run'] || 0);
	const value = score(states);
	console.log(
		`\nMutation score ${percent(value)} over ${mutants.length} of ${total} mutants ` +
			`${JSON.stringify(states)}${left ? `; ${left} left out` : ''}`
	);
	const partly = alive.filter(({ unrun }) => unrun?.length);
	if (partly.length > 0) {
		console.log(`${partly.length} survivors were judged without these checks:`);
		for (const check of new Set(partly.flatMap(({ unrun }) => unrun))) console.log(`  ${check}`);
	}
	if (options.report) {
		const survivors = alive.map(({ text, tests, ...mutant }) => ({
			...Object.fromEntries(REPORTED.map((key) => [key, mutant[key]])),
			source: text,
			tests: (tests || []).slice(0, REPORTED_TESTS)
		}));
		const content = { score: value, total, left, states, files, survivors };
		fs.writeFileSync(options.report, JSON.stringify(content, null, '\t'));
	}
	return alive.length === 0 && left === 0 && stale.length === 0 && value !== null ? 0 : 1;
}

/** Opens one lane over the sandboxes. */
function openLane(name, { config, files, mutants, options, sandboxes, cache, each }) {
	const own = config.targets.filter(({ lane }) => lane === name);
	const tests = (file) => own.some((target) => target.tests(file));
	const { roots } = sandboxes;
	// Wine is asked for only by a module that mutates AutoHotkey.
	if (name === 'windows') return require('./ahk-lane.cjs').openAhkLane({ tests, roots });
	if (name !== 'node') return openLuaLane({ driver: name, tests, files, roots, cache, each });
	const chosen = mutants.filter(({ lanes }) => lanes.includes(name));
	const mutated = [...new Set(chosen.map(({ file }) => file))];
	const ceiling = options['check-ceiling'];
	// What a check executes is the same whichever configuration asks.
	const coverage = openCache('node-coverage');
	return openNodeLane({ tests, mutated, files, roots, coverage, each, ceiling });
}

async function main() {
	const options = parseArguments(process.argv.slice(2));
	const config = readConfig(options.config);
	const files = treeFiles();
	const { mutants, total } = collect(config, files, options);
	console.log(`${total} mutants listed, ${mutants.length} to judge`);
	if (options.list) return 0;
	const sandboxes = openSandboxes(options.workers, files);
	const interrupt = () => {
		sandboxes.dispose();
		process.exit(130);
	};
	for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.once(signal, interrupt);
	const cache = openCache(config.file);
	const each = pool(options.workers);
	const context = {
		cache,
		each,
		roots: sandboxes.roots,
		deadline: options.budget ? Date.now() + options.budget * 1000 : null
	};
	try {
		for (const name of new Set(mutants.flatMap(({ lanes }) => lanes))) {
			const lane = await openLane(name, {
				config,
				files,
				mutants,
				options,
				sandboxes,
				cache,
				each
			});
			try {
				await runLane(name, lane, mutants, context);
				lane.annotate?.(mutants.filter(({ lanes }) => lanes.includes(name)));
			} finally {
				lane.dispose();
			}
		}
	} finally {
		sandboxes.dispose();
	}
	const partial = options.file || options.sample || options.shard || options.budget;
	const stale = acceptEquivalents(mutants, config.equivalents);
	return report(mutants, total, partial ? [] : stale, options);
}

main().then(
	(code) => process.exit(code),
	(error) => {
		console.error(`mutation: ${error.stack}`);
		process.exit(2);
	}
);
