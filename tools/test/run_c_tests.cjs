// tools/test/run_c_tests.cjs

/**
 * ==============================================================================
 * MODULE: C Tests Runner
 * DESCRIPTION:
 * Compiles the test programs of the shipped C sources (c_programs.cjs) and runs
 * each of their cases, with the address and undefined behavior sanitizers.
 *
 * FEATURES & RATIONALE:
 * 1. Only the Linux programs run here: the Windows ones have their own build on
 *    a Windows runner (build_windows_nav_owner.ps1), and Wine on the host of the
 *    mutation lane.
 * 2. A program another gate runs, or that needs what a gate may not ask for (a
 *    download, a package), is only run when it is named.
 *
 * USAGE: npm run test:c -- [<program>...]
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { argumentsOf, casesOf, compilation } = require('./lib/c_compilation.cjs');
const { PROGRAMS } = require('./lib/c_programs.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

/** Runs a command and fails with what it said. */
function must(command, args, options) {
	const result = spawnSync(command, args, { encoding: 'utf8', timeout: HANG_BOUND_MS, ...options });
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(`${path.basename(command)} ${args.at(-1)}\n${result.stdout}${result.stderr}`);
}

/** Compiles one program and runs its cases; returns how many there are. */
function runProgram(program, folder) {
	const { compiler, args, link, sources, sanitizers } = compilation(program, REPO_ROOT);
	const binary = path.join(folder, program.name);
	must(compiler, [...args, ...sanitizers, ...sources, '-o', binary, ...link]);
	const names = casesOf(program);
	for (const name of names) {
		const scratch = fs.mkdtempSync(path.join(folder, 'scratch-'));
		must(binary, argumentsOf(program, name, { root: REPO_ROOT, scratch }), { cwd: scratch });
	}
	return names.length;
}

function main(asked) {
	const unknown = asked.filter((name) => !PROGRAMS.some((program) => program.name === name));
	if (unknown.length > 0) throw new Error(`no such C program: ${unknown.join(', ')}`);
	if (process.platform !== 'linux') {
		console.log('C tests: the portable programs run on Linux; Windows builds and runs its own.');
		return;
	}
	const chosen = PROGRAMS.filter(({ name, host, elsewhere }) =>
		asked.length > 0 ? asked.includes(name) : host === 'native' && !elsewhere
	);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-c-tests-'));
	try {
		for (const program of chosen) {
			if (program.host !== 'native') throw new Error(`${program.name} is a Windows program`);
			console.log(`PASS ${program.name}: ${runProgram(program, folder)} case(s)`);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`FAIL C tests: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { runProgram };
