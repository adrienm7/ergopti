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
 * 3. A test that starts its own binary again is measured there too: Go keeps only what
 *    the first process ran, so the tests are given a program that adds the profile.
 * 4. A statement left has its reason in go-reasons.json, or the command fails; so does
 *    a reason that names nothing left. That is the floor: nothing unexplained.
 * 5. The Go tool of the mutation lane is no part of the application and has no Go
 *    test: its own check starts it as a program, which this command does not see.
 *
 * USAGE:  npm run coverage:go    (Linux or macOS)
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
const REASONS = path.join(__dirname, 'go-reasons.json');
/** Starts a test binary under the name of the next script, which the tests start again. */
const FIRST =
	'export ERGOPTI_GO_TEST_BINARY="$1"; shift; exec -a "$ERGOPTI_GO_AGAIN" "$ERGOPTI_GO_TEST_BINARY" "$@"\n';
const AGAIN =
	'#!/bin/bash\nexec -a "$0" "$ERGOPTI_GO_TEST_BINARY" "$@" "-test.coverprofile=$ERGOPTI_GO_AGAIN.$$.profile"\n';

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

/** Runs the tests of one module and returns what they left, each place as a file and a line. */
function measure({ folder, modfile }, work) {
	const again = path.join(work, 'again');
	const first = path.join(work, 'first.sh');
	const output = path.join(work, 'first.profile');
	fs.writeFileSync(first, FIRST);
	fs.writeFileSync(again, AGAIN, { mode: 0o755 });
	const args = ['test', '-count=1', '-coverpkg=./...', `-coverprofile=${output}`];
	if (modfile) args.push(`-modfile=${modfile}`);
	const result = spawnSync('go', [...args, '-exec', `bash ${first}`, './...'], {
		cwd: folder,
		encoding: 'utf8',
		env: { ...process.env, ERGOPTI_GO_AGAIN: again }
	});
	if (result.error) throw new Error(`the Go toolchain could not run: ${result.error.message}`);
	if (result.status !== 0)
		throw new Error(`the tests of ${folder} fail:\n${result.stdout}${result.stderr}`);
	const profiles = fs.readdirSync(work).filter((name) => name.endsWith('.profile'));
	const read = (name) => fs.readFileSync(path.join(work, name), 'utf8');
	const [, module] = /^module (\S+)$/m.exec(fs.readFileSync(path.join(folder, 'go.mod'), 'utf8'));
	const { left, ...counts } = readProfile(profiles.map(read).join('\n'));
	return { ...counts, left: left.map((place) => place.slice(module.length + 1)) };
}

/**
 * Joins the statements left with their reasons.
 * @param {string[]} left Places, as a file of the module and a line.
 * @param {{file: string, source: string, reason: string}[]} reasons Those of the module.
 * @param {(file: string) => string} read The text of a file of the module.
 * @returns {{explained: string[], open: string[], stale: string[]}}
 */
function explain(left, reasons, read) {
	const waiting = [...reasons];
	const found = { explained: [], open: [], stale: [] };
	for (const place of left) {
		const [file, line] = place.split(':');
		const source = read(file).split('\n')[Number(line) - 1].trim();
		const at = waiting.findIndex((entry) => entry.file === file && entry.source === source);
		if (at < 0) found.open.push(`${place}: ${source}`);
		else found.explained.push(`${place}: ${waiting.splice(at, 1)[0].reason}`);
	}
	found.stale = waiting.map(({ file, source }) => `${file}: ${source}`);
	return found;
}

/** Measures every module and prints its figure. @returns {boolean} Whether all is explained. */
function main() {
	if (process.platform === 'win32') throw new Error('run this on Linux or macOS');
	const reasons = JSON.parse(fs.readFileSync(REASONS, 'utf8'));
	let whole = true;
	for (const module of MODULES) {
		const name = path.basename(module.folder);
		const work = fs.mkdtempSync(path.join(os.tmpdir(), 'coverage-go-'));
		try {
			const { all, ran, left } = measure(module, work);
			const read = (file) => fs.readFileSync(path.join(module.folder, file), 'utf8');
			const { explained, open, stale } = explain(left, reasons[name] || [], read);
			console.log(`${name}: ${ran}/${all} statements, ${((PERCENT * ran) / all).toFixed(2)} %`);
			for (const place of explained) console.log(`  not run, ${place}`);
			for (const place of open) console.log(`  NO TEST AND NO REASON ${place}`);
			for (const place of stale) console.log(`  STALE REASON ${place}`);
			whole &&= open.length + stale.length === 0;
		} finally {
			fs.rmSync(work, { recursive: true, force: true });
		}
	}
	return whole;
}

if (require.main === module) process.exitCode = main() ? 0 : 1;

module.exports = { explain, readProfile };
