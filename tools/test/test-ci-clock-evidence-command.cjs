// tools/test/test-ci-clock-evidence-command.cjs

/**
 * ==============================================================================
 * MODULE: CI Clock Evidence Command Test
 * DESCRIPTION:
 * Runs `begin` and `judge` on a planted checkout and payload, reads every file
 * they leave, and the single line a refused run prints.
 *
 * ROOT CAUSE ENCODED:
 * The verdict folder of a refused judgment, the refusal of a source edited
 * between two receipts and the command line itself were never run, so a lost
 * NOT_RECEIVED record or a judged stale source stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const planted = require('./fixtures/planted-clock-evidence.cjs');
const repo = require('./fixtures/planted-clock-repository.cjs');

const { base, evidence, put } = repo;

if (process.platform === 'win32') {
	console.log('SKIP ci-clock-evidence-command: the receiver reads POSIX file modes.');
	process.exit(0);
}

const SCRIPT = require.resolve('../ci/verdicts/native_http_clock_evidence.cjs');
const REFUSED = 'NATIVE_HTTP_CLOCK refused; native acceptance and factory remain unqualified.\n';
const root = planted.scratch('clock-command-');

/** Runs main and returns its status with what it printed. */
function invoke(args, repository) {
	const printed = { out: [], err: [] };
	const { log, error } = console;
	console.log = (line) => printed.out.push(line);
	console.error = (line) => printed.err.push(line + '\n');
	try {
		return { status: evidence.main(args, repository), ...printed };
	} finally {
		Object.assign(console, { log, error });
	}
}

const epochArgs = (epoch) => [epoch.candidate, epoch.run_id, epoch.run_attempt, epoch.architecture];

/** A checkout whose inventory holds nested values, begun as the workflow does. */
function begun(statuses = [0, 0, 0]) {
	const fixture = repo.plantedRepository(root);
	Object.assign(fixture.inventory, {
		list: [[1, 2]],
		pair: [1, 2],
		tree: { a: { b: 1 }, c: 2 },
		named: { a: 1 }
	});
	base.sourceReceipt = () => structuredClone(fixture.inventory);
	const work = fs.mkdtempSync(path.join(root, 'work-'));
	const before = path.join(work, 'clock', 'source-before.json');
	const cache = path.join(work, 'clock', 'private-cache');
	fs.mkdirSync(cache, { recursive: true });
	fs.chmodSync(cache, 0o700);
	const result = invoke(['begin', ...epochArgs(fixture.epoch), before], fixture.repository);
	assert.equal(result.status, 0, result.err.join(''));
	const source = JSON.parse(fs.readFileSync(before, 'utf8'));
	const payload = planted.plantedPayload(work, { source });
	const [owned, native, client] = statuses.map((status) => ({ command: status, capture: 0 }));
	const roster = path.join(work, 'statuses.json');
	fs.writeFileSync(
		roster,
		JSON.stringify({
			schema: 1,
			owned_process: owned,
			public_native: native,
			independent_client: client
		})
	);
	const outputs = path.join(work, 'outputs');
	fs.mkdirSync(outputs);
	const verdict = path.join(outputs, 'clock-verdict.json');
	const judge = ['judge', before, payload.directory, roster, ...epochArgs(fixture.epoch), verdict];
	return { ...fixture, source, before, cache, outputs, verdict, judge };
}

const left = (run) => fs.readdirSync(run.outputs).sort();

function beginWrites() {
	const run = begun();
	const stat = fs.lstatSync(run.cache);
	assert.deepEqual(run.source.private_cache, { device: stat.dev, inode: stat.ino, empty: true });
	const text = fs.readFileSync(run.before, 'utf8');
	assert.equal(text, JSON.stringify(run.source, null, 2) + '\n');
	assert.equal(fs.statSync(run.before).mode & 0o777, 0o600);
	const again = invoke(['begin', ...epochArgs(run.epoch), run.before], run.repository);
	assert.deepEqual([again.status, again.err.join('')], [1, REFUSED]);
	assert.equal(fs.readFileSync(run.before, 'utf8'), text, 'a receipt is never overwritten');
}

function judgeWrites() {
	const run = begun();
	const result = invoke(run.judge, run.repository);
	assert.deepEqual(result, {
		status: 0,
		out: ['NATIVE_HTTP_CLOCK consistency=true official=pending factory=held'],
		err: []
	});
	assert.deepEqual(left(run), ['clock-verdict.json', 'source-after.json', 'source-final.json']);
	const verdict = JSON.parse(fs.readFileSync(run.verdict, 'utf8'));
	assert.deepEqual(verdict.source, run.source);
	assert.equal(verdict.native_controls_all_passed, true);
	assert.equal(verdict.native_control_results.schema, 1);
	for (const failing of [0, 1, 2]) {
		const statuses = [0, 0, 0];
		statuses[failing] = 1;
		const partly = begun(statuses);
		assert.equal(invoke(partly.judge, partly.repository).status, 0);
		const read = JSON.parse(fs.readFileSync(partly.verdict, 'utf8'));
		assert.equal(read.native_controls_all_passed, false, 'role ' + failing);
	}
}

function changedBeforeReceipt() {
	const changes = {
		'regrouped list': (s) => (s.list = [1, [2]]),
		'closed early': (s) => (s.list = [[1], 2]),
		'joined numbers': (s) => (s.pair = [12]),
		'list as an object': (s) => (s.pair = { 0: 1, 1: 2 }),
		'moved brace': (s) => (s.tree = { a: { b: 1, c: 2 } }),
		'renamed field': (s) => (s.named = { b: 1 })
	};
	for (const [label, change] of Object.entries(changes)) {
		const run = begun();
		const receipt = structuredClone(run.source);
		change(receipt.original_source);
		fs.writeFileSync(run.before, JSON.stringify(receipt));
		const result = invoke(run.judge, run.repository);
		assert.deepEqual([result.status, result.err.join('')], [1, REFUSED], label);
		assert.equal(fs.existsSync(run.verdict), false, label);
	}
}

/** A receipt that cannot be taken leaves a record naming the run it was for. */
function notReceived() {
	const record = (run, name) =>
		JSON.parse(fs.readFileSync(path.join(run.outputs, name + '-not-received.json'), 'utf8'));
	const expected = (run) => ({
		schema: 1,
		state: 'NOT_RECEIVED',
		candidate: run.epoch.candidate,
		run_id: '123',
		run_attempt: '2',
		architecture: 'arm64'
	});
	const early = begun();
	put(early.repository, evidence.INPUTS[0], 'edited\n');
	assert.equal(invoke(early.judge, early.repository).status, 1);
	assert.deepEqual(left(early), ['source-after-not-received.json']);
	assert.deepEqual(record(early, 'source-after'), expected(early));
	const late = begun();
	let calls = 0;
	// Each receipt asks the other reader twice: the third call opens the final one.
	base.sourceReceipt = () => {
		if (++calls > 2) throw new Error('gone');
		return structuredClone(late.inventory);
	};
	assert.equal(invoke(late.judge, late.repository).status, 1);
	assert.deepEqual(left(late), ['source-after.json', 'source-final-not-received.json']);
	assert.deepEqual(record(late, 'source-final'), expected(late));
}

function sourceMovesWhileJudging() {
	const run = begun();
	let calls = 0;
	base.sourceReceipt = () =>
		++calls > 2 ? { ...run.inventory, moved: true } : structuredClone(run.inventory);
	assert.equal(invoke(run.judge, run.repository).status, 1);
	assert.deepEqual(left(run), ['source-after.json', 'source-final.json']);
}

function argumentsAreChecked() {
	const run = begun();
	// Beside a private cache the workflow would admit, so only the arguments refuse.
	const fresh = path.join(path.dirname(run.before), 'never-written.json');
	const six = ['begin', ...epochArgs(run.epoch), fresh];
	for (const args of [
		['other', ...six.slice(1)],
		six.slice(0, 5),
		[...six, 'extra'],
		['other', ...run.judge.slice(1)],
		run.judge.slice(0, 8),
		[]
	]) {
		const result = invoke(args, run.repository);
		assert.deepEqual([result.status, result.err.join('')], [1, REFUSED], args.join(' '));
	}
	assert.equal(fs.existsSync(fresh), false);
	assert.deepEqual(left(run), []);
}

function checkoutDefaultsToThisOne() {
	const asked = [];
	base.sourceReceipt = (repository) => {
		asked.push(repository);
		throw new Error('enough');
	};
	const result = invoke(['begin', 'a'.repeat(40), '1', '1', 'arm64', path.join(root, 'unused')]);
	assert.equal(result.status, 1);
	assert.deepEqual(asked, [REPO_ROOT]);
}

/** Runs a program in a child process with the other reader replaced. */
function child(program, args, sources = {}) {
	const reader = require.resolve('../diagnostics/macos/xctest/native_pac_source_evidence.cjs');
	const preload = path.join(root, 'preload.cjs');
	fs.writeFileSync(
		preload,
		`const reader = require(${JSON.stringify(reader)});\n` +
			'reader.sourceReceipt = () => { process.stdout.write("asked\\n"); ' +
			`return { sources: ${JSON.stringify(sources)} }; };\n`
	);
	return spawnSync(process.execPath, ['-r', preload, ...program, ...args], { encoding: 'utf8' });
}

function commandLine() {
	const begin = ['begin', 'a'.repeat(40), '1', '1', 'arm64', path.join(root, 'cli.json')];
	const direct = child([SCRIPT], begin);
	assert.equal(direct.status, 1);
	assert.match(direct.stdout, /^asked\n/);
	assert.equal(direct.stderr, REFUSED);
	// Git's own complaint about an untracked input stays out of the job log.
	const fixture = repo.plantedRepository(root);
	repo.run(fixture.repository, 'rm', '-q', '--cached', evidence.INPUTS[0]);
	const call = [...begin.slice(0, 1), ...epochArgs(fixture.epoch), path.join(root, 'quiet.json')];
	const program =
		`process.exitCode = require(${JSON.stringify(SCRIPT)})` +
		`.main(process.argv.slice(1), ${JSON.stringify(fixture.repository)});`;
	const quiet = child(['-e', program, '--'], call, fixture.inventory.sources);
	assert.deepEqual([quiet.status, quiet.stderr], [1, REFUSED]);
}

try {
	beginWrites();
	judgeWrites();
	changedBeforeReceipt();
	notReceived();
	sourceMovesWhileJudging();
	argumentsAreChecked();
	checkoutDefaultsToThisOne();
	commandLine();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('OK ci-clock-evidence-command');
