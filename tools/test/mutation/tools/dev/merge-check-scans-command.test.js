// tools/test/mutation/tools/dev/merge-check-scans-command.test.js

/**
 * ==============================================================================
 * MODULE: Merge Of The Scan Record, The Commands
 * DESCRIPTION:
 * Runs the commands of merge-check-scans.cjs ({tools}/dev/coordinator) with a
 * scripted Git: the merge of a conflict left in the index, the closing step and the
 * setting of a clone. The merge itself is judged by test-merge-check-scans.cjs.
 *
 * ROOT CAUSE ENCODED:
 * The closing step finds by itself the commit the two sides left. With a wrong one,
 * it keeps entries that never saw a folder, and a check is no longer started for it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const SCRIPT = tool('dev', 'coordinator', 'merge-check-scans.cjs');
const RECORD = repoPaths.rel('tools', 'data', 'check-scans.json');
const FILE = path.join(REPO, RECORD);
const RECORDER = path.join(REPO, tool('test', 'record-check-scans.cjs'));

const entry = (source, ...scans) => ({ source, scans });
const recordOf = (checks, more = {}) => ({ description: 'd', known: ['a'], checks, ...more });

/** Runs a command: `git` answers each Git call, `record` is the record on disk. */
function run(args, { git = {}, record, recorder = { status: 0 }, files = {} } = {}) {
	const calls = [];
	const written = new Map();
	const since = [];
	const process = fakeProcess({ argv: ['node', SCRIPT, ...args] });
	const spawnSync = (program, argv, options) => {
		assert.equal(options.cwd, REPO);
		if (program === process.execPath) {
			calls.push(['recorder', ...argv]);
			return recorder;
		}
		calls.push(argv);
		const given = git[argv[0]] ?? '';
		const answer = typeof given === 'function' ? given(argv) : given;
		return { status: 0, stderr: '', stdout: answer, ...(answer.status && answer) };
	};
	const scans = {
		RECORD: FILE,
		readRecord: () => record,
		Coverage: class {
			add() {}
			covers() {
				return true;
			}
		}
	};
	const loaded = load(SCRIPT, {
		main: true,
		process,
		fakes: {
			child_process: { spawnSync },
			fs: {
				readFileSync: (file) => files[file] ?? JSON.stringify(recordOf({})),
				writeFileSync: (file, text) => written.set(file, JSON.parse(text))
			},
			'../../lib/host/cli-option.cjs': {
				cliOption: (name) =>
					args.find((arg) => arg.startsWith(`--${name}=`))?.slice(name.length + 3)
			},
			'../../test/lib/change-features.cjs': { loadInventory: () => ({ checks: [] }) },
			'../../test/lib/check-scans.cjs': scans,
			'../../test/lib/module-reads.cjs': {
				createAddedModules: (from) => since.push(from) && (() => []),
				addedBeside: (from) => since.push(from) && new Map()
			},
			'../../test/record-check-scans.cjs': {
				recordText: (value) => JSON.stringify(value, null, '\t')
			}
		}
	});
	return { calls, written, since, out: loaded.console.out, code: process.exitCode };
}
const stage = (number, blob) => `100644 ${blob} ${number}\t${RECORD}`;

test('a conflict left in the index is merged by its three versions', () => {
	const versions = {
		base: recordOf({ one: entry('0', 'a'), two: entry('0', 'a') }),
		ours: recordOf({ one: entry('1', 'a'), two: entry('0', 'a') }),
		theirs: recordOf({ one: entry('0', 'a'), two: entry('2', 'a') })
	};
	const listing = [stage(1, 'base'), stage(2, 'ours'), stage(3, 'theirs')].join('\n');
	const git = { 'ls-files': `${listing}\n` };
	// Each version is asked for by its own blob.
	Object.defineProperty(git, 'cat-file', { get: () => JSON.stringify(versions[order.shift()]) });
	const order = ['base', 'ours', 'theirs'];
	const { calls, written, out, code } = run([], { git });
	assert.deepEqual(
		calls.filter(([name]) => name === 'cat-file').map((argv) => argv.at(-1)),
		['base', 'ours', 'theirs']
	);
	assert.deepEqual([...written.keys()], [FILE]);
	const { left, checks } = written.get(FILE);
	assert.equal(left, 'base');
	const waits = (was) => ({ ...entry(null, 'a'), was, unseen: [] });
	assert.deepEqual(checks, { one: waits('1'), two: waits('2') });
	assert.match(out[0], /2 checks merged, 2 to judge\. .*npm run merge:check-scans$/);
	assert.deepEqual(out.slice(1), [`Then: git add ${RECORD}`]);
	assert.ok(!calls.some(([name]) => name === 'recorder'), 'the closing step waits for the merge');
	assert.equal(code, undefined);
});

/** A common version Git made of two, where they changed one check differently. */
const TORN = [
	'{',
	'\t"description": "d",',
	'\t"known": [',
	'<<<<<<<<< Temporary merge branch 1',
	'\t\t"one/*.py",',
	'||||||||| merged common ancestors',
	'\t\t"gone/*.py",',
	'=========',
	'\t\t"two/*.py",',
	'>>>>>>>>> Temporary merge branch 2',
	'\t\t"a"',
	'\t],',
	'\t"checks": {',
	'\t\t"calm: \\"a\\"": {"source":"0","scans":["a"]},',
	'<<<<<<<<< Temporary merge branch 1',
	'\t\t"beside": {"source":"5","scans":["a"]},',
	'\t\t"one alone": {"source":"1","scans":["a"]},',
	'\t\t"torn": {"source":"1","scans":["a"]}',
	'||||||||| merged common ancestors',
	'<<<<<<<<<<< Temporary merge branch 1',
	'\t\t"older": {"source":"8","scans":["a"]},',
	'===========',
	'\t\t"older": {"source":"9","scans":["a"]},',
	'>>>>>>>>>>> Temporary merge branch 2',
	'\t\t"torn": {"source":"0","scans":["a"]}',
	'=========',
	'\t\t"beside": {"source":"5","scans":["a"]},',
	'\t\t"torn": {"source":"2","scans":["a"]}',
	'>>>>>>>>> Temporary merge branch 2',
	'\t}',
	'}',
	''
].join('\n');

test('a common version with conflict marks is read: what is torn has no common entry', () => {
	const { readCommon } = require(path.join(REPO, SCRIPT));
	assert.deepEqual(readCommon(TORN), {
		known: ['one/*.py', 'two/*.py', 'a'],
		checks: { 'calm: "a"': entry('0', 'a'), beside: entry('5', 'a') }
	});
	const whole = recordOf({ '<<<<<<< x': entry('0', '=======') });
	assert.deepEqual(readCommon(JSON.stringify(whole, null, '\t')), whole);
});

test('a conflict over a torn common version leaves the one every side shares', () => {
	const side = (source) => recordOf({ torn: entry(source, 'a') }, { known: ['a', 'one/*.py'] });
	const blobs = { base: TORN, ours: JSON.stringify(side('3')), theirs: JSON.stringify(side('4')) };
	const asked = [];
	const git = {
		'ls-files': [stage(1, 'base'), stage(2, 'ours'), stage(3, 'theirs')].join('\n'),
		'cat-file': (argv) => blobs[argv.at(-1)],
		'merge-base': (argv) => asked.push(argv) && (argv[1] === '--all' ? 'b1\nb2\n' : 'root\n'),
		'rev-parse': (argv) => asked.push(argv) && 'shared-blob\n'
	};
	const { written } = run([], { git });
	assert.deepEqual(asked, [
		['merge-base', '--all', 'HEAD', 'MERGE_HEAD'],
		['merge-base', '--octopus', 'b1', 'b2'],
		['rev-parse', `root:${RECORD}`]
	]);
	const { left, known, checks } = written.get(FILE);
	assert.deepEqual(
		[left, known, checks],
		['shared-blob', ['a', 'one/*.py'], { torn: entry(null, 'a') }]
	);
});

test("Git's own call refuses a torn common version, and says what to run", () => {
	const git = { 'hash-object': 'blob\n' };
	assert.throws(() => run(['--driver', 'base', 'ours', 'theirs'], { git, files: { base: TORN } }), {
		message: `the common version of ${RECORD} holds conflict marks. Once Git has stopped: npm run merge:check-scans`
	});
});

test('a record one side deleted is not merged', () => {
	const git = { 'ls-files': [stage(1, 'base'), stage(3, 'theirs')].join('\n') };
	assert.throws(() => run([], { git }), {
		message: `${RECORD} was added or deleted on one side: keep the other one.`
	});
});

test('the closing step starts from the oldest commit that wrote the common version', () => {
	const record = recordOf({ one: entry('0', 'a') }, { left: 'blob' });
	const { calls, written, since, code } = run([], { record, git: { log: 'newer\noldest\n' } });
	assert.ok(calls.some((argv) => argv[0] === 'log' && argv.includes('--find-object=blob')));
	assert.deepEqual(since, ['oldest', 'oldest']);
	assert.deepEqual(written.get(FILE), recordOf(record.checks), 'nothing waits any more');
	assert.deepEqual(calls.at(-1), ['recorder', RECORDER]);
	assert.equal(code, 0);
	const told = run(['--since=mine'], { record });
	assert.deepEqual(told.since, ['mine', 'mine']);
	assert.ok(!told.calls.some(([name]) => name === 'log'));
});

test('a common version nobody wrote asks for its commit, and judges nothing', () => {
	const message =
		'the commit the two sides left is unknown: npm run merge:check-scans -- --since=<commit>';
	const waiting = { one: { ...entry('0', 'a'), was: '0', unseen: ['a'] } };
	for (const record of [recordOf({}, { left: 'blob' }), recordOf(waiting)])
		assert.throws(() => run([], { record }), { message });
});

test('a record that waits for nothing is only observed again, and a red recorder is told', () => {
	const record = recordOf({ one: entry('0', 'a') });
	const red = run([], { record, recorder: { status: 3 } });
	assert.deepEqual([red.code, red.written.size, red.since], [3, 0, []]);
	assert.equal(run([], { record, recorder: { status: null } }).code, 1, 'killed is not green');
});

test('a clone learns to call the tool, and a Git that refuses is an error', () => {
	const { calls, out } = run(['--install']);
	const driver = `node ${SCRIPT} --driver %O %A %B`;
	assert.deepEqual(calls, [
		['config', 'merge.check-scans.name', 'check by check'],
		['config', 'merge.check-scans.driver', driver]
	]);
	assert.deepEqual(out, [`Git merges ${RECORD} check by check in this clone.`]);
	const refused = { status: 128, stderr: 'locked\n' };
	assert.throws(() => run(['--install'], { git: { config: refused } }), {
		message: 'git config merge.check-scans.name check by check: locked'
	});
	const error = new Error('no git');
	assert.throws(() => run([], { git: { 'ls-files': { status: 1, error } } }), error);
});
