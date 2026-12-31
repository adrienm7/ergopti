// tools/test/mutation/tools/coverage-swift/run.test.js

/**
 * ==============================================================================
 * MODULE: Launcher Coverage Command Tests
 * DESCRIPTION:
 * Runs the whole of coverage/swift.cjs over an invented Swift lane and toolchain:
 * which tests it runs, which profiles it adds, what it prints and when it fails.
 *
 * ROOT CAUSE ENCODED:
 * The command needs a toolchain no check host has. A figure that forgot a red test, or
 * counted what only a Mac compiles, would look like any other.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('test', 'coverage', 'swift.cjs');
const PASSED = { status: 0, timedOut: false, needsMac: false, output: '' };
const SOURCES = {
	'Whole.swift': 'a\nb\n',
	'Part.swift': 'a\nb\nc\nd\n',
	'Mac.swift': 'a\nb\nc\n'
};

/** An invented checkout holding the lane, its launcher and a toolchain. */
function checkout(root, { needsMac }) {
	const lane = path.join(root, tool('mutation', 'swift'));
	const sources = path.join(root, 'launcher/Sources/App');
	for (const folder of [lane, sources, path.join(root, 'usr/bin')])
		fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(path.join(root, 'usr/bin/swift'), '');
	fs.writeFileSync(path.join(lane, 'needs-mac-tests.json'), JSON.stringify(needsMac));
	for (const [name, text] of Object.entries(SOURCES))
		fs.writeFileSync(path.join(sources, name), text);
	return lane;
}

/** What llvm-cov says: two files of the launcher, one of the lane, one of its tests. */
function exported(target) {
	const file = (name, lines, functions) =>
		[
			`SF:${path.join(target, name)}`,
			`FNF:${functions.length}`,
			`FNH:${functions.filter(Boolean).length}`,
			...lines.map((runs, index) => `DA:${index + 1},${runs}`),
			`LF:${lines.length}`,
			`LH:${lines.filter(Boolean).length}`,
			'end_of_record\n'
		].join('\n');
	return [
		file('Compiled/App/Whole.swift', [10, 2], [1]),
		file('Compiled/App/Part.swift', [0, 1, 0, 0, 0, 20], []),
		file('Compiled/App/StandIn.swift', [0, 0], [0]),
		file('Tests/AppTests/Whole.swift', [1], [1])
	].join('');
}

/** The lane's package: an invented launcher, one file and a part of it for a Mac alone. */
const packageOf = (root, seen) => ({
	SPLIT: {
		macOnlySources: { 'Mac.swift': 'a window' },
		macOnlyRegions: { 'Part.swift': [], 'T.swift': [] }
	},
	LAUNCHER: path.join(root, 'launcher'),
	MODULE: 'App',
	TESTS: 'AppTests',
	macOnlyLines: () => (line) => line > 1 && line < 4,
	prepare: (tree) => {
		seen.work = path.dirname(tree);
		fs.mkdirSync(path.join(tree, 'CPOSIXCompatibility'), { recursive: true });
		return tree;
	}
});

/** The lane's cage: a run leaves a profile and answers what the world says. */
const cageOf = ({ answers = {}, tests = ['AppTests.A/one', 'AppTests.A/two'], silent }, seen) => ({
	stage: (_products, folder) => {
		fs.mkdirSync(folder);
		// The lane leaves the switch of its mutants where the profiles will go.
		fs.writeFileSync(path.join(folder, 'mutation-active'), '0');
		return folder;
	},
	listTests: () => ['ShimSelfTests.S/shim', ...tests],
	caged: async (folder, [name]) => {
		seen.ran.push(name);
		const place = path.join(folder, 'mutation-active');
		assert.deepEqual(fs.readdirSync(place), [], 'a run starts without the profiles of another');
		if (!silent) fs.writeFileSync(path.join(place, `${path.basename(name)}.profraw`), '');
		return answers[name]?.shift() ?? PASSED;
	}
});

/** The programs of the toolchain. */
const toolchainOf =
	({ breaks, elsewhere }, seen) =>
	(program, args, options) => {
		const name = path.basename(program);
		seen.tools.push([name, args]);
		if (name === breaks?.tool) return breaks.result;
		const place = 'CPOSIXCompatibility/CoverageProfile.c';
		if (name === 'swift') seen.place = fs.readFileSync(path.join(options.cwd, place), 'utf8');
		if (name === 'llvm-profdata') fs.writeFileSync(args.at(-1), '');
		const target = elsewhere ?? path.join(seen.work, 'tree');
		return { status: 0, stdout: name === 'llvm-cov' ? exported(target) : '' };
	};

/**
 * Runs the command and returns all that it did.
 * @param {object} [world] `answers`: what the cage says of a test, one per attempt.
 */
async function command(world = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'launcher-coverage-'));
	const lane = checkout(root, { needsMac: world.needsMac ?? {} });
	const seen = { ran: [], tools: [], work: null };
	const over = Promise.withResolvers();
	const bare = world.toolchain === false;
	const process_ = fakeProcess({
		argv: ['node', SCRIPT, `--lane=${world.lane ?? root}`, '--workers=1'],
		env: bare ? {} : { ERGOPTI_SWIFT_TOOLCHAIN: path.join(root, 'usr') }
	});
	Object.defineProperty(process_, 'exitCode', { set: over.resolve });
	const existsSync = (at) => !(bare && at.endsWith('bin/swift')) && fs.existsSync(at);
	try {
		const { console: said } = load(SCRIPT, {
			process: process_,
			fakes: {
				fs: { ...fs, existsSync },
				child_process: { spawnSync: toolchainOf(world, seen) },
				[path.join(lane, 'prepare-package.cjs')]: packageOf(root, seen),
				[path.join(lane, 'cage.cjs')]: cageOf(world, seen)
			}
		});
		const code = await over.promise;
		return { ...seen, code, out: said.out.join('\n'), err: said.err.join('\n') };
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

test('counts the launcher alone and lists what only a Mac compiles', async () => {
	const { code, out, ran, work, place } = await command({
		needsMac: { 'A/two': 'reads a window' }
	});
	assert.equal(code, 0);
	assert.deepEqual(ran, ['AppTests.A/one']);
	assert.match(out, /^1 tests; 1 more run only on a Mac$/m);
	assert.match(out, /^all \(2\) +4\/8 50\.00 % +1\/1 100\.00 %$/m);
	assert.match(out, /^Part\.swift +2\/6 33\.33 % +0\/0 100 %$/m);
	assert.match(out, /^Lines no test runs:\n {2}Part\.swift: 1, 3-5\n\nCompiled/m);
	assert.doesNotMatch(out, /StandIn/);
	assert.match(out, /^ {2}Mac\.swift: 3 lines, all of it \(a window\)$/m);
	assert.match(out, /^ {2}Part\.swift: 2 lines of 4$/m);
	assert.doesNotMatch(out, /T\.swift/);
	assert.match(place, /"\/tmp\/mutation-active\/%p-%m\.profraw%c"/);
	assert.equal(fs.existsSync(work), false);
});

test('adds the profiles of every test to one total', async () => {
	const { tools } = await command();
	const merges = tools.filter(([name]) => name === 'llvm-profdata').map(([, args]) => args);
	const inputs = merges.map((args) =>
		args.filter((arg) => /prof(raw|data)$/.test(arg)).map((file) => path.basename(file))
	);
	assert.deepEqual(inputs, [
		['one.profraw', 'total.profdata'],
		['total.profdata', 'two.profraw', 'total.profdata'],
		['total.profdata', 'total.profdata']
	]);
});

test('a test that passes the second time counts as passed', async () => {
	const red = { ...PASSED, status: 1 };
	const { code, ran } = await command({ answers: { 'AppTests.A/one': [red, PASSED] } });
	assert.equal(code, 0);
	assert.deepEqual(ran, ['AppTests.A/one', 'AppTests.A/one', 'AppTests.A/two']);
});

test('a test that never passes is told and fails the command', async () => {
	const red = { ...PASSED, status: 1, output: 'it broke' };
	const late = { ...PASSED, status: null, timedOut: true };
	const { code, out } = await command({
		tests: ['AppTests.A/one', 'AppTests.A/two', 'AppTests.A/three'],
		answers: {
			'AppTests.A/one': [red, red],
			'AppTests.A/two': [late, late],
			'AppTests.A/three': [{ ...PASSED, needsMac: true }]
		}
	});
	assert.equal(code, 1);
	assert.match(out, /^NOT PASSED \(red\) AppTests\.A\/one\nit broke$/m);
	assert.match(out, /^NOT PASSED \(too long\) AppTests\.A\/two$/m);
	assert.match(out, /^NOT PASSED \(needs a Mac\) AppTests\.A\/three$/m);
});

test('says what is missing or broken instead of giving a figure', async () => {
	const run = (result) => ({ breaks: { tool: 'swift', result } });
	for (const [world, said] of [
		[{ lane: '/no/such/checkout' }, /is missing: pass --lane=/],
		[{ toolchain: false }, /^no Swift toolchain/],
		[run({ error: new Error('no permission') }), /^swift could not run: no permission$/],
		[
			run({ status: 1, stdout: 'x.swift:1', stderr: ' error' }),
			/^swift failed:\nx\.swift:1 error$/
		],
		[{ elsewhere: '/other' }, /the profile names no source/]
	]) {
		const { code, err, out } = await command(world);
		assert.equal(code, 1);
		assert.match(err, said);
		assert.doesNotMatch(out, /^all/m);
	}
});

test('a test that leaves no profile adds none', async () => {
	const { tools } = await command({ silent: true });
	assert.equal(tools.filter(([name]) => name === 'llvm-profdata').length, 1);
});
