// tools/test/coverage/go.cjs

/**
 * ==============================================================================
 * MODULE: Coverage of the Go Sources
 * DESCRIPTION:
 * Runs the tests of the Go modules the application ships and says which of their
 * statements none executed.
 *
 * FEATURES & RATIONALE:
 * 1. A statement counts as run when the tests of any package of its module run it.
 * 2. Only the files this system builds are measured: those of Windows and macOS are
 *    counted when the command runs there.
 * 3. The Go tool of the mutation lane is no part of the application and has no Go
 *    test: its own check starts it as a program, which this command cannot see.
 *
 * USAGE:  npm run coverage:go
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs } = require('../../lib/repo-paths.cjs');

const GO = abs('ergoptia.shared', 'core/network/native/go');
/** The modules, with the go.mod that names what an extracted one imports. */
const MODULES = [
	{
		folder: path.join(GO, 'native_http'),
		modfile: abs('tools.test', 'fixtures/native-http-receiving/go.mod')
	},
	{ folder: path.join(GO, 'route_plan') }
];
const PERCENT = 100;

/**
 * Reads a profile of `go test`, which tells a block once for each package that saw it.
 * @param {string} profile The text of the profile.
 * @returns {{all: number, ran: number, left: string[]}} Statements, and where those left start.
 */
function readProfile(profile) {
	const blocks = new Map();
	for (const row of profile.split('\n')) {
		const [, place, statements, runs] = /^(\S+:\d+)\.\S+ (\d+) (\d+)$/.exec(row) || [];
		if (!place) continue;
		const block = row.slice(0, row.indexOf(' '));
		const ran = Number(runs) > 0 || Boolean(blocks.get(block)?.ran);
		blocks.set(block, { place, statements: Number(statements), ran });
	}
	if (blocks.size === 0) throw new Error('the profile holds no statement');
	const count = (found) => found.reduce((sum, { statements }) => sum + statements, 0);
	const every = [...blocks.values()];
	const left = every.filter(({ ran }) => !ran);
	return { all: count(every), ran: count(every) - count(left), left: left.map((b) => b.place) };
}

/** Runs the tests of one module and returns its profile. */
function measure({ folder, modfile }, output) {
	const args = ['test', '-count=1', '-coverpkg=./...', `-coverprofile=${output}`];
	if (modfile) args.push(`-modfile=${modfile}`);
	const result = spawnSync('go', [...args, './...'], { cwd: folder, encoding: 'utf8' });
	if (result.error) throw new Error(`the Go toolchain could not run: ${result.error.message}`);
	if (result.status !== 0)
		throw new Error(`the tests of ${folder} fail:\n${result.stdout}${result.stderr}`);
	return readProfile(fs.readFileSync(output, 'utf8'));
}

/** Measures every module and prints its figure. */
function main() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'coverage-go-'));
	try {
		for (const module of MODULES) {
			const { all, ran, left } = measure(module, path.join(work, 'profile'));
			const share = ((PERCENT * ran) / all).toFixed(2);
			console.log(`${path.basename(module.folder)}: ${ran}/${all} statements, ${share} %`);
			for (const place of left) console.log(`  not run: ${place}`);
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

if (require.main === module) main();

module.exports = { readProfile };
