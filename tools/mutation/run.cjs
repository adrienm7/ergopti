// tools/mutation/run.cjs

/**
 * ==============================================================================
 * MODULE: Driver Mutation Testing
 * DESCRIPTION:
 * Changes the Lua, AutoHotkey, Python, Go or Swift code of a module, or a Node script
 * of the tools, one small piece at a time and requires the unit tests to notice
 * each change. The other JavaScript and TypeScript modules use Stryker; this
 * command covers what it does not know or judges too slowly, with the same
 * rule: 100 %.
 *
 * FEATURES & RATIONALE:
 * 1. Verdicts are kept in .mutation-cache/ and reused while the source file and
 *    the tests that gave them are unchanged, so a run after a new test only
 *    replays what that test can change. Another file of the driver those tests run
 *    through may have changed since: every run, the final one included, keeps such
 *    verdicts and says how many it kept. Without .mutation-cache/ all are judged again.
 * 2. A mutant several lanes run (shared Lua) is killed by any one of them.
 * 3. A sample, a shard, a file or a budget never counts as the module's score:
 *    the summary says how many mutants were left out, and the run fails.
 * 4. A mutant some test that could kill it never judged is no survivor: it is
 *    « not judged », named with the number of those tests, and the run fails.
 * 5. A mutant listed as equivalent is not run again (equivalents.cjs): the summary
 *    counts those, and only a run with --check-equivalents, which judges them all
 *    and names the stale entries, can be the module's final one. A run of some files
 *    names the stale entries of these files only.
 * 6. An equivalent entry that names several mutants holds only if all of them
 *    survive: one kill refuses it and fails the run, naming the « occurrence » to
 *    write instead, and the summary counts such entries (equivalents.cjs).
 *
 * USAGE:
 *   node run.cjs modules/<name>.mutation.json
 *       [--file=<repository path or glob>] [--sample=<count>] [--shard=<i>/<n>]
 *       [--workers=<count>] [--budget=<seconds>] [--report=<json>] [--list]
 *       [--quick] (AutoHotkey lane: leave out the tests that only load beside a mutant)
 *       [--mutant-budget=<seconds>] (AutoHotkey lane: a mutant still alive after this
 *       time of tests is not judged further; the summary counts those by file)
 *       [--check-equivalents] (judge the listed equivalents too)
 *       [--rejudge-unnamed] (AutoHotkey lane: judge again the kept kills that name
 *       no test and were not replayed by a batch; the other kept verdicts stay)
 *       [--rejudge-doubtful=<file>] (the other lanes: judge again the kept kills no
 *       second run confirmed that came from a time limit or from a test the file names,
 *       one repository path or check name a line; the other kept verdicts stay)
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
const { blindWarning } = require('./blind-sources.cjs');
const { openCache } = require('./cache.cjs');
const { readConfig } = require('./config.cjs');
const {
	acceptEquivalents,
	judgeBroadEntry,
	leaveOutEquivalents,
	nameEquivalents,
	NOT_RERUN,
	UNPROVEN
} = require('./equivalents.cjs');
const { LISTERS, openLane } = require('./lanes.cjs');
const { applyMutant } = require('./mutants.cjs');
const { treeFiles, openSandboxes, twins } = require('./sandbox.cjs');
const { cappedByFile, DEAD, OTHER_SYSTEM, pending } = require('./verdicts.cjs');

const CACHE_DIR = path.join(REPO_ROOT, '.mutation-cache');
const LOAD_BATCH = 400;
const PROGRESS_MS = 30000;
const ALIVE = ['survived', 'uncovered'];
const UNJUDGED = 'not judged';
const REPORTED = [
	'file',
	'line',
	'state',
	'operator',
	'original',
	'replacement',
	'unrun',
	'left',
	'occurrence'
];
const REPORTED_TESTS = 10;
const digest = (value) => createHash('sha256').update(value).digest('hex');

/** Parses the command line. */
function parseArguments(argv) {
	const options = { workers: os.availableParallelism(), config: null };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (!argument.startsWith('--') && !options.config) options.config = argument;
		else if (['--file', '--report', '--rejudge-doubtful'].includes(name) && value)
			options[name.slice(2)] = value;
		else if (
			['--sample', '--workers', '--budget', '--mutant-budget', '--check-ceiling'].includes(name) &&
			/^[1-9]\d*$/.test(value)
		)
			options[name.slice(2)] = Number(value);
		else if (name === '--shard' && /^[1-9]\d*\/[1-9]\d*$/.test(value))
			options.shard = value.split('/').map(Number);
		else if (['--list', '--quick', '--check-equivalents', '--rejudge-unnamed'].includes(argument))
			options[argument.slice(2)] = true;
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.config) throw new Error('name a <name>.mutation.json file');
	return options;
}

/** The names a file lists, one a line. */
const namesIn = (file) => new Set(fs.readFileSync(file, 'utf8').split(/\r?\n/).filter(Boolean));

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
		if (!list) throw new Error(`${file}: no lane mutates this language`);
		const lines = source.split('\n');
		const paths = twins(file, files);
		const hash = digest(source).slice(0, 16);
		for (const mutant of list(source, file))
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
	const broad = nameEquivalents(mutants, config.equivalents);
	if (!options['check-equivalents']) leaveOutEquivalents(mutants);
	const total = mutants.length;
	if (options.shard)
		mutants = mutants.filter((_, index) => index % options.shard[1] === options.shard[0] - 1);
	if (options.sample) {
		const length = Math.min(options.sample, mutants.length);
		const step = mutants.length / length;
		mutants = Array.from({ length }, (_, index) => mutants[Math.floor(index * step)]);
	}
	return { mutants, total, broad };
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
		return await lane.judge(worker, tests, expected, mutant);
	} finally {
		write(mutant.source);
	}
}

/**
 * Judges what the lane can judge many at a time, and returns the mutants left.
 * A survivor is judged again alone: what a process computes once, such as a
 * table, was computed before the batch turned the mutant on. A quick run keeps
 * to its likeliest tests there: such a verdict is reported but never kept.
 */
async function settle(name, lane, todo, { cache, deadline }) {
	if (!lane.settle) return todo;
	const settled = new Set();
	let told = Date.now();
	const record = (job, state, left, killer, named) => {
		const { mutant, id, tests } = job;
		if (state === 'survived') return;
		settled.add(job);
		Object.assign(mutant, { state, tests, left, capped: state === UNJUDGED, killer: named });
		if (state === 'killed') {
			const judges = killer ? [killer] : tests.map((file) => [file, lane.hashOf(file)]);
			cache.judged(id, state, judges, named);
		}
		if (Date.now() - told > PROGRESS_MS) {
			told = Date.now();
			console.log(`  ${name}: ${settled.size} of ${todo.length} mutants settled in batches`);
		}
	};
	await lane.settle(todo, record, deadline);
	return todo.filter((job) => !settled.has(job));
}

/** Judges every mutant in one lane, skipping those an earlier lane killed. */
async function runLane(name, lane, mutants, context) {
	const { cache, roots, each, deadline, quick, rejudge, unsteady } = context;
	const open = pending(name, lane, mutants, cache, rejudge, unsteady);
	const todo = await settle(name, lane, open, context);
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
			const verdict = await judge(lane, job, worker, roots[worker]);
			const { state, tests, left, capped, killers, killer } = verdict;
			Object.assign(mutant, { state, tests, left, capped, killer });
			// The other tests can still kill what a quick look let live.
			if (state !== UNJUDGED && (!quick || state !== 'survived')) {
				const judges = killers || tests.map((file) => [file, lane.hashOf(file)]);
				cache.judged(id, state, judges, killer, lane.confirms && DEAD.includes(state));
			}
			done += 1;
		}
		if (Date.now() - told > PROGRESS_MS) {
			told = Date.now();
			console.log(`  ${name}: ${done} of ${todo.length} mutants run`);
		}
	});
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
				(mutant.unrun?.length ? ` [${mutant.unrun.length} checks not run]` : '') +
				(mutant.left ? ` [${mutant.left} tests not run]` : '')
		);
}

/** Names the test of each kill that has one, and counts the AutoHotkey kills without. */
function printKills(mutants) {
	const dead = mutants.filter(({ state }) => DEAD.includes(state));
	for (const { file, line, operator, killer } of dead.filter(({ killer }) => killer))
		console.log(`KILLED    ${file}:${line} ${operator} by ${killer.file} « ${killer.test} »`);
	const unnamed = dead.filter(({ lanes, killer }) => lanes.includes('windows') && !killer);
	if (unnamed.length > 0)
		console.log(
			`${unnamed.length} kept AutoHotkey kill(s) name no test: --rejudge-unnamed judges again ` +
				'those no batch replayed'
		);
}

/** Says what the verdicts leave open: those of earlier runs, equivalents not judged again, checks not run. */
function printDoubts(alive, unchecked, kept, alleged) {
	if (alleged > 0)
		console.log(
			`${alleged} kept kill(s) come from one failure no second run confirmed: --rejudge-doubtful=<file> ` +
				'judges again those of a time limit and of the tests the file names'
		);
	if (kept > 0)
		console.log(
			`${kept} verdicts were kept from earlier runs: their source and the tests that gave them are the same, other code these run through may not be`
		);
	if (unchecked > 0)
		console.log(
			`${unchecked} listed equivalents were not re-run: --check-equivalents judges them, and the final run needs it`
		);
	const partly = alive.filter(({ unrun }) => unrun?.length);
	if (partly.length > 0) {
		console.log(`${partly.length} survivors were judged without these checks:`);
		for (const check of new Set(partly.flatMap(({ unrun }) => unrun))) console.log(`  ${check}`);
	}
}

/** Names the files built for another system, which only a run there judges. */
function printElsewhere(mutants) {
	const files = mutants.filter(({ state }) => state === OTHER_SYSTEM).map(({ file }) => file);
	if (files.length > 0)
		console.log(
			`${files.length} mutant(s) are in files built for another system, to judge there: ` +
				[...new Set(files)].join(', ')
		);
}

/** The mutants of a broad entry, as an entry would name each. */
const places = (mutants) =>
	mutants.map(({ occurrence, line }) => `${occurrence} (line ${line})`).join(', ');

/** « occurrence 2 (line 4) is … », agreeing with their number. */
const placed = (mutants, what) =>
	`occurrence ${places(mutants)} ${mutants.length > 1 ? 'are' : 'is'} ${what}`;

/**
 * Says which broad entries the run refuses or could not prove, and how many the
 * list still holds. An entry none of whose mutants survived unproven is silent:
 * nothing passed on its word.
 */
function printBroad(broad) {
	for (const { entry, verdict, killed, survived, unjudged } of broad) {
		const { file, source, original, replacement } = entry;
		const named = `${file}: ${original} -> ${replacement} in « ${source} »`;
		if (verdict === 'refused') {
			const open = survived.length + unjudged.length > 0;
			const remedy = open
				? `name by « occurrence »: ${places(survived) || 'none yet'}` +
					(unjudged.length ? `; ${placed(unjudged, 'not judged')}` : '')
				: 'remove the entry';
			console.log(`REFUSED equivalent: ${named}: ${placed(killed, 'killed')}; ${remedy}`);
		} else if (verdict === 'unproven' && survived.length > 0)
			console.log(`UNPROVEN equivalent: ${named}: ${placed(unjudged, 'not judged')} in this run`);
	}
	if (broad.length > 0)
		console.log(
			`${broad.length} equivalent entries name several mutants (no « occurrence »): ` +
				'each holds only while all of its mutants survive'
		);
}

/** A broad entry as the JSON report names it. */
const refusal = ({ entry, killed, survived, unjudged }) => {
	const numbers = (mutants) => mutants.map(({ occurrence }) => occurrence);
	const { file, source, original, replacement } = entry;
	const places = {
		killed: numbers(killed),
		survived: numbers(survived),
		unjudged: numbers(unjudged)
	};
	return { file, source, original, replacement, ...places };
};

/** Prints the survivors and the score of each file, and writes the JSON report. */
function report({ mutants, total, stale, broad }, options) {
	const alive = mutants.filter(({ state }) => ALIVE.includes(state));
	const unjudged = mutants.filter(({ state }) => state === UNJUDGED);
	printKills(mutants);
	printSurvivors([...alive, ...unjudged]);
	const percent = (value) => (value === null ? 'n/a' : `${value.toFixed(2)} %`);
	const files = {};
	for (const file of new Set(mutants.map((mutant) => mutant.file)))
		files[file] = countStates(mutants.filter((mutant) => mutant.file === file));
	console.log('');
	for (const [file, counts] of Object.entries(files))
		console.log(`${percent(score(counts)).padStart(8)}  ${file}  ${JSON.stringify(counts)}`);
	for (const entry of stale)
		console.log(`STALE equivalent: ${entry.file}: ${entry.original} -> ${entry.replacement}`);
	printBroad(broad);
	const refused = broad.filter(({ verdict }) => verdict === 'refused');
	const states = countStates(mutants);
	const left =
		total - mutants.length + (states['not run'] || 0) + unjudged.length + (states[UNPROVEN] || 0);
	const unchecked = states[NOT_RERUN] || 0;
	const value = score(states);
	console.log(
		`\nMutation score ${percent(value)} over ${mutants.length} of ${total} mutants ` +
			`${JSON.stringify(states)}${left ? `; ${left} left out` : ''}`
	);
	const kept = mutants.filter((mutant) => mutant.kept).length;
	const alleged = mutants.filter((mutant) => mutant.alleged).length;
	printDoubts(alive, unchecked, kept, alleged);
	cappedByFile(unjudged).forEach((line) => console.log(line));
	printElsewhere(mutants);
	if (options.report) {
		const named = ({ text, tests, ...mutant }) => ({
			...Object.fromEntries(REPORTED.map((key) => [key, mutant[key]])),
			source: text,
			tests: (tests || []).slice(0, REPORTED_TESTS)
		});
		const killed = mutants
			.filter(({ killer }) => killer)
			.map((mutant) => ({ ...named(mutant), killer: mutant.killer }));
		const lists = { survivors: alive.map(named), unjudged: unjudged.map(named), killed };
		const entries = { broad: broad.length, refused: refused.map(refusal) };
		const content = { score: value, total, left, kept, states, files, ...entries, ...lists };
		fs.writeFileSync(options.report, JSON.stringify(content, null, '\t'));
	}
	const whole = left === 0 && unchecked === 0;
	const listed = stale.length === 0 && refused.length === 0;
	return alive.length === 0 && whole && listed && value !== null ? 0 : 1;
}

/** What a lane needs to run: its tests, the files it mutates and the sandboxes. */
function laneOptions(name, { config, files, mutants, options, sandboxes, cache, each }) {
	const own = config.targets.filter(({ lane }) => lane === name);
	const chosen = mutants.filter(({ lanes }) => lanes.includes(name));
	return {
		driver: name,
		tests: (file) => own.some((target) => target.tests(file)),
		files,
		roots: sandboxes.roots,
		cache,
		each,
		workers: options.workers,
		quick: options.quick,
		budget: (options['mutant-budget'] || 0) * 1000,
		mutated: [...new Set(chosen.map(({ file }) => file))],
		// What one run measures of the tests serves the runs of the other files.
		covered: files.filter((file) => own.some((target) => target.mutate(file))),
		ceiling: options['check-ceiling'],
		// What a check executes is the same whichever configuration asks.
		coverage: name === 'node' ? openCache(CACHE_DIR, 'node-coverage') : undefined,
		// What the compiler refuses depends on the sources alone.
		refusals: name === 'swift' ? openCache(CACHE_DIR, 'swift-refusals') : undefined
	};
}

async function main() {
	const options = parseArguments(process.argv.slice(2));
	const config = readConfig(options.config);
	const list = options['rejudge-doubtful'];
	const unsteady = list ? namesIn(list) : null;
	const files = treeFiles();
	const { mutants, total, broad } = collect(config, files, options);
	console.log(`${total} mutants listed, ${mutants.length} to judge`);
	if (options.list) return 0;
	blindWarning({ targets: config.targets, mutants, files }).forEach((line) => console.log(line));
	// These lanes compile their own copy of the sources: they need none of the tree.
	const copied = config.targets.some(({ lane }) => !['go', 'swift'].includes(lane));
	const sandboxes = openSandboxes(copied ? options.workers : 0, files);
	const interrupt = () => {
		sandboxes.dispose();
		process.exit(130);
	};
	for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.once(signal, interrupt);
	const cache = openCache(CACHE_DIR, config.file);
	const each = pool(options.workers);
	const context = {
		cache,
		each,
		roots: sandboxes.roots,
		quick: options.quick,
		rejudge: options['rejudge-unnamed'],
		unsteady,
		deadline: options.budget ? Date.now() + options.budget * 1000 : null
	};
	try {
		for (const name of new Set(mutants.flatMap(({ lanes }) => lanes))) {
			const lane = await openLane(
				laneOptions(name, { config, files, mutants, options, sandboxes, cache, each })
			);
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
	const partial = options.sample || options.shard || options.budget || options.quick;
	const judged = broad.map(judgeBroadEntry);
	// A file named by the run is judged whole: what is said of its entries holds.
	const chosen = ({ file }) => !options.file || path.posix.matchesGlob(file, options.file);
	const stale = acceptEquivalents(mutants, config.equivalents, [
		...ALIVE,
		UNJUDGED,
		OTHER_SYSTEM
	]).filter(chosen);
	return report({ mutants, total, stale: partial ? [] : stale, broad: judged }, options);
}

main().then(
	(code) => process.exit(code),
	(error) => {
		console.error(`mutation: ${error.stack}`);
		process.exit(2);
	}
);
