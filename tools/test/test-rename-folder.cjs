// tools/test/test-rename-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Rename Test
 * DESCRIPTION:
 * rename-folder.cjs renames a folder that code still names, from a move file
 * of the renames folder, and is kept for every later rearrangement
 * (restructure-final plan, section 5.1). This test runs it on a planted
 * checkout, so it never depends on the live tree: the token rules (a local
 * and a part of a longer name stay, a path segment, a quoted literal, an
 * alternation and a word of a comment are renamed), the keep modes of an
 * installed package, the manifest with its former path, a resealed hash pin,
 * a history file whose link alone follows, and the refusal of a keep rule
 * that matches nothing or of a move already applied. Then every move file of
 * the repository either plans on the live tree or records the commit that
 * applied it, and the pending shared-to-common move keeps the two Linux names
 * of the shared tree in step.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
// The planted checkout is a Git repository: no inherited GIT_DIR may redirect it.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();
const { moveContext, rewriteText, plan } = require('../maintainer/rename-folder.cjs');
const { resealPins } = require('../lib/modules/rename-fixups.cjs');

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

// ---------------------------------------------------------------- planted tree

const MANIFEST = {
	schema: repoPaths.manifest.schema,
	roots: { app: 'app' },
	anchors: { 'app.shared': '{app}/src/_shared', 'app.linux': '{app}/src/linux' },
	history: ['app/notes/**'],
	former: {}
};

const PINNED = 'local x = "../_shared/core"\n';
const PINS = `{ "boot": "${sha256(PINNED)}" }\n`;
const FILES = {
	'app/src/_shared/core/a.lua': '-- the _shared tree\nlocal _shared = nil\nreturn "_shared/core"\n',
	'app/src/linux/boot.lua': PINNED,
	'app/src/linux/pins.json': PINS,
	'app/src/linux/approval.json': `{ "pins": "${sha256(PINS)}" }\n`,
	'scripts/check.cjs': "const re = /^(linux|_shared)\\//; const p = appPath('_shared', 'x');\n",
	'scripts/test_shared_bubble.cjs': '// test_shared_bubble keeps its name\n',
	'build/package.sh': 'cp -r "$ROOT/app/src/_shared/." "$BUILD/_shared/"\n',
	'tests/stage.lua': 'local a = driver_root() .. "/../_shared/x"\nlocal b = root .. "/_shared"\n',
	'tests/run.sh': 'cp app/src/_shared/a /usr/lib/app/_shared/a; P="$LIB_ROOT/_shared"\n',
	'tests/globs.cjs': 'const re = /^app\\/_shared[\\\\/]x$/; const two = /[\\\\/]_shared/;\n',
	'old/edits.cjs': "const from = 'app/src/_shared/a';\n",
	'app/notes/old.md': 'The `_shared` folder, see [it](../src/_shared/core/a.lua).\n',
	'notes/about-move.md': 'This move renames `_shared`.\n'
};

/** A planted Git checkout holding the files above, committed. */
function plantCheckout() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'rename-folder-'));
	for (const [rel, text] of Object.entries(FILES)) {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text);
	}
	const git = (...args) => {
		const run = spawnSync('git', args, { cwd: root, encoding: 'utf8' });
		assert.equal(run.status, 0, `git ${args.join(' ')}: ${run.stderr}`);
	};
	git('init', '-q');
	git('add', '-A');
	return root;
}

const MOVE = {
	anchor: 'app.shared',
	to: 'common',
	installed: ['/usr/lib/app/$', '\\$LIB_ROOT/$'],
	describes: ['notes/about-move.md'],
	keep: [
		{ file: 'build/package.sh', mode: 'package-tree', reason: 'the package keeps it' },
		{ file: 'tests/stage.lua', mode: 'package-tests', reason: 'stages a package' },
		{ file: 'old/edits.cjs', mode: 'as-written', reason: 'a move that is over' }
	]
};

const root = plantCheckout();
try {
	const at = { root, manifest: MANIFEST, manifestRel: 'manifest.json' };
	const result = plan(MOVE, at);
	const text = (rel) => result.rewrites.find((r) => r.source === rel)?.text;

	// The folder and the manifest.
	assert.equal(result.from, 'app/src/_shared');
	assert.equal(result.to, 'app/src/common');
	assert.equal(result.manifest.anchors['app.shared'], '{app}/src/common');
	assert.deepEqual(result.manifest.former['app.shared'], ['app/src/_shared']);

	// Token rules: prose, a quoted path and alternations are renamed, a local stays.
	assert.equal(
		text('app/src/_shared/core/a.lua'),
		'-- the common tree\nlocal _shared = nil\nreturn "common/core"\n'
	);
	assert.equal(
		result.rewrites.find((r) => r.source === 'app/src/_shared/core/a.lua').file,
		'app/src/common/core/a.lua',
		'a file inside the folder moves with it'
	);
	assert.equal(
		text('scripts/check.cjs'),
		"const re = /^(linux|common)\\//; const p = appPath('common', 'x');\n"
	);
	assert.equal(text('scripts/test_shared_bubble.cjs'), undefined, 'a longer name is no token');
	assert.equal(text('app/src/linux/boot.lua'), 'local x = "../common/core"\n');

	// Keep modes: a package tree renames the checkout path only; a package test
	// also renames the sibling of a driver root, and keeps the nested package tree.
	assert.equal(text('build/package.sh'), 'cp -r "$ROOT/app/src/common/." "$BUILD/_shared/"\n');
	assert.equal(
		text('tests/stage.lua'),
		'local a = driver_root() .. "/../common/x"\nlocal b = root .. "/_shared"\n'
	);
	assert.equal(text('old/edits.cjs'), undefined, 'a file kept as written is not rewritten');
	// One line names the checkout and the installed tree: each token is decided alone.
	assert.equal(
		text('tests/run.sh'),
		'cp app/src/common/a /usr/lib/app/_shared/a; P="$LIB_ROOT/_shared"\n'
	);
	// A class of separators in a pattern makes its neighbor a path segment.
	assert.equal(
		text('tests/globs.cjs'),
		'const re = /^app\\/common[\\\\/]x$/; const two = /[\\\\/]common/;\n'
	);
	assert.deepEqual(result.unused, [], 'every keep rule matched');

	// A pin of a rewritten file follows it, and so does a pin of the file that holds it; a history file keeps its words, its link follows.
	assert.deepEqual(
		result.pins.map(({ holder, file }) => [holder, file]),
		[
			['app/src/linux/pins.json', 'app/src/linux/boot.lua'],
			['app/src/linux/approval.json', 'app/src/linux/pins.json']
		]
	);
	assert.equal(
		text('app/notes/old.md'),
		'The `_shared` folder, see [it](../src/common/core/a.lua).\n'
	);
	assert.equal(text('notes/about-move.md'), undefined, 'a file about the move stays as written');

	// A keep rule that matches nothing is reported; an applied move is refused.
	const stale = plan(
		{ ...MOVE, keep: [{ file: 'gone.sh', mode: 'package-tree', reason: 'was there' }] },
		at
	);
	assert.deepEqual(
		stale.unused.map((k) => k.glob),
		['gone.sh']
	);
	assert.throws(() => moveContext({ ...MOVE, applied: 'abc' }, at), /renamed by abc already/);

	// The rules alone: a block comment of AutoHotkey is prose.
	const ahk = rewriteText(
		moveContext(MOVE, at),
		'x.ahk',
		' * @param SharedDir The _shared folder.'
	);
	assert.equal(ahk.text, ' * @param SharedDir The common folder.');

	// A chain of pins is written from its start, whatever order it was found in.
	const onDisk = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
	fs.writeFileSync(path.join(root, 'app/src/linux/boot.lua'), text('app/src/linux/boot.lua'));
	resealPins(root, [...result.pins].reverse());
	const pins = `{ "boot": "${sha256(text('app/src/linux/boot.lua'))}" }\n`;
	assert.equal(onDisk('app/src/linux/pins.json'), pins);
	assert.equal(onDisk('app/src/linux/approval.json'), `{ "pins": "${sha256(pins)}" }\n`);
	const [first, second] = result.pins;
	assert.throws(
		() => resealPins(root, [first, { ...second, holder: first.file, file: first.holder }]),
		/files pin each other/
	);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

// ------------------------------------------------------------- live move files

const RENAMES = repoPaths.abs('tools.maintainer', 'renames');
const moves = fs.readdirSync(RENAMES).filter((name) => name.endsWith('.json'));
assert.ok(moves.length >= 1, 'no move file in the renames folder');
for (const name of moves) {
	const data = JSON.parse(fs.readFileSync(path.join(RENAMES, name), 'utf8'));
	if (data.applied) {
		assert.equal(
			path.posix.basename(repoPaths.rel(data.anchor)),
			data.to,
			`${name}: applied by ${data.applied}, yet ${data.anchor} does not end with ${data.to}`
		);
		continue;
	}
	for (const template of data.describes || [])
		assert.ok(
			fs.existsSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(template))),
			`${name}: ${template} is gone`
		);
	const result = plan(data);
	assert.deepEqual(
		result.unused.map((k) => `${k.glob} ${k.pattern}`),
		[],
		`${name}: a keep rule matches nothing`
	);
	assert.ok(result.rewrites.length > 0, `${name}: the move rewrites nothing`);
	assert.ok(
		!result.rewrites.some((r) => r.text.includes(result.from)),
		`${name}: a checkout path is left`
	);
	if (name !== 'shared-to-common.json') continue;
	// The Linux driver names the shared tree in two files, one per language: both
	// give the repository's folder name for a checkout and _shared for a package.
	const checkoutName = path.posix.basename(result.from);
	const lua = fs.readFileSync(
		repoPaths.abs('ergoptia.linux', 'core/fs/engine/common_folder.lua'),
		'utf8'
	);
	const shell = fs.readFileSync(
		repoPaths.abs('ergoptia.linux', 'core/fs/engine/common_folder.sh'),
		'utf8'
	);
	assert.equal(
		/^\tcheckout = "([^"]+)",$/m.exec(lua)?.[1],
		checkoutName,
		'common_folder.lua checkout'
	);
	assert.equal(
		/^ERGOPTI_COMMON_CHECKOUT='([^']+)'$/m.exec(shell)?.[1],
		checkoutName,
		'common_folder.sh'
	);
	assert.equal(/^\tpackage = "([^"]+)",$/m.exec(lua)?.[1], '_shared', 'common_folder.lua package');
	assert.equal(
		/^ERGOPTI_COMMON_PACKAGE='([^']+)'$/m.exec(shell)?.[1],
		'_shared',
		'common_folder.sh'
	);
	const folders = result.rewrites.filter((r) => /common_folder\.(lua|sh)$/.test(r.file));
	assert.equal(folders.length, 2, 'the move rewrites both common_folder files');
	for (const r of folders) {
		assert.match(r.text, new RegExp(`(checkout = "${data.to}"|CHECKOUT='${data.to}')`), r.file);
		assert.match(r.text, /(package = "_shared"|PACKAGE='_shared')/, r.file);
	}
}

console.log(`rename-folder: the planted move holds, ${moves.length} move file(s) checked`);
