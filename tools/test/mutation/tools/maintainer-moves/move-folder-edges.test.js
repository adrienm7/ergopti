// tools/test/mutation/tools/maintainer-moves/move-folder-edges.test.js

/**
 * ==============================================================================
 * MODULE: Folder Mover Edge Mutation Suite
 * DESCRIPTION:
 * move-folder.cjs at its edges: a path id named twice, a history marker in a
 * file the move never rewrites, and a Git that floods its answer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mover from '../../../../maintainer/move-folder.cjs';
import { standIn, shell } from './lib/git-stand-in.js';
import { manifestOf, repository } from './lib/repo.js';

const MOVE = ['--id', 'app', '--to', 'pkg/app'];

test('a path id moved twice in one plan is refused', () => {
	const moves = [
		{ id: 'app', to: 'a' },
		{ id: 'app', to: 'b' }
	];
	assert.throws(() => mover.planMoves(manifestOf(), moves), {
		message: '"app" is moved twice.'
	});
});

test('a history marker left open in a file with nothing to rewrite stops no move', (t) => {
	const marker = '# move-folder: history-begin\n';
	const repo = repository(t, { files: { 'old/app/main.js': '\n', 'notes.txt': marker } });
	const run = repo.run('move-folder.cjs', MOVE);
	assert.equal(run.status, 0, run.stderr);
});

test('a state of the sources longer than 64 MiB refuses the move', shell, (t) => {
	const repo = repository(t, { files: { 'old/app/main.js': '\n' } });
	// Blank, so only its length can be refused: just past the cap, under the next MiB.
	const flood = `/usr/bin/head -c ${64 * 1024 * 1024 + 32768} /dev/zero | /usr/bin/tr '\\0' ' '`;
	const env = standIn(repo, `if [ "$1" = status ]; then ${flood}; exit 0; fi`);
	const run = repo.run('move-folder.cjs', [...MOVE, '--apply', '--no-gen'], env);
	assert.equal(run.status, 1);
	assert.equal(run.stderr, 'move-folder: spawnSync git ENOBUFS\n');
	assert.ok(repo.has('old/app/main.js'));
});
