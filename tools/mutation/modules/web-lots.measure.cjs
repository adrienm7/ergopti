// tools/mutation/modules/web-lots.measure.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Measure of the Web Lots
 * DESCRIPTION:
 * Mutates the JavaScript files of one web lot with the operators of the node
 * lane and judges each mutant with the JavaScript checks that execute its place.
 *
 * FEATURES & RATIONALE:
 * 1. The node lane only sees a script Node loads or evaluates under its path.
 *    Most page checks evaluate the text with `vm` and no name, so a trace
 *    preload names it and records who reads each file.
 * 2. A check that reads a file without giving a coverage of it judges all its
 *    mutants: a page assembled from several scripts is executed all the same.
 * 3. The mutant is written to the file and to its byte-identical mounts, in a
 *    copy of the checkout: the working tree never holds one.
 * 4. Verdicts are kept in .mutation-cache/web/. A killed one is reused while
 *    the source is unchanged, a survivor while its checks are unchanged too.
 *
 * USAGE:
 *   node web-lots.measure.cjs <lot>.web.json [...]
 *       [--file=<part of a path>] [--sample=<count per file>] [--budget=<seconds>]
 *       [--workers=<count>] [--retrace] [--report] [--tsv=<folder>]
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, expand, ids } = require('../../lib/repo-paths.cjs');
const { treeFiles, openSandboxes, twins } = require('../sandbox.cjs');
const { applyMutant } = require('../mutants.cjs');
const { listNodeMutants, parses } = require('../node-mutants.cjs');
const { nodeChecks, reachingScripts } = require('../node-checks.cjs');
const { readNodeCoverage, scriptOwner } = require('../node-coverage.cjs');
const { NodeSandbox } = require('../node-sandbox.cjs');

const CACHE = path.join(REPO_ROOT, '.mutation-cache', 'web');
const TRACE = path.join(__dirname, 'web-lots.trace.cjs');
const HOOK = path.join(__dirname, '..', 'node-hook.cjs');
const TRACE_TIMEOUT_MS = 90000;
/** A check slower than this never judges a mutant. */
const CHECK_CEILING_MS = 30000;
const MIN_TIMEOUT_MS = 8000;
const TIMEOUT_FACTOR = 6;
/** A mutant still alive after this time of checks is not judged further. */
const MUTANT_BUDGET_MS = 45000;
/** A check reading more targets than this without running them only scans sources. */
const SCANNER_READS = 40;
const CLEAN_EVERY = 100;
/** Checks that only inventory the sources: they execute nothing of a target and are slow. */
const SCANNERS = /product-name|module-template|platform-stages/;

const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);
const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');

/** The options and the lot files of the command line. */
function parseArguments(argv) {
	const options = { configs: [], workers: os.availableParallelism(), sample: 0, budget: 0 };
	for (const argument of argv) {
		const [name, value] = argument.replace(/^--/, '').split('=');
		if (!argument.startsWith('--')) options.configs.push(argument);
		else if (name === 'file') options.file = value;
		else if (['workers', 'sample', 'budget'].includes(name)) options[name] = Number(value);
		else if (name === 'retrace' || name === 'report') options[name] = true;
		else if (name === 'tsv') options.tsv = value;
		else throw new Error(`unknown option ${argument}`);
	}
	if (options.configs.length === 0) throw new Error('name at least one <lot>.web.json');
	return options;
}

/** The files of one lot, in the order they are measured. */
function readLot(file) {
	const found = fs.existsSync(file) ? file : path.join(__dirname, file);
	const { lot, files } = JSON.parse(fs.readFileSync(found, 'utf8'));
	return { lot, files: files.map(expand) };
}

/** Every file of every lot: the trace serves them all. */
function allTargets() {
	return fs
		.readdirSync(__dirname)
		.filter((name) => name.endsWith('.web.json'))
		.flatMap((name) => readLot(path.join(__dirname, name)).files);
}

/** Runs `job(item, worker)` over the items, one at a time per worker. */
async function each(items, workers, job) {
	let next = 0;
	const run = async (worker) => {
		while (next < items.length) await job(items[next++], worker);
	};
	await Promise.all(Array.from({ length: workers }, (_, worker) => run(worker)));
}

/** Runs one check under the trace and says what it executed. */
async function traceCheck(check, sandbox, { base, worker, list, owner }) {
	const folder = path.join(base, `coverage-${worker}`);
	const log = path.join(base, `read-${worker}`);
	const loaded = path.join(base, `loaded-${worker}`);
	for (const old of [folder, log, loaded]) fs.rmSync(old, { recursive: true, force: true });
	const extra = {
		NODE_V8_COVERAGE: folder,
		ERGOPTI_MUTATION_LOADED: loaded,
		WEB_TRACE_TARGETS: list,
		WEB_TRACE_LOG: log,
		NODE_OPTIONS: `--require ${JSON.stringify(HOOK)} --require ${JSON.stringify(TRACE)}`
	};
	const result = await sandbox.run(check.args, extra, TRACE_TIMEOUT_MS);
	const green = result.status === 0 && !result.timedOut;
	const scripts = green ? readNodeCoverage({ folder, log: loaded, owner }) : {};
	const reads = fs.existsSync(log)
		? [...new Set(fs.readFileSync(log, 'utf8').split('\n').filter(Boolean))]
		: [];
	sandbox.clean();
	return { name: check.name, args: check.args, ms: result.ms, green, reads, scripts };
}

/** Where a trace is kept: a run of one file traces only what names it. */
const traceFile = ({ file }) =>
	path.join(CACHE, file ? `trace-${digest(file)}.jsonl` : 'trace.jsonl');

/** The rows of the trace an earlier run wrote. */
function readTrace(options) {
	const file = traceFile(options);
	if (!fs.existsSync(file)) return [];
	return fs.readFileSync(file, 'utf8').split('\n').filter(Boolean).map(JSON.parse);
}

/** The text of a check and of the helpers it requires from the test folder. */
function checkText(script, seen = new Set()) {
	const file = path.resolve(REPO_ROOT, script);
	if (seen.has(file) || !fs.existsSync(file)) return '';
	seen.add(file);
	const text = fs.readFileSync(file, 'utf8');
	const helpers = [...text.matchAll(/require\('(\.[^']*(?:support|lib)\/[^']*)'\)/g)];
	return helpers.reduce(
		(all, [, name]) => all + checkText(path.resolve(path.dirname(file), name), seen),
		text
	);
}

/** Whether a check names a target or its folder: tree-wide lints are not traced. */
function namesTarget(script, targets) {
	const words = new Set(
		targets.flatMap((target) => [
			path.posix.basename(target),
			path.posix.basename(path.posix.dirname(target))
		])
	);
	const text = checkText(script);
	return [...words].some((word) => text.includes(word));
}

/** Finds, once, what every check that names a target executes. */
async function trace(targets, tree, sandboxes, options) {
	const file = traceFile(options);
	if (options.retrace) fs.rmSync(file, { force: true });
	const found = readTrace(options);
	const known = new Set(found.map(({ name }) => name));
	const reaching = reachingScripts(REPO_ROOT, tree);
	const reached = new Set(targets.flatMap((target) => [...reaching(target)]));
	const checks = nodeChecks(REPO_ROOT, tree).filter(
		({ name, script, exclusive, seconds }) =>
			!known.has(name) &&
			!exclusive &&
			seconds * 1000 <= CHECK_CEILING_MS &&
			!script.includes('/browser/') &&
			reached.has(script) &&
			namesTarget(script, targets)
	);
	if (checks.length === 0) return found;
	console.log(`tracing ${checks.length} checks`);
	const base = path.dirname(sandboxes[0].root);
	const list = path.join(base, 'targets.json');
	fs.writeFileSync(list, JSON.stringify(targets));
	await each(checks, sandboxes.length, async (check, worker) => {
		const sandbox = sandboxes[worker];
		const owner = scriptOwner(sandbox.root, targets);
		const row = await traceCheck(check, sandbox, { base, worker, list, owner });
		fs.appendFileSync(file, `${JSON.stringify(row)}\n`);
		found.push(row);
		if (found.length % 50 === 0) console.log(`  traced ${found.length}`);
	});
	return found;
}

/**
 * The checks that can judge one file, quickest first: those whose coverage holds
 * it, and those that read it and give no coverage of any target, as a page
 * assembled from several scripts does.
 */
function judgesOf(file, traced) {
	return traced
		.filter(
			({ name, green, ms, reads, scripts }) =>
				green &&
				!SCANNERS.test(name) &&
				ms <= CHECK_CEILING_MS &&
				(scripts[file] ||
					(reads.includes(file) &&
						reads.length <= SCANNER_READS &&
						Object.keys(scripts).length === 0))
		)
		.map(({ name, args, ms, scripts }) => ({ name, args, ms, ranges: scripts[file]?.ranges }))
		.sort((left, right) => left.ms - right.ms);
}

/** Whether a check may see a mutant. */
const sees = ({ ranges }, { reach }) =>
	!ranges || ranges.some(([start, end]) => start <= reach && reach < end);

/** The verdicts of one file kept by earlier runs, the last one of each mutant. */
function openVerdicts(file) {
	const store = path.join(CACHE, `${file.replaceAll('/', '__')}.jsonl`);
	const rows = new Map();
	if (fs.existsSync(store))
		for (const line of fs.readFileSync(store, 'utf8').split('\n').filter(Boolean)) {
			const row = JSON.parse(line);
			rows.set(row.key, row);
		}
	return { rows, add: (row) => fs.appendFileSync(store, `${JSON.stringify(row)}\n`) };
}

/** The mutants of a file with the identity their verdicts are kept under. */
function mutantsOf(file) {
	const source = read(file);
	const hash = digest(source);
	return listNodeMutants(source).map((mutant) => ({
		...mutant,
		source,
		file,
		key: `${hash}:${mutant.start}:${mutant.end}:${mutant.replacement}`
	}));
}

/** A count of mutants spread over the whole file, the same at each run. */
function sampled(mutants, count) {
	if (!count || mutants.length <= count) return mutants;
	const step = mutants.length / count;
	return Array.from({ length: count }, (_, index) => mutants[Math.floor((index + 0.5) * step)]);
}

/** The state of the checks judging a mutant: a survivor is judged again when it changes. */
const stateOf = (judges) =>
	digest(judges.map(({ name, args }) => `${name}:${read(args.at(-1) || name)}`).join());

/** Runs the checks that see a mutant until one fails. */
async function judge(mutant, judges, sandbox, { paths, kills }) {
	const text = applyMutant(mutant.source, mutant);
	if (!parses(text)) return { state: 'invalid' };
	const seeing = judges.filter((check) => sees(check, mutant));
	if (seeing.length === 0) return { state: 'uncovered' };
	const cost = ({ name, ms }) => ms / (1 + (kills.get(name) || 0));
	seeing.sort((left, right) => cost(left) - cost(right));
	const write = (content) => {
		for (const file of paths) fs.writeFileSync(path.join(sandbox.root, file), content);
	};
	write(text);
	let spent = 0;
	try {
		for (const check of seeing) {
			if (spent > MUTANT_BUDGET_MS) return { state: 'survived', partial: true };
			const limit = Math.max(MIN_TIMEOUT_MS, check.ms * TIMEOUT_FACTOR);
			const { status, timedOut, ms } = await sandbox.run(check.args, {}, limit);
			spent += ms;
			if (status === 0 && !timedOut) continue;
			kills.set(check.name, (kills.get(check.name) || 0) + 1);
			return { state: 'killed', by: check.name };
		}
		return { state: 'survived' };
	} finally {
		write(mutant.source);
	}
}

/** Judges the mutants of one file that no kept verdict settles. */
async function measureFile(file, traced, tree, sandboxes, options) {
	const judges = judgesOf(file, traced);
	const state = stateOf(judges);
	const verdicts = openVerdicts(file);
	const settled = (mutant) => {
		const row = verdicts.rows.get(mutant.key);
		return row && (row.state === 'killed' || row.state === 'invalid' || row.judges === state);
	};
	const todo = sampled(mutantsOf(file), options.sample).filter((mutant) => !settled(mutant));
	if (todo.length === 0) return;
	const kills = new Map();
	const paths = twins(file, tree);
	const used = todo.map(() => 0);
	const started = Date.now();
	let done = 0;
	await each(todo, sandboxes.length, async (mutant, worker) => {
		if (options.deadline && Date.now() > options.deadline) return;
		const sandbox = sandboxes[worker];
		const verdict = await judge(mutant, judges, sandbox, { paths, kills });
		if (++used[worker] % CLEAN_EVERY === 0) sandbox.clean();
		const { key, line, operator, original, replacement } = mutant;
		verdicts.add({ key, line, operator, original, replacement, judges: state, ...verdict });
		done += 1;
	});
	for (const sandbox of sandboxes) sandbox.clean();
	const seconds = Math.round((Date.now() - started) / 1000);
	console.log(`${file}: ${done} judged in ${seconds} s by ${judges.length} checks`);
}

/** The path as the TSV writes it: below its path id, never in full. */
function placeholder(file) {
	const [id, place] = Object.entries(ids)
		.filter(([, value]) => file.startsWith(`${value}/`))
		.sort((left, right) => right[1].length - left[1].length)[0];
	return `{${id}}${file.slice(place.length)}`;
}

/** One cell of the TSV. */
const cell = (text) => String(text).replace(/\s+/g, ' ').trim().slice(0, 120);

/** What the kept verdicts say of one file. */
function summary(file, traced) {
	const mutants = mutantsOf(file);
	const { rows } = openVerdicts(file);
	const found = mutants.map((mutant) => rows.get(mutant.key)).filter(Boolean);
	const count = (state) => found.filter((row) => row.state === state).length;
	const [killed, survived, uncovered] = ['killed', 'survived', 'uncovered'].map(count);
	return {
		file,
		mutants: mutants.length,
		judged: killed + survived + uncovered,
		killed,
		survived,
		uncovered,
		checks: judgesOf(file, traced).map(({ name }) => name),
		rows: found.filter((row) => row.state === 'survived' || row.state === 'uncovered')
	};
}

/** Prints the lot's table and writes its survivors. */
function report(lot, traced, options) {
	const files = lot.files.map((file) => summary(file, traced));
	for (const entry of files) {
		const score = entry.judged ? ((100 * entry.killed) / entry.judged).toFixed(1) : '-';
		console.log(
			[
				placeholder(entry.file),
				entry.mutants,
				entry.judged,
				score,
				entry.survived,
				entry.uncovered,
				entry.checks.length
			].join('\t')
		);
	}
	if (!options.tsv) return;
	const lines = files.flatMap((entry) =>
		entry.rows.map((row) =>
			[
				placeholder(entry.file),
				row.line,
				row.partial ? 'survived-partial' : row.state,
				row.operator,
				cell(row.original),
				cell(row.replacement)
			].join('\t')
		)
	);
	const header = 'file\tline\tstate\toperator\toriginal\treplacement';
	fs.writeFileSync(
		path.join(options.tsv, `${lot.lot}.survivors.tsv`),
		`${[header, ...lines].join('\n')}\n`
	);
	fs.writeFileSync(path.join(CACHE, `${lot.lot}.summary.json`), JSON.stringify(files));
}

async function main() {
	const options = parseArguments(process.argv.slice(2));
	fs.mkdirSync(CACHE, { recursive: true });
	const lots = options.configs.map(readLot);
	if (options.report) {
		const traced = readTrace(options);
		for (const lot of lots) report(lot, traced, options);
		return;
	}
	if (options.budget) options.deadline = Date.now() + options.budget * 1000;
	const tree = treeFiles();
	const copies = openSandboxes(options.workers, tree);
	try {
		const sandboxes = copies.roots.map((root) => new NodeSandbox(REPO_ROOT, root));
		const targets = allTargets().filter((name) => !options.file || name.includes(options.file));
		const traced = await trace(targets, tree, sandboxes, options);
		for (const lot of lots)
			for (const file of lot.files) {
				if (options.file && !file.includes(options.file)) continue;
				if (options.deadline && Date.now() > options.deadline) break;
				await measureFile(file, traced, tree, sandboxes, options);
			}
	} finally {
		copies.dispose();
	}
}

main().catch((error) => {
	console.error(error.stack);
	process.exitCode = 2;
});
