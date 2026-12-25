// tools/mutation/modules/optimizer.harness.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness of the « optimizer » Lot
 * DESCRIPTION:
 * The command optimizer.stryker.mjs runs for each mutant, and the verdict of
 * the run once it is over.
 *
 * USAGE:
 *   <this file>             as Stryker: without an active mutant, runs every
 *                           test file and notes which mutants each one reaches;
 *                           with one, runs the files that reach it until one fails
 *   <this file> --verdict   reads Stryker's report: any mutant alive that
 *                           optimizer.equivalents.json does not name fails, and so
 *                           does an entry that names none
 *
 * FEATURES & RATIONALE:
 * 1. The files that killed the mutants nearby run first: a mutant dies in one
 *    file instead of the thirty that may reach it.
 * 2. A process the system ended says nothing of the mutant: it runs again, and
 *    the run fails rather than count it killed.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const PRELOAD = path.join(__dirname, 'optimizer.preload.cjs');
const EQUIVALENTS = path.join(__dirname, 'optimizer.equivalents.json');
const REPORT = path.join(REPO_ROOT, 'reports', 'mutation', 'optimizer.json');
// In the copy of the repository Stryker works in, which it removes at the end.
const REACHED = path.join(REPO_ROOT, 'optimizer-reached.json');
const KILLS = path.join(REPO_ROOT, 'optimizer-kills.txt');
const TEST_GLOBS = [
	rel('optimizer', 'tests', '*', 'unit', '*.test.js'),
	rel('corpus', 'tests', 'common', 'unit', '*.test.js'),
	rel('packages', 'features', 'emulator', 'tests', 'web', '*', '*.test.js'),
	rel('tools.test', 'test-layout-optimizer-search.cjs')
];
const HEAP_MB = 1500;
const TRIES = 3;
// Ten times the slowest test file on a loaded machine: a mutant still running is a loop.
const FILE_LIMIT_MS = 60000;
// Mutants are numbered along the source: how near two of them count as neighbours.
const NEAR = 60;
const ALIVE = ['Survived', 'NoCoverage'];
const MIN_REASON = 20;

/** Runs one test file; its exit code and what it printed. */
function run(file, env) {
	const flags = ['--experimental-strip-types', '--no-warnings', `--max-old-space-size=${HEAP_MB}`];
	const { NODE_TEST_CONTEXT: _, ...own } = process.env;
	for (let left = TRIES; left > 0; left--) {
		const { signal, status, stdout, stderr } = spawnSync(
			process.execPath,
			[...flags, '--require', PRELOAD, file],
			{ cwd: REPO_ROOT, encoding: 'utf8', env: { ...own, ...env }, timeout: FILE_LIMIT_MS }
		);
		// Node aborts itself when a mutant fills its memory: that is the mutant's doing.
		if (signal !== 'SIGKILL') return { status: status ?? 1, output: `${stdout}\n${stderr}` };
	}
	throw new Error(`${file} was ended by the system ${TRIES} times`);
}

/** The dry run: every test green, and the files that reach each mutant. */
function measure() {
	const files = fs.globSync(TEST_GLOBS, { cwd: REPO_ROOT }).sort();
	if (files.length === 0) throw new Error('the optimizer lot has no test');
	const noted = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'optimizer-')), 'reached');
	const reached = {};
	for (const file of files) {
		const began = Date.now();
		const { status, output } = run(file, { MUTATION_COVERAGE: noted });
		if (status !== 0) throw new Error(`${file} fails without a mutant:\n${output}`);
		const took = Date.now() - began;
		// Each vm context notes its own: a test that opens two pages names a mutant twice.
		for (const id of new Set(fs.readFileSync(noted, 'utf8').split(',').filter(Boolean)))
			(reached[id] ||= []).push({ file, took });
	}
	fs.rmSync(path.dirname(noted), { recursive: true });
	fs.writeFileSync(REACHED, JSON.stringify(reached));
	fs.writeFileSync(KILLS, '');
}

/** The files that reach a mutant: those that killed its neighbours, then the quickest. */
function candidates(mutant) {
	const deadly = {};
	for (const line of fs.readFileSync(KILLS, 'utf8').split('\n')) {
		const [id, file] = line.split('\t');
		if (file && Math.abs(id - mutant) <= NEAR) deadly[file] = (deadly[file] || 0) + 1;
	}
	const files = JSON.parse(fs.readFileSync(REACHED, 'utf8'))[mutant] || [];
	return files
		.sort((a, b) => (deadly[b.file] || 0) - (deadly[a.file] || 0) || a.took - b.took)
		.map(({ file }) => file);
}

/** Judges the active mutant: the exit code says whether a test noticed it. */
function judge(mutant) {
	const killer = candidates(mutant).find((file) => run(file, {}).status !== 0);
	if (!killer) return;
	fs.appendFileSync(KILLS, `${mutant}\t${killer}\n`);
	process.exitCode = 1;
}

/** The text a mutant replaces, on one line. */
function originalOf(source, { start, end }) {
	const lines = source.split('\n').slice(start.line - 1, end.line);
	lines[lines.length - 1] = lines[lines.length - 1].slice(0, end.column - 1);
	lines[0] = lines[0].slice(start.column - 1);
	return lines.join(' ').replace(/\s+/g, ' ').trim();
}

/** The mutants alive in Stryker's report, as an equivalent names them. */
function alive() {
	const { files } = JSON.parse(fs.readFileSync(REPORT, 'utf8'));
	return Object.entries(files).flatMap(([file, { source, mutants }]) =>
		mutants
			.filter(({ status }) => ALIVE.includes(status))
			.map(({ location, replacement }) => ({
				file,
				line: location.start.line,
				source: source.split('\n')[location.start.line - 1].trim(),
				original: originalOf(source, location),
				replacement: replacement.replace(/\s+/g, ' ').trim()
			}))
	);
}

/** Holds the last run to the equivalents: none missing, none stale. */
function verdict() {
	// An entry names its file from a folder of the path manifest: {optimizer}/….
	const listed = JSON.parse(fs.readFileSync(EQUIVALENTS, 'utf8')).map((entry) => ({
		...entry,
		file: entry.file.replace(/^\{([^}]+)\}/, (_, id) => rel(id))
	}));
	const mutated = new Set(Object.keys(JSON.parse(fs.readFileSync(REPORT, 'utf8')).files));
	const same = (a, b) =>
		['file', 'source', 'original', 'replacement'].every((key) => a[key] === b[key]);
	const left = alive();
	const missed = left.filter((mutant) => !listed.some((entry) => same(entry, mutant)));
	// A run of some files says nothing of the others' entries.
	const stale = listed.filter(
		(entry) => mutated.has(entry.file) && !left.some((mutant) => same(entry, mutant))
	);
	for (const { file, line, original, replacement } of missed)
		console.log(`ALIVE ${file}:${line} ${original} -> ${replacement}`);
	for (const { file, original, replacement } of stale)
		console.log(`STALE ${file}: ${original} -> ${replacement}`);
	const mute = listed.filter(({ reason }) => !reason || reason.length < MIN_REASON);
	for (const { file, original } of mute) console.log(`NO REASON ${file}: ${original}`);
	console.log(
		`${left.length} alive, ${missed.length} not explained, ${stale.length} stale, over ${mutated.size} file(s)`
	);
	if (missed.length + stale.length + mute.length > 0) process.exitCode = 1;
}

const mutant = process.env.__STRYKER_ACTIVE_MUTANT__;
if (process.argv.includes('--verdict')) verdict();
else if (mutant === undefined) measure();
else judge(mutant);
