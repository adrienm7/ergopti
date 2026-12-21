// tools/test/test-move-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Mover Test
 * DESCRIPTION:
 * tools/maintainer/move-folder.cjs must record every old path in `former`,
 * keep templated anchors under their moved root, let a remote contract move
 * (build-remote-mirrors.cjs keeps its frozen copy), refuse a literal anchor
 * stranded inside a moved root, rewrite paths only at path boundaries,
 * re-point ../ chains across a move, and write nothing in a dry run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const {
	planMoves,
	folderRenames,
	physicalRenames,
	rewritePaths,
	fixRelative,
	strayUnderFormer
} = require('../maintainer/move-folder.cjs');

const fake = {
	schema: 1,
	roots: { app: 'old/app', site: 'web', data: 'old/data' },
	anchors: { 'app.ui': '{app}/ui', 'data.reg': '{data}/registry' },
	remote_contracts: { 'data.reg': { frozen: ['old/data/registry'], until: 'D8' } },
	literal_holders: [],
	history: [],
	former: {}
};

const { next, renames } = planMoves(fake, [{ id: 'app', to: 'src/app' }]);
assert.equal(next.roots.app, 'src/app');
assert.deepEqual(next.former.app, ['old/app']);
assert.equal(
	repoPaths.resolveIds(next)['app.ui'],
	'src/app/ui',
	'templated anchors follow their root'
);
assert.deepEqual(renames, [{ id: 'app', from: 'old/app', to: 'src/app' }]);
assert.equal(fake.roots.app, 'old/app', 'the plan must not mutate its input');

// A remote contract moves too: build-remote-mirrors.cjs keeps its frozen copy.
assert.equal(
	planMoves(fake, [{ id: 'data.reg', to: 'zz/registry' }]).next.anchors['data.reg'],
	'zz/registry'
);
assert.doesNotThrow(() =>
	planMoves(fake, [{ id: 'data.reg', to: 'zz/registry' }], { allowRemoteBreak: true })
);
assert.throws(() => planMoves(fake, [{ id: 'nope', to: 'x' }]), /Unknown path id/);
assert.throws(() => planMoves(fake, [{ id: 'app', to: 'old/app' }]), /already/);
assert.throws(() => planMoves(fake, [{ id: 'app', to: 'C:\\x' }]), /POSIX/);
const literal = { ...fake, anchors: { 'app.ui': 'old/app/ui' }, remote_contracts: {} };
assert.throws(() => planMoves(literal, [{ id: 'app', to: 'src/app' }]), /template it/);

// A batch moves an outer folder once and lets the inner one ride along.
const batch = planMoves(fake, [
	{ id: 'app', to: 'src/app' },
	{ id: 'app.ui', to: '{app}/ui' }
]).renames;
assert.deepEqual(
	folderRenames(batch).map((r) => r.id),
	['app']
);

// Boundaries: a longer sibling name and a nested foreign path stay untouched.
assert.equal(
	rewritePaths("see 'old/app/x', old/app_extra/y, lib/old/app/z, `old/app`", renames),
	"see 'src/app/x', old/app_extra/y, lib/old/app/z, `src/app`"
);

// Piecewise spellings move too, keeping their quotes.
assert.equal(
	rewritePaths("path.join(ROOT, 'old', 'app', 'x')", renames),
	"path.join(ROOT, 'src', 'app', 'x')"
);

// A contents move puts the children inside the old folder itself.
const site = planMoves(fake, [{ id: 'site', to: 'web/site', contents: true }]).renames;
assert.deepEqual(physicalRenames(site, ['web/routes/a.svelte', 'web/lib/b.js', 'web/app.html']), [
	{ from: 'web/app.html', to: 'web/site/app.html' },
	{ from: 'web/lib', to: 'web/site/lib' },
	{ from: 'web/routes', to: 'web/site/routes' }
]);
assert.throws(() => planMoves(fake, [{ id: 'site', to: 'web/site' }]), /inside itself/);

// ../ chains keep naming the same file across a moved boundary, both ways.
const moves = [{ from: 'web/routes', to: 'web/site/routes' }];
const tracked = new Set([
	'web',
	'web/routes',
	'web/routes/x',
	'old',
	'old/data',
	'old/data/a.json',
	'tools',
	'tools/t.cjs'
]);
const exists = (p) => tracked.has(p);
assert.equal(
	fixRelative(
		"import d from '../../../old/data/a.json';",
		'web/routes/x/p.js',
		'web/site/routes/x/p.js',
		moves,
		exists
	),
	"import d from '../../../../old/data/a.json';"
);
assert.equal(
	fixRelative("require('../web/routes/x/p.js')", 'tools/t.cjs', 'tools/t.cjs', moves, exists),
	"require('../web/site/routes/x/p.js')"
);
assert.equal(
	fixRelative(
		'#Include ..\\..\\..\\old\\data\\a.json',
		'web/routes/x/p.ahk',
		'web/site/routes/x/p.ahk',
		moves,
		exists
	),
	'#Include ..\\..\\..\\..\\old\\data\\a.json'
);
assert.equal(
	fixRelative("'../sibling'", 'old/data/a.json', 'old/data/a.json', moves, exists),
	"'../sibling'"
);
// A chain inside the moved folder that detours through its own folder moves
// with its file unchanged: its runtime resolves it from another folder
// (AutoHotkey's A_ScriptDir), and it was once collapsed to "\\.\\…", which
// names another file from there.
assert.equal(
	fixRelative(
		'FileRead(A_ScriptDir . "\\..\\x\\engine\\dispatcher.ahk")',
		'web/routes/x/p.ahk',
		'web/site/routes/x/p.ahk',
		moves,
		exists
	),
	'FileRead(A_ScriptDir . "\\..\\x\\engine\\dispatcher.ahk")'
);

// A file a later merge adds under a moved folder's old path is found, while a
// former path that holds a current id (moved into its parent) is not stray.
{
	const manifest = {
		schema: 1,
		roots: { zz_app: 'zz/new_app', zz_kept: 'zz/old_app/kept' },
		anchors: {},
		former: { zz_app: ['zz/old_app'], zz_gone: ['zz/gone'] }
	};
	assert.deepEqual(
		strayUnderFormer(['zz/new_app/a.lua', 'zz/gone/b.ahk', 'zz/old_app/kept/c.json'], manifest),
		[{ file: 'zz/gone/b.ahk', id: 'zz_gone', former: 'zz/gone' }]
	);
	// The repository holds no file under a former path.
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	assert.deepEqual(
		strayUnderFormer(tracked, repoPaths.manifest).map(({ file }) => file),
		[],
		'move these files with their folder (tools/maintainer/move-folder.cjs)'
	);
}

// A dry run on a throwaway target writes nothing.
const manifestBefore = fs.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.MANIFEST_REL));
const dry = spawnSync(
	process.execPath,
	[
		repoPaths.abs('tools.maintainer', 'move-folder.cjs'),
		'--id',
		'site_demo',
		'--to',
		'zz_drill/site_demo'
	],
	{ encoding: 'utf8' }
);
assert.equal(dry.status, 0, dry.stderr);
assert.match(dry.stdout, /Dry run/);
assert.deepEqual(
	fs.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.MANIFEST_REL)),
	manifestBefore
);
assert.ok(fs.existsSync(repoPaths.abs('site_demo')), 'a dry run must not move the folder');

console.log('move-folder: ok');
