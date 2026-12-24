// tools/mutation/run.cjs

/**
 * ==============================================================================
 * MODULE: Driver Mutation Testing
 * DESCRIPTION:
 * Changes the Lua and AutoHotkey code of a module one small piece at a time and
 * requires the driver's unit tests to notice each change. JavaScript and
 * TypeScript modules use Stryker; this command covers the two languages it
 * does not know, with the same rule: 100 %.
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
 *   node tools/mutation/run.cjs tools/mutation/modules/<name>.mutation.json
 *       [--file=<repository path or glob>] [--sample=<count>] [--shard=<i>/<n>]
 *       [--workers=<count>] [--budget=<seconds>] [--report=<json>] [--list]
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

const CACHE_DIR = path.join(REPO_ROOT, '.mutation-cache');
const LOAD_BATCH = 400;
const PROGRESS_MS = 30000;
const digest = (value) => createHash('sha256').update(value).digest('hex');

/** Parses the command line. */
function parseArguments(argv) {
	const options = { workers: os.availableParallelism(), config: null };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (!argument.startsWith('--') && !options.config) options.config = argument;
		else if (['--file', '--report'].includes(name) && value) options[name.slice(2)] = value;
		else if (['--sample', '--workers', '--budget'].includes(name) && /^[1-9]\d*$/.test(value))
			options[name.slice(2)] = Number(value);
		else if (name === '--shard' && /^[1-9]\d*\/[1-9]\d*$/.test(value))
			options.shard = value.split('/').map(Number);
		else if (argument === '--list') options.list = true;
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.config) throw new Error('name a tools/mutation/modules/<name>.mutation.json file');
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
		const language = { '.lua': 'lua', '.ahk': 'ahk' }[path.extname(file)];
		if (!language) throw new Error(`${file}: only Lua and AutoHotkey are mutated here`);
		const lines = source.split('\n');
		const paths = twins(file, files);
		const hash = digest(source).slice(0, 16);
		for (const mutant of listMutants(source, language))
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

/** Judges every mutant in one lane, skipping those an earlier lane killed. */
async function runLane(name, lane, mutants, context) {
	const { cache, roots, each, deadline } = context;
	const waiting = mutants.filter(
		(mutant) => mutant.lanes.includes(name) && !['killed', 'timeout'].includes(mutant.state)
	);
	const todo = [];
	for (const mutant of waiting) {
		const tests = lane.select(mutant.paths, mutant);
		const id = `${name}:${mutant.file}:${mutant.hash}:${mutant.start}:${mutant.end}:${mutant.replacement}`;
		const known = cache.get(id);
		const same = (list) => list.every(([file, hash]) => lane.hashOf(file) === hash);
		if (
			known &&
			same(known.tests) &&
			(known.state !== 'survived' || known.tests.length === tests.length)
		)
			mutant.state = known.state;
		else if (tests.length === 0) mutant.state = mutant.state || 'uncovered';
		else todo.push({ mutant, tests, id });
		if (known?.state === 'survived' && mutant.state === 'survived') mutant.tests = tests;
	}
	for (let index = 0; index < todo.length; index += LOAD_BATCH) {
		const batch = todo.slice(index, index + LOAD_BATCH);
		const loads = lane.loads(batch.map(({ mutant }) => applyMutant(mutant.source, mutant)));
		batch.forEach((job, at) => (job.loads = loads[at]));
	}
	let done = 0;
	let told = Date.now();
	await each(todo, async (job, worker) => {
		const { mutant, tests, id } = job;
		if (deadline && Date.now() > deadline) {
			mutant.state = mutant.state || 'not run';
			return;
		}
		if (!job.loads) {
			mutant.state = 'invalid';
			return;
		}
		const expected = lane.baseline && (await lane.baseline(worker, tests));
		const text = applyMutant(mutant.source, mutant);
		for (const file of mutant.paths) fs.writeFileSync(path.join(roots[worker], file), text);
		let verdict;
		try {
			verdict = await lane.judge(worker, tests, expected);
		} finally {
			for (const file of mutant.paths)
				fs.writeFileSync(path.join(roots[worker], file), mutant.source);
		}
		mutant.state = verdict.state;
		mutant.tests = verdict.tests;
		cache.set(id, {
			state: verdict.state,
			tests: verdict.tests.map((file) => [file, lane.hashOf(file)])
		});
		done += 1;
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
		if (!['survived', 'uncovered'].includes(mutant.state)) continue;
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

/** Prints the survivors and the score of each file. */
function report(mutants, total, stale, options) {
	const files = new Map();
	for (const mutant of mutants) {
		const counts = files.get(mutant.file) || {};
		counts[mutant.state] = (counts[mutant.state] || 0) + 1;
		files.set(mutant.file, counts);
	}
	const alive = mutants.filter(({ state }) => ['survived', 'uncovered'].includes(state));
	const short = (text) => text.replace(/\s+/g, ' ').slice(0, 70);
	for (const mutant of alive)
		console.log(
			`${mutant.state === 'survived' ? 'SURVIVED ' : 'UNCOVERED'} ${mutant.file}:${mutant.line} ` +
				`${mutant.operator}: ${short(mutant.original)} -> ${short(mutant.replacement) || '(removed)'}`
		);
	const score = (counts) => {
		const dead = (counts.killed || 0) + (counts.timeout || 0);
		const judged = dead + (counts.survived || 0) + (counts.uncovered || 0);
		return judged === 0 ? null : (100 * dead) / judged;
	};
	const sum = {};
	console.log('');
	for (const [file, counts] of files) {
		for (const [state, count] of Object.entries(counts)) sum[state] = (sum[state] || 0) + count;
		const value = score(counts);
		console.log(
			`${value === null ? '   n/a' : value.toFixed(2).padStart(6)} %  ${file}  ${JSON.stringify(counts)}`
		);
	}
	for (const entry of stale)
		console.log(`STALE equivalent: ${entry.file}: ${entry.original} -> ${entry.replacement}`);
	const left = total - mutants.length + (sum['not run'] || 0);
	const value = score(sum);
	console.log(
		`\nMutation score ${value === null ? 'n/a' : `${value.toFixed(2)} %`} over ${mutants.length} of ${total} ` +
			`mutants ${JSON.stringify(sum)}${left ? `; ${left} left out` : ''}`
	);
	if (options.report)
		fs.writeFileSync(
			options.report,
			JSON.stringify(
				{
					score: value,
					total,
					left,
					states: sum,
					files: Object.fromEntries(files),
					survivors: alive.map(
						({ file, line, operator, original, replacement, state, text, tests }) => ({
							file,
							line,
							state,
							operator,
							source: text,
							original,
							replacement,
							tests: (tests || []).slice(0, 10)
						})
					)
				},
				null,
				'\t'
			)
		);
	return alive.length === 0 && left === 0 && stale.length === 0 && value !== null ? 0 : 1;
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
			const own = config.targets.filter(({ lane }) => lane === name);
			const tests = (file) => own.some((target) => target.tests(file));
			// Wine is asked for only by a module that mutates AutoHotkey.
			const lane =
				name === 'windows'
					? await require('./ahk-lane.cjs').openAhkLane({ tests, roots: sandboxes.roots })
					: await openLuaLane({ driver: name, tests, files, roots: sandboxes.roots, cache, each });
			try {
				await runLane(name, lane, mutants, context);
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
