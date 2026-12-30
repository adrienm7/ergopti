// tools/mutation/modules/svelte-site/run-tests.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Test Runner
 * DESCRIPTION:
 * Runs the site's mutation tests (the svelte-site tests folder), each in its
 * own process, and fails when one fails. It is the command of
 * svelte-site.stryker.mjs, and works alone:
 *
 *   node <path of run-tests.mjs> [name part]…
 *
 * FEATURES & RATIONALE:
 * 1. The run without a mutant notes which files of the site each test used. A
 *    mutant then runs only the tests that used its file, the quickest first, and
 *    stops at the first failure: any other test would see the original code. A
 *    test for which no file was noted always runs.
 * 2. A machine failure never kills a mutant: a test that could not run (no
 *    browser) is tried again, then leaves the mutant alive and says so, which
 *    makes the score fail instead of making it look better.
 * 3. A mutant that never ends is stopped after a time taken from its own test,
 *    because Stryker's limit grows with the whole harness.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import repoPaths from '#paths';
import { InfrastructureError, timeLimit } from './infrastructure.mjs';
import { HARNESS, ROOT, SITE } from './paths.mjs';

const ACTIVE = process.env.__STRYKER_ACTIVE_MUTANT__;
/** Inside this copy of the repository, so each Stryker sandbox has its own. */
const PLAN_FOLDER = path.join(ROOT, '.stryker-tmp', 'svelte-site');
const PLAN = path.join(PLAN_FOLDER, 'plan.json');
/** How often a test that could not run is started. */
const ATTEMPTS = 3;

/** The test files, those whose name has one of the given parts. */
function testFiles(parts) {
	const folder = path.join(ROOT, repoPaths.rel('tools.test'), 'svelte-site');
	return fs
		.globSync('{components,fixes,lib,server,static}/*.test.{mjs,cjs}', { cwd: folder })
		.filter((name) => !parts.length || parts.some((part) => name.includes(part)))
		.sort()
		.map((name) => path.join(folder, name));
}

/**
 * Runs one test file.
 * @param {string} file Its absolute path.
 * @param {string} [traceFolder] Where to note the files it uses.
 * @param {number} [timeout] After how many milliseconds it is stopped.
 * @returns {{status: number | null, blocked: boolean, ms: number}} `blocked`: it could not run.
 */
function runTest(file, traceFolder, timeout) {
	const trace = pathToFileURL(path.join(HARNESS, 'trace.mjs')).href;
	const options = [process.env.NODE_OPTIONS, `--import=${trace}`].filter(Boolean).join(' ');
	const env = traceFolder
		? { ...process.env, NODE_OPTIONS: options, SITE_TRACE_FOLDER: traceFolder }
		: process.env;
	const start = performance.now();
	let status;
	for (let attempt = 0; attempt < ATTEMPTS; attempt += 1) {
		const result = spawnSync(process.execPath, [file], {
			cwd: ROOT,
			env,
			stdio: 'inherit',
			// Not SIGTERM: Playwright listens to it, and an endless loop never hears it.
			killSignal: 'SIGKILL',
			timeout
		});
		if (result.error && result.error.code !== 'ETIMEDOUT') throw result.error;
		status = result.status;
		if (status !== InfrastructureError.EXIT_CODE) break;
	}
	const blocked = status === InfrastructureError.EXIT_CODE;
	return { status, blocked, ms: performance.now() - start };
}

/** The file of each mutant, read from the switches Stryker wrote in the sources. */
function mutantFiles() {
	const owners = {};
	for (const name of fs.globSync('**/*.{js,svelte}', { cwd: SITE })) {
		const file = path.join(SITE, name);
		const source = fs.readFileSync(file, 'utf8');
		for (const [, id] of source.matchAll(/stryMutAct_\w+\("(\d+)"\)/g))
			owners[id] = path.relative(ROOT, file);
	}
	return owners;
}

/** Every test, without a mutant: whether all pass, and the plan of the mutants' runs. */
function runAll(files) {
	const mutants = mutantFiles();
	const instrumented = Object.keys(mutants).length > 0;
	const tests = [];
	for (const file of files) {
		const traceFolder = path.join(PLAN_FOLDER, path.basename(file));
		if (instrumented) {
			fs.rmSync(traceFolder, { recursive: true, force: true });
			fs.mkdirSync(traceFolder, { recursive: true });
		}
		const { status, ms } = runTest(file, instrumented ? traceFolder : undefined);
		if (status !== 0) {
			console.error(`[FAIL] ${path.relative(ROOT, file)} ended with ${status}.`);
			return false;
		}
		if (!instrumented) continue;
		const used = fs
			.readdirSync(traceFolder)
			.flatMap((name) => JSON.parse(fs.readFileSync(path.join(traceFolder, name))));
		tests.push({ file: path.relative(ROOT, file), ms, used: [...new Set(used)] });
	}
	if (instrumented) fs.writeFileSync(PLAN, JSON.stringify({ mutants, tests }));
	console.log(`[OK] ${files.length} site mutation test file(s).`);
	return true;
}

/** Whether a test notices the active mutant: those that can see it run, the quickest first. */
function runMutant(files) {
	let wanted = files;
	const limits = new Map();
	// A plan is missing only when the first run was not made here: then every test runs.
	if (fs.existsSync(PLAN)) {
		const { mutants, tests } = JSON.parse(fs.readFileSync(PLAN));
		const known = new Map(tests.map((test) => [path.join(ROOT, test.file), test]));
		const owner = mutants[ACTIVE];
		const timeOf = (file) => known.get(file)?.ms ?? 0;
		for (const [file, { ms }] of known) limits.set(file, timeLimit(ms));
		wanted = files
			.filter((file) => {
				const used = known.get(file)?.used ?? [];
				return owner === undefined || used.length === 0 || used.includes(owner);
			})
			.sort((a, b) => timeOf(a) - timeOf(b));
	}
	for (const file of wanted) {
		const { status, blocked } = runTest(file, undefined, limits.get(file));
		if (blocked) console.error(`[BLOCKED] ${file} could not run: mutant ${ACTIVE} is not judged.`);
		else if (status !== 0) return true;
	}
	return false;
}

const files = testFiles(process.argv.slice(2));
if (files.length === 0) {
	console.error('[FAIL] No site mutation test matches.');
	process.exitCode = ACTIVE === undefined ? 1 : 0;
} else if (ACTIVE === undefined) process.exitCode = runAll(files) ? 0 : 1;
else {
	// The command runner reads any failure as a kill, so a fault of this runner
	// must leave the mutant alive and fail the score.
	try {
		process.exitCode = runMutant(files) ? 1 : 0;
	} catch (error) {
		console.error(`[BLOCKED] the runner failed, mutant ${ACTIVE} is not judged.`, error);
		process.exitCode = 0;
	}
}
