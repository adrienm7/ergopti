// tools/mutation/node-lane.cjs

/**
 * ==============================================================================
 * MODULE: Node Mutation Lane
 * DESCRIPTION:
 * Judges a mutant of a Node script with the checks of the JavaScript suite,
 * each one a plain script that ends with a status.
 *
 * FEATURES & RATIONALE:
 * 1. Each check runs once under V8 coverage first; a mutant then runs only the
 *    checks that execute its place, the quickest and deadliest first.
 * 2. The mutant is served by a module hook, and written to the sandbox's disk
 *    only for a check that evaluates the script without loading it that often.
 *    A check that does both is run with the hook alone first: its kill with the
 *    disk too may only come from reading the text, and is said.
 * 3. A check longer than the ceiling is not run. A survivor such a check could
 *    still kill names it, so its verdict is never taken for the whole suite's.
 * 4. No check judges before it passed without any mutant in this very run, and its
 *    failure counts only once it failed again (confirm.cjs).
 * 5. A check whose coverage report is cut short is measured once more. Cut
 *    again, it is named as an error and left out like a check over the ceiling:
 *    what it executes is unknown, so it is neither kept nor taken as nothing.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { Confirmations, outcomeOf } = require('./confirm.cjs');
const { fixturesNamedBy, withFixtures } = require('./fixtures.cjs');
const { applyMutant } = require('./mutants.cjs');
const { memo } = require('./memo.cjs');
const { parses } = require('./node-mutants.cjs');
const { nodeChecks, reachingScripts } = require('./node-checks.cjs');
const { readNodeCoverage, scriptOwner, TruncatedCoverage } = require('./node-coverage.cjs');
const { NodeSandbox } = require('./node-sandbox.cjs');

const DEFAULT_CEILING_SECONDS = 20;
// The coverage and a busy host slow the first run of a check.
const MEASURE_FACTOR = 3;
const MIN_TIMEOUT_MS = 10000;
const TIMEOUT_FACTOR = 10;
const SCRIPT = /\.[cm]?js$/;

const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);

/** Whether an offset is in one of the executed ranges. */
const executes = (ranges, offset) => ranges.some(([start, end]) => start <= offset && offset < end);

/** The Node checks, in the sandboxes. */
class NodeLane {
	constructor({ files, roots, coverage, ceiling, source, minTimeoutMs = MIN_TIMEOUT_MS }) {
		Object.assign(this, { coverage, source, minTimeoutMs });
		this.ceilingMs = (ceiling || DEFAULT_CEILING_SECONDS) * 1000;
		this.sandboxes = roots.map((root) => new NodeSandbox(source, root));
		this.owner = scriptOwner(
			source,
			files.filter((file) => SCRIPT.test(file))
		);
		this.base = path.dirname(roots[0]);
		this.hashes = new Map();
		this.fixturesOf = fixturesNamedBy(source, files);
		this.stateOf = memo(({ scripts }) => {
			const names = Object.keys(scripts).sort();
			const own = digest(names.map((file) => this.fileHash(file)).join());
			return withFixtures(own, this.fixturesOf(names));
		});
		this.checks = new Map();
		this.unrun = new Map();
		this.passed = new Map();
		this.kills = new Map();
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		this.confirmations = new Confirmations();
	}

	fileHash(file) {
		if (!this.hashes.has(file)) {
			const full = path.join(this.source, file);
			this.hashes.set(file, fs.existsSync(full) ? digest(fs.readFileSync(full)) : 'absent');
		}
		return this.hashes.get(file);
	}

	/** The state of a check: its own script, every script it executes, and the fixtures they name. */
	hashOf(name) {
		const check = this.checks.get(name);
		return check ? this.stateOf(check) : null;
	}

	/** Leaves a check out and keeps the reason. */
	leaveOut(check, reason) {
		this.checks.delete(check.name);
		this.unrun.set(check.name, { script: check.script, reason });
	}

	/** Reuses the coverage of an earlier run while every script it executed is the same. */
	known(check) {
		const entry = this.coverage.get(check.name);
		if (!entry) return null;
		return entry.files.every(([file, hash]) => this.fileHash(file) === hash) ? entry : null;
	}

	/** Measures what one check executes, unless an earlier run did. */
	async measure(check, worker) {
		if (check.exclusive) return this.leaveOut(check, 'runs alone on the host');
		if (check.seconds * 1000 > this.ceilingMs) return this.leaveOut(check, 'over the ceiling');
		let entry = this.known(check);
		if (!entry || (entry.over && entry.over < this.ceilingMs)) {
			try {
				entry = await this.coverWhole(check, worker);
			} catch (error) {
				if (!(error instanceof TruncatedCoverage)) throw error;
				console.log(`  ERROR ${check.name}: ${error.message}, twice: left out`);
				return this.leaveOut(check, 'truncated coverage report');
			}
			if (!entry) return this.leaveOut(check, 'red without any mutant');
			this.coverage.set(check.name, entry);
		}
		if (entry.over || entry.ms > this.ceilingMs * MEASURE_FACTOR)
			return this.leaveOut(check, 'over the ceiling');
		this.checks.set(check.name, { ...check, ms: entry.ms, scripts: entry.scripts });
		return undefined;
	}

	/** Measures one check, once more when a report of the first run is cut short. */
	async coverWhole(check, worker) {
		try {
			return await this.cover(check, worker);
		} catch (error) {
			if (!(error instanceof TruncatedCoverage)) throw error;
			console.log(`  ${check.name}: ${error.message}: measured once more`);
			return this.cover(check, worker);
		}
	}

	/** Runs one check under coverage; null when it is red. */
	async cover(check, worker) {
		// Named apart from the Lua lane's coverage file, in the same folder.
		const folder = path.join(this.base, `node-coverage-${worker}`);
		const log = path.join(this.base, `loaded-${worker}`);
		for (const old of [folder, log]) fs.rmSync(old, { recursive: true, force: true });
		const extra = { NODE_V8_COVERAGE: folder, ERGOPTI_MUTATION_LOADED: log };
		const sandbox = this.sandboxes[worker];
		const result = await sandbox.run(check.args, extra, this.ceilingMs * MEASURE_FACTOR);
		let scripts = {};
		try {
			// A red check is left out whatever it recorded.
			if (!result.timedOut && result.status === 0)
				scripts = readNodeCoverage({ folder, log, owner: this.owner, root: sandbox.root });
		} finally {
			sandbox.clean();
		}
		const files = [...new Set([check.script, ...Object.keys(scripts)])];
		const entry = {
			ms: result.ms,
			scripts,
			files: files.map((file) => [file, this.fileHash(file)])
		};
		if (result.timedOut) return { ...entry, over: this.ceilingMs };
		if (result.status !== 0) return null;
		this.passed.set(check.name, true);
		return entry;
	}

	/** The checks executing a mutant's place, quickest and deadliest first. */
	select(paths, { reach }) {
		const cost = ({ name, ms }) => ms / (1 + (this.kills.get(name) || 0));
		return [...this.checks.values()]
			.filter(({ scripts }) =>
				paths.some((file) => scripts[file] && executes(scripts[file].ranges, reach))
			)
			.sort((left, right) => cost(left) - cost(right))
			.map(({ name }) => name);
	}

	loads(texts) {
		return texts.map(parses);
	}

	/** Whether a check passes here without any mutant; asked once per run. */
	async passes(name, sandbox) {
		if (!this.passed.has(name)) {
			sandbox.clean();
			const { status } = await sandbox.run(this.checks.get(name).args, {}, this.timeout(name));
			sandbox.clean();
			this.passed.set(name, status === 0);
			if (status !== 0) console.log(`  red without any mutant, left out: ${name}`);
		}
		return this.passed.get(name);
	}

	timeout(name) {
		return Math.max(this.minTimeoutMs, this.checks.get(name).ms * TIMEOUT_FACTOR);
	}

	/**
	 * Runs one check against a mutant, on disk when the hook cannot reach it.
	 * `diskOnly` marks a failure of a check that also loads the script and only
	 * failed once the disk held the mutant.
	 */
	async attack(name, sandbox, mutant, served) {
		const { args, scripts } = this.checks.get(name);
		const run = () => sandbox.run(args, { ERGOPTI_MUTATION_SERVED: served }, this.timeout(name));
		const failed = ({ status, timedOut }) => status !== 0 || timedOut;
		const reached = mutant.paths.map((file) => scripts[file]).filter(Boolean);
		if (!reached.some(({ disk }) => disk)) return run();
		const mixed = reached.some(({ loaded }) => loaded);
		if (mixed) {
			const served = await run();
			if (failed(served)) return served;
			sandbox.clean();
		}
		const text = applyMutant(mutant.source, mutant);
		const write = (content) => {
			for (const file of mutant.paths) fs.writeFileSync(path.join(sandbox.root, file), content);
		};
		write(text);
		try {
			const result = await run();
			return { ...result, diskOnly: mixed && failed(result) };
		} finally {
			write(mutant.source);
		}
	}

	/** Judges one mutant with the checks that reach it, until one of them fails. */
	async judgeMutant(worker, mutant, names) {
		const sandbox = this.sandboxes[worker];
		const served = path.join(this.base, `served-${worker}.json`);
		const text = applyMutant(mutant.source, mutant);
		const name = path.posix.basename(mutant.file);
		fs.writeFileSync(served, JSON.stringify({ name, source: mutant.source, text }));
		const ran = [];
		try {
			for (const check of names) {
				if (!(await this.passes(check, sandbox))) continue;
				ran.push(check);
				let result = await this.attack(check, sandbox, mutant, served);
				if (outcomeOf(result) === 'survived') continue;
				const again = async () => {
					sandbox.clean();
					result = await this.attack(check, sandbox, mutant, served);
					return outcomeOf(result);
				};
				const state = await this.confirmations.confirm(check, again, () => true);
				if (!state) continue;
				this.kills.set(check, (this.kills.get(check) || 0) + 1);
				const { diskOnly } = result;
				if (!diskOnly) return { state, tests: [check] };
				console.log(`  ${state} on disk only: ${mutant.file}:${mutant.line}: ${check}`);
				return { state, tests: [check], diskOnly };
			}
		} finally {
			sandbox.clean();
		}
		return { state: ran.length > 0 ? 'survived' : 'uncovered', tests: ran };
	}

	/** Names, on each survivor, the checks that could reach its file and were not run. */
	annotate(mutants) {
		const left = [...this.unrun].map(([name, entry]) => ({ name, ...entry }));
		const byFile = new Map();
		for (const mutant of mutants) {
			if (!byFile.has(mutant.file)) {
				const reached = this.reaching(mutant.file);
				byFile.set(
					mutant.file,
					left
						.filter(({ script }) => reached.has(script))
						.map(({ name, reason }) => `${name} (${reason})`)
				);
			}
			mutant.unrun = byFile.get(mutant.file);
		}
	}

	dispose() {}
}

/**
 * Prepares the lane: measures what each check that names a mutated file executes.
 * @param {{tests: (file: string) => boolean, mutated: string[], files: string[], roots: string[], coverage: object, each: Function, ceiling?: number, source?: string, checks?: object[], minTimeoutMs?: number}} options
 * @returns {Promise<NodeLane>}
 */
async function openNodeLane({ source = REPO_ROOT, ...options }) {
	const lane = new NodeLane({ ...options, source });
	lane.reaching = reachingScripts(source, options.files);
	const reached = new Set(options.mutated.flatMap((file) => [...lane.reaching(file)]));
	const checks = (options.checks || nodeChecks(source, options.files)).filter(
		({ script }) => options.tests(script) && reached.has(script)
	);
	if (checks.length === 0) throw new Error('the node lane selects no check');
	console.log(`  node: ${checks.length} checks to measure`);
	await options.each(checks, (check, worker) => lane.measure(check, worker));
	console.log(`  node: ${lane.checks.size} checks can judge, ${lane.unrun.size} left out`);
	return lane;
}

module.exports = { openNodeLane };
