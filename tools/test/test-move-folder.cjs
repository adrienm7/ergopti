// tools/test/test-move-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Mover Test
 * DESCRIPTION:
 * {tools.maintainer}/move-folder.cjs must record every old path in `former`,
 * keep templated anchors under their moved root, let a remote contract move
 * (build-remote-mirrors.cjs keeps its frozen copy), refuse a literal anchor
 * stranded inside a moved root, rewrite paths only at path boundaries,
 * re-point ../ chains across a move, leave every line marked as history
 * exactly as written, and write nothing in a dry run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { parts } = require('./lib/path_spellings.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const {
	planMoves,
	folderRenames,
	physicalRenames,
	rewritePaths,
	fixRelative,
	strayUnderFormer
} = require('../maintainer/move-folder.cjs');
const { outsideHistory } = require('../lib/modules/moved-text.cjs');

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

// A path recorded before two moves is followed through both of them.
{
	const twice = planMoves(next, [{ id: 'app.ui', to: 'pkg/ui' }]).next;
	const formers = repoPaths.formerPaths(twice, repoPaths.resolveIds(twice));
	assert.equal(repoPaths.currentPath('old/app/ui/page.js', formers), 'pkg/ui/page.js');
	assert.equal(repoPaths.currentPath('old/app/main.js', formers), `${next.roots.app}/main.js`);
	assert.equal(repoPaths.currentPath('old/application/a.js', formers), 'old/application/a.js');
	const back = [
		{ old: 'a', now: 'b' },
		{ old: 'b', now: 'a' }
	];
	assert.equal(repoPaths.currentPath('a/x', back), 'a/x', 'a place moved back ends the walk');
}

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
	rewritePaths(`path.join(ROOT, ${parts('old/app/x')})`, renames),
	`path.join(ROOT, ${parts('src/app/x')})`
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
	repoPaths.expand('{tools}/t.cjs')
]);
const exists = (p) => tracked.has(p);
assert.equal(
	fixRelative(
		"import d from '../../../old/data/a.json';", // move-folder: history
		'web/routes/x/p.js',
		'web/site/routes/x/p.js',
		moves,
		exists
	),
	"import d from '../../../../old/data/a.json';" // move-folder: history
);
assert.equal(
	fixRelative(
		"require('../web/routes/x/p.js')",
		repoPaths.expand('{tools}/t.cjs'),
		repoPaths.expand('{tools}/t.cjs'),
		moves,
		exists
	),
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

// A historical pin keeps naming its past place: the old side of an inverse
// table rewritten with the rest once broke a whole-source hash pin.
{
	const moves = [{ from: 'old/app', to: 'new/app' }];
	const rewrite = (text) => outsideHistory(text, (part) => rewritePaths(part, moves), 'pin.py');
	const marked = 'NEW = "old/app/x"\nOLD = "old/app/y"  # move-folder: history\nTAIL = "old/app/z"';
	assert.equal(
		rewrite(marked),
		'NEW = "new/app/x"\nOLD = "old/app/y"  # move-folder: history\nTAIL = "new/app/z"'
	);
	assert.notEqual(rewritePaths(marked, moves).split('\n')[1], marked.split('\n')[1]);
	const block =
		'// move-folder: history-begin\n"old/app/a",\n"old/app/b",\n// move-folder: history-end\n"old/app/c"';
	assert.equal(
		rewrite(block),
		'// move-folder: history-begin\n"old/app/a",\n"old/app/b",\n// move-folder: history-end\n"new/app/c"'
	);
	// A ../ chain inside the block is history too.
	const exists = (p) => ['old', 'old/app', 'old/app/x.lua'].includes(p);
	const chain =
		"-- move-folder: history-begin\nrequire('../app/x.lua')\n-- move-folder: history-end";
	assert.equal(
		outsideHistory(
			chain,
			(part) => fixRelative(part, 'old/t/a.lua', 'old/t/a.lua', moves, exists),
			'a.lua'
		),
		chain
	);
	// Prose that quotes the marker marks nothing.
	assert.equal(rewrite('see `move-folder: history` old/app'), 'see `move-folder: history` new/app');
	assert.throws(() => rewrite('# move-folder: history-begin\nold/app'), /never closed/);
	assert.throws(() => rewrite('# move-folder: history-end'), /closes without opening/);
	assert.throws(
		() =>
			rewrite(
				'# move-folder: history-begin\n# move-folder: history-begin\n# move-folder: history-end'
			),
		/opens inside another/
	);
	// Every marked file of the repository balances its blocks.
	const marks = spawnSync('git', ['grep', '-l', '-I', '-e', 'move-folder: history'], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8'
	});
	assert.ok(marks.status === 0 || marks.status === 1, marks.stderr);
	for (const file of marks.stdout.split('\n').filter(Boolean))
		outsideHistory(
			fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8'),
			(part) => part,
			file
		);
}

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
	// The copy a remote contract keeps at its frozen path is no leftover.
	assert.deepEqual(
		strayUnderFormer(['zz/gone/b.ahk'], {
			...manifest,
			remote_contracts: { zz_gone: { frozen: ['zz/gone'], until: 'D8' } }
		}),
		[]
	);
	// The repository holds no file under a former path.
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	assert.deepEqual(
		strayUnderFormer(tracked, repoPaths.manifest).map(({ file }) => file),
		[],
		'move these files with their folder through the folder mover'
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
