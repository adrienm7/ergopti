// tools/test/mutation/tools/maintainer-moves/move-folder-edges.test.js

/**
 * ==============================================================================
 * MODULE: Folder Mover Edge Mutation Suite
 * DESCRIPTION:
 * move-folder.cjs at its edges: a path id named twice, a history marker in a
 * file the move never rewrites, a Git that floods its answer, and what an
 * applied move leaves in the manifest, the counts and the index.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mover from '../../../../maintainer/move-folder.cjs';
import { standIn, shell } from './lib/git-stand-in.js';
import { json, manifestOf, repository } from './lib/repo.js';
import repoPaths from '../../../../lib/repo-paths.cjs';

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

const APPLY = [...MOVE, '--apply', '--no-gen', '--allow-remote-break'];

/** Applies a move and fails with what the command said. */
function applied(repo, args = APPLY) {
	const run = repo.run('move-folder.cjs', args);
	assert.equal(run.status, 0, run.stderr + run.stdout);
}

test('the manifest keeps one field a line after a move', (t) => {
	const repo = repository(t, { files: { 'old/app/main.js': '\n' } });
	applied(repo);
	assert.match(repo.read('manifest/paths.json'), /"former": \{\n\s+"app": \["old\/app"\]\n\s+\}/);
});

test('a moved file keeps its own count over a stale one at its new place', (t) => {
	const baseline = repoPaths.rel('tools.lint', 'baselines/repo-path-literal-baseline.json');
	const counts = json({
		files: { 'pkg/app/main.js': { slash: 9 }, 'old/app/main.js': { slash: 1 } }
	});
	const repo = repository(t, { files: { 'old/app/main.js': '\n', [baseline]: counts } });
	applied(repo);
	assert.deepEqual(repo.json(baseline).files, { 'pkg/app/main.js': { slash: 1 } });
});

test('a ratchet that counts by rule, not by file, is left as it is', (t) => {
	const baseline = repoPaths.rel('tools.lint', 'baselines/cross-language-duplicate-baseline.json');
	const rules = json({ keys: { 'constant:1': { sample: 'a=1', systems: ['android', 'ios'] } } });
	const repo = repository(t, { files: { 'old/app/main.js': '\n', [baseline]: rules } });
	applied(repo);
	assert.equal(repo.read(baseline), rules);
});

test('a folder whose name starts with a dash is staged like another', (t) => {
	const repo = repository(t, { files: { 'old/app/main.js': '\n' } });
	applied(repo, ['--id', 'app', '--to', '-attic/app', ...APPLY.slice(MOVE.length)]);
	assert.ok(repo.status().includes('R  old/app/main.js -> -attic/app/main.js'));
});
