// tools/test/coverage/swift.cjs

/**
 * ==============================================================================
 * MODULE: Coverage of the macOS Launcher
 * DESCRIPTION:
 * Runs the launcher's tests on Linux and says which lines and functions of its
 * Swift sources they execute, and which lines none does.
 *
 * FEATURES & RATIONALE:
 * 1. The package, the cage and the list of tests only a Mac can run are those of the
 *    Swift mutation lane, so both measures see the same program.
 * 2. Most roles of the launcher are ended by their test, with SIGKILL or _exit, which
 *    keep no profile: the counters live in the file itself, written as they change.
 * 3. A role starts with an environment of its own: the place of the profiles is
 *    compiled in rather than passed.
 * 4. What only a Mac compiles is listed apart with its lines, never counted as run.
 * 5. It measures and holds no floor.
 *
 * USAGE:  npm run coverage:swift [-- --lane=<checkout>] [-- --workers=<n>]
 *         ERGOPTI_SWIFT_TOOLCHAIN names the usr folder of Swift 6.1.2 (/opt/swift/usr).
 *         --lane measures the launcher of another checkout, the one holding the lane.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { parseArgs } = require('node:util');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const LANE = rel('tools', 'mutation/swift');
const TOOLCHAINS = [process.env.ERGOPTI_SWIFT_TOOLCHAIN, '/opt/swift/usr'];
/**
 * The one path every process of the cage can write to: its link to the folder of the
 * run. The switch of the mutants sits there in the lane; no mutant is compiled here.
 */
const PROFILES = '/tmp/mutation-active';
/** One file per process and program (%p, %m), whose counters are the file itself (%c). */
const PLACE = `const char __llvm_profile_filename[] = "${PROFILES}/%p-%m.profraw%c";\n`;
const FLAGS = [
	'--enable-code-coverage',
	'-Xswiftc',
	'-Xllvm',
	'-Xswiftc',
	'-runtime-counter-relocation'
];
const TEST_TIMEOUT_MS = 120_000;
const ATTEMPTS = 2;
const OUTPUT_BYTES = 1024 * 1024 * 1024;
const PERCENT = 100;
const TOLD_BYTES = 2000;

/** Runs a program of the toolchain and returns what it printed. */
function swift(name, args, options = {}) {
	const folder = TOOLCHAINS.find((one) => one && fs.existsSync(path.join(one, 'bin/swift')));
	if (!folder) throw new Error('no Swift toolchain: set ERGOPTI_SWIFT_TOOLCHAIN to its usr folder');
	const result = spawnSync(path.join(folder, 'bin', name), args, {
		encoding: 'utf8',
		maxBuffer: OUTPUT_BYTES,
		...options
	});
	if (result.error) throw new Error(`${name} could not run: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`${name} failed:\n${result.stdout}${result.stderr}`);
	return result.stdout;
}

/** The Swift lane of a checkout. */
function openLane(checkout) {
	const folder = path.join(checkout, LANE);
	if (!fs.existsSync(folder))
		throw new Error(`${folder} is missing: pass --lane=<a checkout that holds the Swift lane>`);
	return {
		...require(path.join(folder, 'prepare-package.cjs')),
		...require(path.join(folder, 'cage.cjs')),
		needsMac: JSON.parse(fs.readFileSync(path.join(folder, 'needs-mac-tests.json'), 'utf8'))
	};
}

/** Compiles the launcher and its tests with counters, and returns the folder of the programs. */
function build(lane, work, workers) {
	const target = lane.prepare(path.join(work, 'tree'));
	fs.writeFileSync(path.join(target, 'CPOSIXCompatibility/CoverageProfile.c'), PLACE);
	swift('swift', ['build', '-j', String(workers), '--build-tests', ...FLAGS], { cwd: target });
	return { target, products: path.join(target, '.build/debug') };
}

/** Runs one test and adds what it executed to the profile of its worker. */
async function runTest(lane, folder, test) {
	const profiles = path.join(folder, path.basename(PROFILES));
	const total = path.join(folder, 'total.profdata');
	let result = null;
	for (let attempt = 0; attempt < ATTEMPTS && result?.status !== 0; attempt += 1) {
		fs.rmSync(profiles, { recursive: true, force: true });
		fs.mkdirSync(profiles);
		result = await lane.caged(folder, [test], TEST_TIMEOUT_MS);
	}
	const written = fs.readdirSync(profiles).map((name) => path.join(profiles, name));
	const inputs = fs.existsSync(total) ? [total, ...written] : written;
	if (written.length > 0)
		swift('llvm-profdata', ['merge', '-sparse', '-failure-mode=all', ...inputs, '-o', total]);
	if (result.needsMac) return { test, state: 'needs a Mac' };
	return result.status === 0
		? null
		: {
				test,
				state: result.timedOut ? 'too long' : 'red',
				output: result.output.slice(-TOLD_BYTES)
			};
}

/** Writes line numbers as ranges: « 3, 5-8 ». */
const ranges = (lines) =>
	lines
		.reduce((found, line) => {
			const last = found.at(-1);
			if (last?.[1] === line - 1) last[1] = line;
			else found.push([line, line]);
			return found;
		}, [])
		.map(([first, last]) => (first === last ? `${first}` : `${first}-${last}`))
		.join(', ');

/**
 * Reads `llvm-cov export -format=lcov`, for the launcher's own files alone: the lane
 * compiles a few of its own beside them.
 * @param {string} exported One record per file, its lines after SF.
 * @param {string} compiled The folder the launcher's sources are compiled in.
 * @param {string} sources The folder they come from.
 * @returns {{name: string, lines: {all: number, ran: number}, functions: {all: number, ran: number}, left: number[]}[]}
 */
function readExport(exported, compiled, sources) {
	const found = [];
	for (const record of exported.split('end_of_record\n')) {
		const [, file] = /^SF:(.+)$/m.exec(record) || [];
		if (!file || path.dirname(file) !== compiled) continue;
		if (!fs.existsSync(path.join(sources, path.basename(file)))) continue;
		const count = (key) => Number(new RegExp(`^${key}:(\\d+)$`, 'm').exec(record)[1]);
		found.push({
			name: path.basename(file),
			lines: { all: count('LF'), ran: count('LH') },
			functions: { all: count('FNF'), ran: count('FNH') },
			left: [...record.matchAll(/^DA:(\d+),0$/gm)].map(([, line]) => Number(line))
		});
	}
	if (found.length === 0) throw new Error(`the profile names no source of ${sources}`);
	return found.sort((a, b) => a.name.localeCompare(b.name));
}

const share = ({ all, ran }) =>
	`${ran}/${all} ${all ? ((PERCENT * ran) / all).toFixed(2) : PERCENT} %`;
const row = (name, lines, functions) =>
	`${name.padEnd(52)} ${share(lines).padStart(22)} ${share(functions).padStart(22)}`;

/** The table of the files, their total first. */
function table(files) {
	const sum = (kind) => ({
		all: files.reduce((total, file) => total + file[kind].all, 0),
		ran: files.reduce((total, file) => total + file[kind].ran, 0)
	});
	return [
		`${' '.repeat(52)} ${'lines'.padStart(22)} ${'functions'.padStart(22)}`,
		row(`all (${files.length})`, sum('lines'), sum('functions')),
		...files.map(({ name, lines, functions }) => row(name, lines, functions))
	];
}

const sourcesOf = ({ LAUNCHER, MODULE }) => path.join(LAUNCHER, 'Sources', MODULE);

/** The lines of the launcher no Linux build holds, each file with why or how many. */
function macOnly(lane) {
	const { SPLIT, macOnlyLines } = lane;
	const sources = sourcesOf(lane);
	const linesOf = (name) =>
		fs.readFileSync(path.join(sources, name), 'utf8').split('\n').length - 1;
	const files = Object.entries(SPLIT.macOnlySources).map(
		([name, why]) => `${name}: ${linesOf(name)} lines, all of it (${why})`
	);
	const parts = Object.keys(SPLIT.macOnlyRegions)
		.filter((name) => fs.existsSync(path.join(sources, name)))
		.map((name) => {
			const only = macOnlyLines(name);
			const lines = Array.from({ length: linesOf(name) }, (_, index) => index + 1).filter(only);
			return `${name}: ${lines.length} lines of ${linesOf(name)}`;
		});
	return [...files, ...parts];
}

/** Runs every test this host can, shared between the workers. @returns {Promise<object[]>} Those that did not pass. */
async function runTests(lane, products, work, workers) {
	const program = { program: lane.MODULE, bundle: `${lane.MODULE}LinuxPackageTests.xctest` };
	const folders = Array.from({ length: workers }, (_, index) =>
		lane.stage(products, path.join(work, `worker-${index}`), program)
	);
	const known = (test) => test.slice(test.indexOf('.') + 1);
	const waiting = lane
		.listTests(folders[0])
		.filter((test) => test.startsWith(`${lane.TESTS}.`) && !(known(test) in lane.needsMac));
	console.log(
		`${waiting.length} tests; ${Object.keys(lane.needsMac).length} more run only on a Mac`
	);
	const missed = [];
	await Promise.all(
		folders.map(async (folder) => {
			for (let test = waiting.shift(); test; test = waiting.shift()) {
				const failure = await runTest(lane, folder, test);
				if (failure) missed.push(failure);
			}
		})
	);
	return missed;
}

/** What the tests executed, file by file. */
function report(lane, target, products, work) {
	const total = path.join(work, 'total.profdata');
	const parts = fs
		.readdirSync(work)
		.map((name) => path.join(work, name, 'total.profdata'))
		.filter((file) => fs.existsSync(file));
	swift('llvm-profdata', ['merge', '-sparse', ...parts, '-o', total]);
	const [first, second] = [`${lane.MODULE}LinuxPackageTests.xctest`, lane.MODULE];
	const args = ['export', '-format=lcov', `-instr-profile=${total}`];
	const programs = [path.join(products, first), '-object', path.join(products, second)];
	const exported = swift('llvm-cov', [...args, ...programs]);
	return readExport(exported, path.join(target, 'Compiled', lane.MODULE), sourcesOf(lane));
}

/** Measures the launcher. @returns {Promise<boolean>} Whether every test passed. */
async function main() {
	const { values } = parseArgs({
		args: process.argv.slice(2),
		options: {
			lane: { type: 'string', default: REPO_ROOT },
			workers: { type: 'string', default: String(os.availableParallelism()) }
		}
	});
	const lane = openLane(path.resolve(values.lane));
	const workers = Number(values.workers);
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'coverage-swift-'));
	try {
		const { target, products } = build(lane, work, workers);
		const missed = await runTests(lane, products, work, workers);
		const files = report(lane, target, products, work);
		for (const line of table(files)) console.log(line);
		console.log('\nLines no test runs:');
		for (const { name, left } of files.filter((file) => file.left.length > 0))
			console.log(`  ${name}: ${ranges(left)}`);
		console.log('\nCompiled only on a Mac, not in the figure:');
		for (const line of macOnly(lane)) console.log(`  ${line}`);
		for (const { test, state, output } of missed)
			console.log(`\nNOT PASSED (${state}) ${test}${output ? `\n${output}` : ''}`);
		return missed.length === 0;
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

main().then(
	(passed) => {
		process.exitCode = passed ? 0 : 1;
	},
	(error) => {
		console.error(error.message);
		process.exitCode = 1;
	}
);
