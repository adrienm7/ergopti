// tools/test/mutation/tools/structure/repin-command.test.js

/**
 * ==============================================================================
 * MODULE: The Re-Pin Command
 * DESCRIPTION:
 * The step runner starts repin.cjs once before a step, to record the derived
 * pins, then once per round after it. Each option is a file one of these runs
 * leaves for the next.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import { REQUALIFIED_PINS } from '../../../../audit/structure/edits.cjs';
import { FILES, GO, PINS, RELAY, RELAY_FOLDER, relayPin } from '../lib/structure-pins.cjs';
import { STRUCTURE, plantTools, sha256 } from '../lib/structure-tree.cjs';

const FRAME = REQUALIFIED_PINS[0].file;

/** Runs the command and returns its lines; a failure shows what it said. */
function lines(repo, args, status = 0) {
	const run = repo.run('repin.cjs', args);
	assert.equal(run.status, status, run.stderr);
	return run.stdout.split('\n').filter(Boolean);
}

test('a check names what is stale and fails, a run repairs it, a second one has nothing left', (t) => {
	const repo = plantTools(t, {
		'a.txt': 'a\n',
		'b.txt': 'b\n',
		'pins.txt': `${sha256('a\n')} ${sha256('b\n')}\n`
	});
	assert.deepEqual(lines(repo, ['--check']), ['[repin] 0 file(s) hold stale pins.']);
	repo.write('a.txt', 'a 2\n');
	repo.move('b.txt', 'c/b.txt', 'b 2\n');
	repo.write('.git/moves', '[["b.txt","c/b.txt"]]');
	const moves = ['--moves', '.git/moves'];
	const stale = ['pins.txt: 2 pin(s)', '[repin] 1 file(s) hold stale pins.'];
	assert.deepEqual(lines(repo, ['--check', ...moves], 1), stale);
	assert.match(repo.read('pins.txt'), new RegExp(sha256('a\n')));
	assert.deepEqual(lines(repo, moves), ['pins.txt: 2 pin(s)', '[repin] 1 file(s) re-pinned.']);
	assert.equal(repo.read('pins.txt'), `${sha256('a 2\n')} ${sha256('b 2\n')}\n`);
	assert.deepEqual(lines(repo, moves), ['[repin] 0 file(s) re-pinned.']);
});

test('the base of the comparison can be another commit', (t) => {
	const repo = plantTools(t, { 'a.txt': 'a\n', 'pin.txt': `${sha256('a\n')}\n` });
	repo.write('a.txt', 'a 2\n');
	repo.commit('step');
	assert.deepEqual(lines(repo, []), ['[repin] 0 file(s) re-pinned.']);
	assert.equal(lines(repo, ['--base', 'HEAD~1']).at(-1), '[repin] 1 file(s) re-pinned.');
});

test('the derived pins recorded before a step are computed again after it', (t) => {
	const repo = plantTools(t, FILES);
	assert.deepEqual(lines(repo, ['--derive-out', '.git/derived']), []);
	assert.equal(repo.read('.git/derived'), `${JSON.stringify(PINS, null, 1)}\n`);
	repo.write(`${RELAY_FOLDER}/go.mod`, 'module n\n');
	const derived = ['--derived-before', '.git/derived'];
	assert.deepEqual(lines(repo, derived), [
		`${RELAY.holder}: 1 pin(s)`,
		'[repin] 1 file(s) re-pinned.'
	]);
	const pin = relayPin({ ...GO, 'go.mod': 'module n\n' });
	assert.equal(JSON.parse(repo.read(RELAY.holder)).pin, pin);
	repo.write(`${RELAY_FOLDER}/go.mod`, 'module lost\n');
	const refused = repo.run('repin.cjs', ['--derive-out', '.git/other']);
	assert.equal(refused.status, 1);
	assert.match(refused.stderr, /no longer reproduces its pin/);
});

test('each round adds its requalified pins and what it wrote to the files of the step', (t) => {
	const repo = plantTools(t, { 'a.txt': 'a\n', [FRAME]: `"${sha256('a\n')}"\n` });
	const kept = ['--requalify-out', '.git/requalify', '--history', '.git/history'];
	const [one, two, three] = ['a\n', 'a 2\n', 'a 3\n'].map(sha256);
	const record = (from, to) => ({ file: FRAME, from, to, oldPath: 'a.txt', newPath: 'a.txt' });
	repo.write('a.txt', 'a 2\n');
	lines(repo, kept);
	assert.equal(repo.read('.git/requalify'), `${JSON.stringify([record(one, two)], null, 1)}\n`);
	assert.equal(repo.read('.git/history'), `${JSON.stringify({ 'a.txt': [two] }, null, 1)}\n`);
	repo.write('a.txt', 'a 3\n');
	lines(repo, kept);
	assert.equal(repo.read(FRAME), `"${three}"\n`);
	assert.deepEqual(JSON.parse(repo.read('.git/requalify')), [record(one, two), record(two, three)]);
	assert.deepEqual(JSON.parse(repo.read('.git/history')), { 'a.txt': [two, three] });
});

test('without its options the command leaves no file behind, and a missing input stops it', (t) => {
	const repo = plantTools(t, { 'a.txt': 'a\n' });
	lines(repo, ['--check']);
	lines(repo, []);
	assert.equal(repo.git('status', '--porcelain'), '');
	for (const option of ['--moves', '--derived-before']) {
		const run = repo.run('repin.cjs', [option, '.git/none']);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /ENOENT/);
	}
});

for (const script of ['repin.cjs', 'run-phase2.cjs', 'apply-step.cjs', 'plan.cjs'])
	test(`${script} does nothing when another script loads it`, (t) => {
		const repo = plantTools(t, {});
		repo.write('load.cjs', `require('./${STRUCTURE}/${script}');\n`);
		const run = spawnSync(process.execPath, ['load.cjs'], { cwd: repo.root, encoding: 'utf8' });
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
	});
