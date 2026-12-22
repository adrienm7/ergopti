// tools/test/test-mount-edits-gate.cjs

/**
 * ==============================================================================
 * MODULE: Mount Edit Gate Test
 * DESCRIPTION:
 * Root cause this pins: an edit of a module mount without its package file was
 * accepted by the commit hook (alone, it staged only generated files; beside a
 * package file, the regeneration undid it) and by a cherry-pick, which runs no
 * hook, then vanished from the final tree at the next generation. The test
 * replays each case in a scratch repository and proves
 * check-mount-edits.cjs refuses it, names the back-port tool, and
 * accepts the sound commits: an edit made in the package, an edit carried over
 * later in the range, a file that was no mount at its commit. It also checks
 * that the hook runs the gate before the regeneration and verify-change over
 * the pushed range.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { mountList, writeMounts } = require('../build/build-module-mounts.cjs');
const { stagedMismatches, rangeMismatches, refusal } = require('../lint/check-mount-edits.cjs');

const MANIFEST = {
	schema: 1,
	roots: { app: 'app', pkg: 'pkg' },
	anchors: {},
	mounts: [
		{ to: '{app}/engine', from: ['{pkg}/src/common'] },
		{ to: '{app}/engine/made.lua', from: ['{pkg}/_generated/made.lua'], generated: true },
		{ to: '{app}/data', from: ['{pkg}/catalog', '{pkg}/src/windows/data'] }
	]
};
const MOUNTS = mountList(MANIFEST);

withScratchRepository(({ root, git, write, remove, commit }) => {
	const files = (list) => list.map(({ file, source }) => [file, source]);

	// Before the move, app/engine is an ordinary folder a commit may edit.
	write(repoPaths.MANIFEST_REL, JSON.stringify({ ...MANIFEST, mounts: [] }));
	write('app/engine/core.lua', 'zero\n');
	const start = commit('before the move');
	write('app/engine/core.lua', 'one\n');
	commit('an edit before the move');
	write(repoPaths.MANIFEST_REL, JSON.stringify(MANIFEST));
	write('pkg/src/common/core.lua', 'one\n');
	write('pkg/_generated/made.lua', 'made\n');
	write('pkg/catalog/list.json', '{}\n');
	write('pkg/src/windows/data/list.ahk', '; list\n');
	writeMounts(root, MOUNTS);
	const moved = commit('the move');
	assert.deepEqual(rangeMismatches(root, `${start}..HEAD`), [], 'sound history');

	// Staged: an edit, a new file and a deletion made in the mount only.
	write('app/engine/core.lua', 'two\n');
	write('app/data/new.json', '{}\n');
	remove('app/data/list.ahk');
	git('add', '-A');
	assert.deepEqual(files(stagedMismatches(root, MOUNTS)), [
		['app/data/list.ahk', 'pkg/src/windows/data/list.ahk'],
		['app/data/new.json', 'pkg/catalog/new.json'],
		['app/engine/core.lua', 'pkg/src/common/core.lua']
	]);
	git('reset', '-q', '--hard');

	// Staged: the package and its regenerated mount agree.
	write('pkg/src/common/core.lua', 'two\n');
	write('pkg/_generated/made.lua', 'made again\n');
	writeMounts(root, MOUNTS);
	git('add', '-A');
	assert.deepEqual(stagedMismatches(root, MOUNTS), []);
	git('reset', '-q', '--hard');

	// A branch born before the move edits the old path; its commit cherry-picks cleanly.
	git('checkout', '-q', '-b', 'older', `${moved}^`);
	write('app/engine/core.lua', 'one\nadded by the older branch\n');
	const older = commit('an edit on an older branch');
	git('checkout', '-q', '-b', 'integration', moved);
	git('cherry-pick', older);
	const picked = git('rev-parse', 'HEAD');
	const lost = [['app/engine/core.lua', 'pkg/src/common/core.lua']];
	assert.deepEqual(files(rangeMismatches(root, `${moved}..HEAD`)), lost);
	// The regeneration makes the final tree sound and the loss invisible in it.
	writeMounts(root, MOUNTS);
	commit('regenerate');
	const [found] = rangeMismatches(root, `${moved}..HEAD`);
	assert.equal(found.commit, picked, 'the commit that lost its edit is named');
	assert.match(refusal([found], 'x').join('\n'), /backport-mount-edits\.cjs --base=x/);
	// Carried over later in the range: nothing is lost.
	write('pkg/src/common/core.lua', 'one\nadded by the older branch\n');
	writeMounts(root, MOUNTS);
	commit('carry it over');
	assert.deepEqual(rangeMismatches(root, `${moved}..HEAD`), []);
	assert.throws(() => rangeMismatches(root, 'HEAD'), /is no <base>\.\.<head> range/);
});

// The wiring: before the regeneration in the hook, over the range in verify-change.
const hook = fs.readFileSync(path.join(repoPaths.REPO_ROOT, '.husky', 'pre-commit'), 'utf8');
const gateAt = hook.search(/^node tools\/lint\/check-mount-edits\.cjs --staged \|\| exit 1$/m);
const regenAt = hook.search(/^node tools\/dev\/regen-staged\.cjs/m);
assert.ok(gateAt !== -1 && regenAt !== -1, 'the commit hook runs the gate and the regeneration');
assert.ok(gateAt < regenAt, 'the gate reads the staged mounts before they are regenerated');
const verify = fs.readFileSync(repoPaths.abs('tools.test', 'verify-change.cjs'), 'utf8');
assert.match(verify, /MountEdits\.rangeMismatches\(REPO_ROOT, range\)/);

console.log('mount-edits-gate: OK');
