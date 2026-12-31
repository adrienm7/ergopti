// tools/test/mutation/tools/audit/structure-repin-command.test.js

/**
 * ==============================================================================
 * MODULE: Structure Pins, The Command
 * DESCRIPTION:
 * Runs repin.cjs ({tools}/audit/structure) on a planted Git repository: the pins it
 * rewrites, the records it leaves for the next round, the check that writes nothing,
 * and each pin it cannot account for.
 *
 * ROOT CAUSE ENCODED:
 * The step runner calls the command, not its functions. A lost record between two
 * rounds leaves a pin of a file no one has any more, and that was not tested.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import isolatedGit from '../../../lib/isolated-git-env.cjs';
import { exitCode, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

isolatedGit.isolateProcessGitEnv();

const SCRIPT = tool('audit', 'structure', 'repin.cjs');
const DERIVE = tool('audit', 'structure', 'derive.cjs');
const MOVE_MAP = repoPaths.rel('docs', 'design', 'structure-plan', 'move-map.tsv');
const AUTHOR = ['-c', 'user.name=Test', '-c', 'user.email=test@example.org'];
const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');
const upper = (text) => sha(text.toUpperCase());

/** A committed repository of `files`. */
function planted(t, files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'structure-repin-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const git = (...args) => childProcess.execFileSync('git', [...AUTHOR, ...args], { cwd: root });
	const write = (rel, text) => fs.writeFileSync(path.join(root, rel), text);
	git('init', '-q');
	for (const [rel, text] of Object.entries(files)) write(rel, text);
	git('add', '-A');
	git('commit', '-q', '-m', 'base');
	return { root, git, write, read: (rel) => fs.readFileSync(path.join(root, rel), 'utf8') };
}

/** Loads the script in the planted repository; with `args`, runs its command. */
function repinIn(repo, { args, derived = [], requalified = [] } = {}) {
	const console = fakeConsole();
	const process = fakeProcess({ argv: ['node', SCRIPT, ...(args || [])] });
	const fakes = {
		fs,
		'../../lib/repo-paths.cjs': { ...repoPaths, REPO_ROOT: repo.root },
		child_process: childProcess,
		'./edits.cjs': { DERIVED_PINS: derived, REQUALIFIED_PINS: requalified }
	};
	// What computes the derived pins reads the same planted repository.
	fakes['./derive.cjs'] = load(DERIVE, { console, process, fakes }).exports;
	let loaded;
	const code = exitCode(() => {
		loaded = load(SCRIPT, {
			main: Boolean(args),
			console,
			process,
			globals: { __dirname: path.join(repo.root, path.dirname(SCRIPT)) },
			fakes
		});
	});
	return { code: process.exitCode ?? code, out: console.out, exports: loaded?.exports };
}

test('the command rewrites the stale pins of the moved and the changed files', (t) => {
	const repo = planted(t, {
		'a.txt': 'alpha\n',
		'b.txt': 'beta\n',
		'pins.txt': `${sha('alpha\n')} ${sha('beta\n')}\n`
	});
	const moves = path.join(repo.root, '.git', 'moves.json');
	fs.writeFileSync(moves, JSON.stringify([['b.txt', 'c.txt']]));
	repo.write('a.txt', 'alpha changed\n');
	repo.git('mv', 'b.txt', 'c.txt');
	repo.write('c.txt', 'beta changed\n');
	const { code, out } = repinIn(repo, { args: ['--moves', moves] });
	assert.equal(code, -1);
	assert.deepEqual(out, ['pins.txt: 2 pin(s)', '[repin] 1 file(s) re-pinned.']);
	assert.equal(repo.read('pins.txt'), `${sha('alpha changed\n')} ${sha('beta changed\n')}\n`);
});

test('--check fails on a stale pin and writes nothing, and compares with the base told', (t) => {
	const pin = `${sha('one\n')}\n`;
	const repo = planted(t, { 'f.txt': 'one\n', 'p.txt': pin });
	const settled = repinIn(repo, { args: ['--check'] });
	assert.deepEqual([settled.code, settled.out], [-1, ['[repin] 0 file(s) hold stale pins.']]);
	repo.write('f.txt', 'two\n');
	repo.git('commit', '-q', '-a', '-m', 'the step');
	assert.equal(repinIn(repo, { args: ['--check'] }).code, -1, 'nothing changed since HEAD');
	const { code, out } = repinIn(repo, { args: ['--check', '--base', 'HEAD~1'] });
	assert.deepEqual([code, out.at(-1)], [1, '[repin] 1 file(s) hold stale pins.']);
	assert.equal(repo.read('p.txt'), pin);
});

test('the records of one round serve the next one', (t) => {
	const repo = planted(t, { 'f.txt': 'one\n', 'p.txt': `${sha('one\n')}\n` });
	const [history, requalify] = ['history.json', 'requalify.json'].map((name) =>
		path.join(repo.root, '.git', name)
	);
	const round = () =>
		repinIn(repo, {
			args: ['--history', history, '--requalify-out', requalify],
			requalified: [{ file: 'p.txt' }]
		});
	const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
	repo.write('f.txt', 'two\n');
	round();
	assert.deepEqual(read(history), { 'f.txt': [sha('two\n')] });
	repo.write('f.txt', 'three\n');
	round();
	assert.equal(repo.read('p.txt'), `${sha('three\n')}\n`);
	assert.deepEqual(
		read(requalify).map(({ from, to }) => [from, to]),
		[
			[sha('one\n'), sha('two\n')],
			[sha('two\n'), sha('three\n')]
		],
		'the second round adds to the pins of the first'
	);
	const { exports } = repinIn(repo);
	assert.match(exports.requalificationSection(read(requalify)), /\(f\.txt rewritten in place\)$/);
});

test('the derived values recorded before the step are replaced after it', (t) => {
	const repo = planted(t, { 'src.txt': 'beta\n', 'holder.txt': `${upper('beta\n')}\n` });
	const derived = [{ file: 'holder.txt', source: 'src.txt', derive: upper }];
	const values = path.join(repo.root, '.git', 'derived.json');
	const recorded = repinIn(repo, { args: ['--derive-out', values], derived });
	assert.deepEqual(recorded.out, [], 'recording is not a re-pin');
	assert.deepEqual(JSON.parse(fs.readFileSync(values, 'utf8')), {
		'holder.txt': upper('beta\n')
	});
	repo.write('src.txt', 'gamma\n');
	repinIn(repo, { args: ['--derived-before', values], derived });
	assert.equal(repo.read('holder.txt'), `${upper('gamma\n')}\n`);
});

test('a derived pin that cannot be computed or found stops the step', (t) => {
	const repo = planted(t, { 'src.txt': 'beta\n', 'holder.txt': 'no pin here\n' });
	fs.mkdirSync(path.join(repo.root, path.dirname(MOVE_MAP)), { recursive: true });
	repo.write(MOVE_MAP, 'old\tnew\tstep\nw.txt\tgone.txt\tS01\n');
	const { deriveAll, repin } = repinIn(repo).exports;
	const entry = { file: 'holder.txt', source: 'src.txt', derive: upper };
	for (const source of ['unknown.txt', 'w.txt'])
		assert.throws(() => deriveAll({ entries: [{ ...entry, source }] }), {
			message: `repin: derived pin names a missing file ${source}`
		});
	assert.throws(() => deriveAll({ entries: [{ ...entry, derive: () => null }] }), {
		message: 'repin: holder.txt cannot be derived from src.txt'
	});
	assert.throws(() => repin({ derived: [entry], derivedBefore: {} }), {
		message: 'repin: no pre-step value of the derived pin holder.txt'
	});
	assert.throws(() => repin({ derived: [entry], derivedBefore: { 'holder.txt': 'lost' } }), {
		message: 'repin: holder.txt lost its pin lost'
	});
	const same = { 'holder.txt': upper('beta\n') };
	assert.throws(() => repin({ derived: [entry], derivedBefore: same }), /lost its pin/);
	repo.write('holder.txt', `${upper('beta\n')}\n`);
	assert.deepEqual(repin({ derived: [entry], derivedBefore: same }), [], 'nothing to follow');
});

test('a preview names the derived pin it would replace and writes nothing', (t) => {
	const text = `${upper('beta\n')} ${sha('beta\n')}\n`;
	const repo = planted(t, { 'src.txt': 'beta\n', 'holder.txt': text });
	const { repin } = repinIn(repo).exports;
	repo.write('src.txt', 'gamma\n');
	const [edit] = repin({
		write: false,
		derived: [{ file: 'holder.txt', source: 'src.txt', derive: upper }],
		derivedBefore: { 'holder.txt': upper('beta\n') }
	});
	assert.deepEqual(edit.pins, [
		[sha('beta\n'), sha('gamma\n')],
		[upper('beta\n'), upper('gamma\n')]
	]);
	assert.equal(repo.read('holder.txt'), text);
});

test('an earlier value two files share is as ambiguous as an old hash', (t) => {
	const repo = planted(t, { 'x.txt': 'x\n', 'y.txt': 'y\n', 'p.txt': `${sha('shared')}\n` });
	repo.write('x.txt', 'x2\n');
	repo.write('y.txt', 'y2\n');
	const { repin } = repinIn(repo).exports;
	const history = { 'x.txt': [sha('shared')], 'y.txt': [sha('shared')] };
	assert.throws(
		() => repin({ history }),
		/p\.txt pins [0-9a-f]{64}, shared by files the step made/
	);
});

test('two files that follow each other never settle, and the step stops', (t) => {
	const [first, second] = [sha('first'), sha('second')];
	const repo = planted(t, { 'x.txt': 'x\n', 'y.txt': 'y\n' });
	repo.write('x.txt', `pins y: ${first}\n`);
	repo.write('y.txt', `pins x: ${second}\n`);
	const { repin } = repinIn(repo).exports;
	const history = { 'y.txt': [first], 'x.txt': [second] };
	assert.throws(() => repin({ history }), {
		message: 'repin: the pins do not settle after 10 rounds'
	});
});

test('a name Git cannot be asked for stops the step', (t) => {
	const repo = planted(t, { 'odd\nname.txt': 'one\n' });
	repo.write('odd\nname.txt', 'two\n');
	assert.throws(() => repinIn(repo).exports.repin(), {
		message: 'repin: HEAD:odd\nname.txt cannot be read'
	});
});

test('an added, a deleted or a binary file is no holder of a pin', (t) => {
	const repo = planted(t, {
		'f.txt': 'one\n',
		'p.txt': `${sha('one\n')}\n`,
		'gone.txt': `${sha('one\n')}\n`
	});
	fs.rmSync(path.join(repo.root, 'gone.txt'));
	repo.write('f.txt', 'two\n');
	repo.write('new.txt', 'new\n');
	repo.write('image.dat', `\0${sha('one\n')}`);
	repo.git('add', 'new.txt', 'image.dat');
	const { repin, changedPairs } = repinIn(repo).exports;
	assert.deepEqual(changedPairs(repo.root, 'HEAD'), [
		['f.txt', 'f.txt'],
		['gone.txt', null]
	]);
	assert.deepEqual(
		repin().map((edit) => edit.file),
		['p.txt']
	);
	assert.equal(repo.read('image.dat'), `\0${sha('one\n')}`);
});
