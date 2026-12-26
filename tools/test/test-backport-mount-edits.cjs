// tools/test/test-backport-mount-edits.cjs

/**
 * ==============================================================================
 * MODULE: Mount Edit Back-port Test
 * DESCRIPTION:
 * Root cause this pins: once a module moved into its package, a commit of an
 * older branch still edits the old path, now a generated copy. It cherry-picks
 * without a conflict and the next generation undoes it, so the work is lost
 * with every gate of the branch green. The test replays that in a scratch
 * repository (the generation alone does lose the edit) and proves that
 * backport-mount-edits.cjs carries modified, added and
 * deleted files into the package, keeps what the package gained meanwhile, and
 * refuses a conflict, a generated copy and an ambiguous new file with nothing
 * written.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { writeMounts } = require('../build/mounts/build-module-mounts.cjs');
const { plan, apply } = require('../dev/coordinator/backport-mount-edits.cjs');

const MOUNTS = [
	{ to: 'app/tool/engine', from: ['pkg/src/common'], generated: false },
	{ to: 'app/tool/engine/made.lua', from: ['pkg/_generated/made.lua'], generated: true },
	{ to: 'app/tool/data', from: ['pkg/catalog', 'pkg/src/windows/data'], generated: false }
];

const LINES = ['one', 'two', 'three', 'four', 'five', 'six', 'seven', ''].join('\n');

/**
 * Runs a case in a fresh repository whose mounts are up to date.
 * @param {(repo: object) => void} body The case, given the scratch repository.
 * @returns {void}
 */
function inRepository(body) {
	withScratchRepository((repo) => {
		repo.write('pkg/src/common/core.lua', LINES);
		repo.write('pkg/src/common/old.lua', 'old\n');
		repo.write('pkg/_generated/made.lua', 'made\n');
		repo.write('pkg/catalog/list.json', '{}\n');
		repo.write('pkg/src/windows/data/list.ahk', '; list\n');
		writeMounts(repo.root, MOUNTS);
		repo.commit('base');
		body(repo);
	});
}

/** Plans and applies the edits since the base commit; returns the plan. */
function backport(root) {
	const planned = plan(root, 'HEAD', MOUNTS);
	if (!planned.problems.length) apply(root, planned.changes, MOUNTS);
	return planned;
}

// The bug itself: the generation alone throws the branch's edit away.
inRepository(({ root, write, read }) => {
	write('app/tool/engine/core.lua', LINES.replace('two', 'TWO'));
	writeMounts(root, MOUNTS);
	assert.equal(read('app/tool/engine/core.lua'), LINES, 'the mount generator undoes a mount edit');
});

// A modified, an added and a deleted file reach the package, merged with its own edits.
inRepository(({ root, write, read, has }) => {
	write('app/tool/engine/core.lua', LINES.replace('two', 'TWO'));
	write('pkg/src/common/core.lua', LINES.replace('six', 'SIX'));
	write('app/tool/engine/sub/new.lua', 'new\n');
	write('app/tool/data/more.ahk', '; more\n');
	fs.chmodSync(path.join(root, 'app/tool/engine/sub/new.lua'), 0o755);
	fs.rmSync(path.join(root, 'app/tool/engine/old.lua'));
	assert.deepEqual(backport(root).problems, []);
	const merged = LINES.replace('two', 'TWO').replace('six', 'SIX');
	assert.equal(read('pkg/src/common/core.lua'), merged);
	assert.equal(read('app/tool/engine/core.lua'), merged, 'the mount follows the merged source');
	assert.equal(read('pkg/src/common/sub/new.lua'), 'new\n');
	if (process.platform !== 'win32')
		assert.equal(fs.statSync(path.join(root, 'pkg/src/common/sub/new.lua')).mode & 0o777, 0o755);
	assert.equal(
		read('pkg/src/windows/data/more.ahk'),
		'; more\n',
		'the extension picks the source folder of a merged mount'
	);
	assert.ok(!has('pkg/src/common/old.lua'));
	assert.deepEqual(plan(root, 'HEAD', MOUNTS).changes, [], 'a second run changes nothing');
});

// An edit already made in the package and regenerated is no work.
inRepository(({ root, write }) => {
	write('pkg/src/common/core.lua', LINES.replace('two', 'TWO'));
	writeMounts(root, MOUNTS);
	assert.deepEqual(plan(root, 'HEAD', MOUNTS), { changes: [], problems: [] });
});

// Every refusal names its file and writes nothing, not even the sound edits beside it.
for (const [label, edit, expected] of [
	[
		'a conflict',
		({ write }) => {
			write('app/tool/engine/core.lua', LINES.replace('two', 'mine'));
			write('pkg/src/common/core.lua', LINES.replace('two', 'theirs'));
		},
		/core\.lua: conflicts with pkg\/src\/common\/core\.lua/
	],
	[
		'a generated copy',
		({ write }) => write('app/tool/engine/made.lua', 'by hand\n'),
		/made\.lua: a generated copy/
	],
	[
		'an ambiguous new file',
		({ write }) => write('app/tool/data/notes.txt', 'notes\n'),
		/notes\.txt: a new file with several possible homes/
	],
	[
		'a deletion of a changed source',
		({ root, write }) => {
			fs.rmSync(path.join(root, 'app/tool/engine/old.lua'));
			write('pkg/src/common/old.lua', 'changed\n');
		},
		/old\.lua: deleted, but pkg\/src\/common\/old\.lua changed meanwhile/
	]
])
	inRepository((repo) => {
		repo.write('app/tool/data/list.json', '{"a":1}\n');
		edit(repo);
		const { problems } = backport(repo.root);
		assert.equal(problems.length, 1, `${label} is refused: ${problems.join('; ')}`);
		assert.match(problems[0], expected);
		assert.equal(repo.read('pkg/catalog/list.json'), '{}\n', `${label} stops every write`);
	});

console.log('backport-mount-edits: OK');
