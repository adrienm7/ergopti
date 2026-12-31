// tools/coverage/phones/swift.cjs

/**
 * ==============================================================================
 * MODULE: Swift Tests Of The iPhone, Measured
 * DESCRIPTION:
 * Runs the tests of the iOS keyboard that need no screen, then the questions every
 * word engine answers, and holds what neither runs to the ledger (gate.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Optimized: every layout and every hotstring case then take seconds, not minutes.
 *    A read past the end of the data still ends the tests, as it ends the keyboard.
 * 2. The replay checks no answer here: test-word-context.cjs compares each one with
 *    those of the other engines, and both run in the same job.
 * 3. The measure is Linux's alone. Xcode has another compiler, whose regions differ,
 *    and its files with a screen are built by the simulator run only. Here their names
 *    alone are held (ios-names.cjs).
 * ==============================================================================
 */

'use strict';

const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { CATALOG, inParts, languageNames, wordLines } = require('../../test/lib/word-lines.cjs');
const { checkNames } = require('../../lib/ios-names.cjs');
const { judge } = require('./gate.cjs');
const { read } = require('./llvm.cjs');

const APP = repoPaths.abs('ergoptia.ios');
const SOURCES = [
	path.join(APP, 'src', 'core'),
	repoPaths.abs('dictionary.package', 'src', 'ios', 'engine')
];
const REPLAY = 'word-replay';
const PLACES = ['--package-path', APP, '--scratch-path', path.join(APP, 'out', 'core')];
const FLAGS = [
	...['-c', 'release', '-Xswiftc', '-enable-testing'],
	...['-Xswiftc', '-assert-config', '-Xswiftc', 'Debug']
];
/** The report of every source with its regions is some megabytes. */
const REPORT_BYTES = 2 ** 28;

/** Runs a program and answers what it printed when asked to; its failure is ours. */
function run(program, args, { quiet = false } = {}) {
	const result = spawnSync(program, args, {
		stdio: ['inherit', quiet ? 'pipe' : 'inherit', 'inherit'],
		encoding: 'utf8',
		maxBuffer: REPORT_BYTES
	});
	if (result.error) throw result.error;
	if (result.status !== 0) throw new Error(`${path.basename(program)} failed (${result.status})`);
	return result.stdout;
}

/** The tool of LLVM that comes with this Swift: another version may not read its records. */
function tool(name) {
	const { paths } = JSON.parse(run('swift', ['-print-target-info'], { quiet: true }));
	const beside = path.join(paths.runtimeResourcePath, '../../bin', name);
	if (!fs.existsSync(beside)) throw new Error(`${name} is missing beside swift`);
	return beside;
}

/** Asks one part of the questions, with a record of its own. */
function replay(program, input, record) {
	return new Promise((resolve, reject) => {
		const child = spawn(program, [CATALOG, ...languageNames()], {
			stdio: ['pipe', 'ignore', 'inherit'],
			env: { ...process.env, LLVM_PROFILE_FILE: record }
		});
		child.on('error', reject);
		child.on('close', (status) =>
			status === 0 ? resolve(record) : reject(new Error(`${REPLAY} failed (${status})`))
		);
		child.stdin.end(input);
	});
}

/**
 * What a build of Swift left: the program of the tests, and the folder of its modules. Swift 6.4 builds with another
 * tool, which gives each target a library of its own beside its modules; the ones before put all tests in one program.
 * @param {string} built The folder « swift build --show-bin-path » names.
 * @returns {{suite: string, modules: string}}
 */
function productsOf(built) {
	const names = fs.readdirSync(built).sort();
	const suites = names.filter((name) => /(?:PackageTests\.xctest|Tests\.so)$/.test(name));
	if (suites.length !== 1)
		throw new Error(`one test program expected in ${built}, found: ${suites.join(', ') || 'none'}`);
	const modules = names.includes('Modules') ? path.join(built, 'Modules') : built;
	return { suite: path.join(built, suites[0]), modules };
}

/** How the ledger names a source: by its file, since no two have one name; null when it is not ours. */
function nameOf(file) {
	return SOURCES.some((folder) => file.startsWith(folder + path.sep)) ? path.basename(file) : null;
}

/** Runs the tests without a measure, as a Mac does. */
function plain() {
	run('swift', ['test', ...PLACES, ...FLAGS]);
}

/**
 * Runs everything and judges it.
 * @param {{raise?: boolean, places?: boolean}} options What judge() takes.
 */
async function measured(options) {
	const where = [...PLACES, '--enable-code-coverage', ...FLAGS];
	run('swift', ['test', ...where]);
	run('swift', ['build', ...where, '--product', REPLAY]);
	const built = run('swift', ['build', ...where, '--show-bin-path'], { quiet: true }).trim();
	const { suite, modules } = productsOf(built);
	await checkNames(modules);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ios-coverage-'));
	try {
		const program = path.join(built, REPLAY);
		const parts = inParts(wordLines(), os.availableParallelism());
		const records = await Promise.all(
			parts.map((input, part) => replay(program, input, path.join(folder, `${part}.profraw`)))
		);
		const all = path.join(folder, 'all.profdata');
		const tests = path.join(built, 'codecov', 'default.profdata');
		run(tool('llvm-profdata'), ['merge', '-sparse', tests, ...records, '-o', all]);
		const report = run(
			tool('llvm-cov'),
			['export', `-instr-profile=${all}`, suite, '-object', program],
			{ quiet: true }
		);
		const found = read(JSON.parse(report), nameOf, (file) => fs.readFileSync(file, 'utf8'));
		judge(found, path.join(APP, 'tests'), options);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { measured, plain, productsOf };
