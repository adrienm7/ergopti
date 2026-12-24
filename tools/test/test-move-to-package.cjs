// tools/test/test-move-to-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Move Test
 * DESCRIPTION:
 * A prepared package move is applied days after it was written, on a dev other
 * branches changed since. This test proves the plan of
 * move-to-package.cjs refuses what that gap can break (a file
 * no rule takes, a rule that takes nothing, two files landing on one path),
 * mounts a split folder back merged, points prose at the package at whole
 * paths only, and carries the ratchet counts of the moved files. Every move
 * prepared in the repository must also still plan on the current tree.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const {
	readMove,
	assignFiles,
	mountsOf,
	ignoreMounts,
	rewriteProse,
	rekey,
	refuseIgnored
} = require('../maintainer/move-to-package.cjs');

const TRACKED = ['app/_shared/f/data/a.json', 'app/_shared/f/data/b.ahk', 'app/win/f/engine/x.ahk'];
const SPLIT = [
	{ from: 'app/_shared/f/data', to: 'catalog/common', except: ['*.ahk'] },
	{ from: 'app/_shared/f/data', to: 'code/windows/data', only: ['*.ahk'] },
	{ from: 'app/win/f/engine', to: 'code/windows/engine' }
];

const files = assignFiles(SPLIT, 'pkg/f', TRACKED);
assert.deepEqual(files, [
	{ from: 'app/_shared/f/data/a.json', to: 'pkg/f/catalog/common/a.json' },
	{ from: 'app/_shared/f/data/b.ahk', to: 'pkg/f/code/windows/data/b.ahk' },
	{ from: 'app/win/f/engine/x.ahk', to: 'pkg/f/code/windows/engine/x.ahk' }
]);
assert.deepEqual(
	assignFiles([{ from: 'app/one.ahk', to: 'code/windows/one.ahk' }], 'p', ['app/one.ahk']),
	[{ from: 'app/one.ahk', to: 'p/code/windows/one.ahk' }],
	'a rule may move one file'
);
assert.throws(
	() => assignFiles(SPLIT.slice(0, 1), 'p', TRACKED),
	/b\.ahk: no move rule takes it/,
	'a file added since the preparation stops the move'
);
assert.throws(
	() => assignFiles([{ from: 'app/gone', to: 'code/common' }], 'p', TRACKED),
	/takes no tracked file/
);
assert.throws(
	() =>
		assignFiles(
			[
				{ from: 'one', to: 'code/common' },
				{ from: 'two', to: 'code/common' }
			],
			'p',
			['one/a.lua', 'two/a.lua']
		),
	/both land on p\/code\/common\/a\.lua/
);

assert.deepEqual(mountsOf(SPLIT, 'f'), [
	{ to: 'app/_shared/f/data', from: ['{f}/catalog/common', '{f}/code/windows/data'] },
	{ to: 'app/win/f/engine', from: ['{f}/code/windows/engine'] }
]);

const IGNORE =
	'# Package mounts: copies\n# of a package.\n**/_shared/a/\n# Owned elsewhere.\nb.md\n';
assert.equal(
	ignoreMounts(IGNORE, ['app/_shared/a/', 'app/win/f/engine/', 'app/win/one.ahk'], 'app'),
	IGNORE.replace('**/_shared/a/\n', '**/_shared/a/\n**/win/f/engine/\n**/win/one.ahk\n')
);
assert.throws(() => ignoreMounts('b.md\n', ['app/a'], 'app'), /no « # Package mounts » block/);

const folders = [{ from: 'app/win/f/engine', to: 'pkg/f/code/windows/engine' }];
const prose = (text) => rewriteProse(text, files, folders, 'app');
assert.equal(
	prose('See `app/win/f/engine/x.ahk` and `win/f/engine/`.'),
	'See `pkg/f/code/windows/engine/x.ahk` and `pkg/f/code/windows/engine/`.'
);
for (const kept of [
	'`other/win/f/engine/x.ahk`',
	'`win/f/engine_old/x.ahk`',
	'`app/_shared/f/data/`, split between two folders'
])
	assert.equal(prose(kept), kept, 'only whole moved paths are rewritten');

const moved = new Map(files.map(({ from, to }) => [from, to]));
const baseline = { note: 'n', files: { 'app/_shared/f/data/b.ahk': { slash: 2 }, 'app/z': 1 } };
assert.deepEqual(rekey(baseline, moved), {
	note: 'n',
	files: { 'app/z': 1, 'pkg/f/code/windows/data/b.ahk': { slash: 2 } }
});
assert.equal(rekey({ files: { 'app/z': 1 } }, moved), null);
assert.equal(rekey({ budget: 3 }, moved), null);
assert.deepEqual(
	rekey({ phase: { 'app/win/f/engine/x.ahk': 2 }, reason: { 'app/z': 1 } }, moved),
	{ phase: { 'pkg/f/code/windows/engine/x.ahk': 2 }, reason: { 'app/z': 1 } },
	'one table per rule'
);

// A tracked file Git ignores would never reach the mount: the move stops first.
assert.throws(
	() => refuseIgnored(['app/win/f/engine/x.ahk', 'old.md'], files),
	/tracked but ignored.*app\/win\/f\/engine\/x\.ahk\.$/
);
assert.doesNotThrow(() => refuseIgnored(['old.md'], files));

// Every prepared move still plans on today's tree.
const prepared = repoPaths.abs('tools.maintainer', 'package-moves');
const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const waiting = fs.existsSync(prepared) ? fs.readdirSync(prepared) : [];
for (const name of waiting) {
	const move = readMove(path.join(prepared, name));
	const planned = assignFiles(move.rules, move.dir, tracked);
	if (move.module)
		assert.ok(
			planned.some(({ to }) => to === `${move.dir}/${move.module.entry}`),
			`${name}: the entry ${move.module.entry} is no moved file`
		);
}

console.log(`move-to-package: OK (${waiting.length} prepared move(s))`);
