// tools/mutation/modules/analyzer-scores.harness.cjs

/**
 * ==============================================================================
 * MODULE: Analyzer Scores Mutation Harness
 * DESCRIPTION:
 * The command Stryker runs for analyzer-scores.stryker.mjs. Without an active
 * mutant it runs every unit test of the analyzer package and records which
 * mutants each file reaches; with one, it runs only the files that reach it
 * and stops at the first that fails.
 *
 * FEATURES & RATIONALE:
 * 1. Its exit code is the verdict: 0 when every test passed (the mutant
 *    survived), 1 when one failed or ran past its own time.
 * 2. Each test file has its own process, as `node --test` gives it.
 * 3. A mutant no file reaches exits 0: nothing noticed it.
 * 4. The failing test's own output goes to Stryker, which reports it as the
 *    reason of the kill: a sample of the kills can be read, and a test that ran
 *    past its time says so.
 * 5. The test that noticed the nearest mutant is tried first, since one test
 *    most often covers a whole stretch of code. The order decides how long a
 *    verdict takes, never what it is.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const repoPaths = require('#paths');

const ROOT = repoPaths.REPO_ROOT;
const TESTS = repoPaths.abs('analyzer', 'tests', 'common', 'unit');
// Beside the sandboxed sources, so each Stryker run records its own: one file
// per mutant, with the tests that reach it, and the log of the kills.
const COVERAGE = path.join(ROOT, 'analyzer-scores-coverage');
const KILLS = path.join(COVERAGE, 'kills.log');
const RECORD_TO = 'ANALYZER_SCORES_COVERAGE';
// A mutant may slow a test down, and the machine runs others beside it: past
// this many times its normal duration plus a fixed grace, it loops.
const SLOWDOWN = 6;
const GRACE_MS = 5000;

/** In a test's process: writes the mutants it reached when it ends. */
function recordAtExit(file) {
	process.on('exit', () => {
		const reached = globalThis.__stryker__?.mutantCoverage?.static || {};
		fs.writeFileSync(file, JSON.stringify(Object.keys(reached)));
	});
}

/** Runs one test file; `ms` is how long it took. */
function runTest(file, env, timeout) {
	const started = Date.now();
	const args = env[RECORD_TO] ? ['--require', __filename, file] : [file];
	const { status, signal, stdout, stderr } = spawnSync(process.execPath, args, {
		cwd: ROOT,
		encoding: 'utf8',
		env: { ...process.env, ...env },
		timeout,
		killSignal: 'SIGKILL'
	});
	const ms = Date.now() - started;
	const late = signal === 'SIGKILL' ? `TIMED OUT after ${ms} ms\n` : '';
	return { passed: status === 0, output: `${late}${stderr}${stdout}`, ms };
}

/** Runs every test and stores what each one reaches. */
function record() {
	const files = fs
		.readdirSync(TESTS, { recursive: true })
		.filter((name) => name.endsWith('.test.cjs'));
	if (files.length === 0) throw new Error(`no test under ${TESTS}`);
	fs.mkdirSync(COVERAGE);
	const byMutant = new Map();
	const tests = files.map((name, index) => {
		const reachedFile = path.join(COVERAGE, `reached-${index}`);
		const run = runTest(path.join(TESTS, name), { [RECORD_TO]: reachedFile });
		if (!run.passed) throw new Error(`${name} fails without a mutant\n${run.output}`);
		const reached = JSON.parse(fs.readFileSync(reachedFile, 'utf8'));
		fs.rmSync(reachedFile);
		return { name, ms: run.ms, reached };
	});
	// The quickest first: a mutant most often dies in several files.
	tests.sort((a, b) => a.ms - b.ms);
	for (const { name, ms, reached } of tests)
		for (const mutant of reached) {
			if (!byMutant.has(mutant)) byMutant.set(mutant, []);
			byMutant.get(mutant).push({ name, ms });
		}
	if (byMutant.size === 0) throw new Error('no test reached an instrumented source');
	for (const [mutant, reaching] of byMutant)
		fs.writeFileSync(path.join(COVERAGE, `${mutant}.json`), JSON.stringify(reaching));
	fs.writeFileSync(KILLS, '');
}

/** The test that noticed the mutant nearest to this one, if any did yet. */
function nearestKiller(mutant) {
	let nearest = { distance: Infinity };
	for (const line of fs.readFileSync(KILLS, 'utf8').split('\n').filter(Boolean)) {
		const [killed, name] = line.split('\t');
		const distance = Math.abs(Number(killed) - Number(mutant));
		if (distance < nearest.distance) nearest = { distance, name };
	}
	return nearest.name;
}

/** Whether a test notices the active mutant. */
function isNoticed(mutant) {
	const reachedBy = path.join(COVERAGE, `${mutant}.json`);
	if (!fs.existsSync(reachedBy)) return false;
	const tests = JSON.parse(fs.readFileSync(reachedBy, 'utf8'));
	const likely = nearestKiller(mutant);
	tests.sort((a, b) => Number(b.name === likely) - Number(a.name === likely));
	return tests.some((test) => {
		const run = runTest(path.join(TESTS, test.name), {}, test.ms * SLOWDOWN + GRACE_MS);
		if (run.passed) return false;
		fs.appendFileSync(KILLS, `${mutant}\t${test.name}\n`);
		console.error(`${test.name}\n${run.output}`);
		return true;
	});
}

if (require.main !== module) recordAtExit(process.env[RECORD_TO]);
else {
	const mutant = process.env.__STRYKER_ACTIVE_MUTANT__;
	if (mutant === undefined) record();
	else if (isNoticed(mutant)) process.exit(1);
}
