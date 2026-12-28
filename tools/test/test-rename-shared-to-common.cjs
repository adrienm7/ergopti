// tools/test/test-rename-shared-to-common.cjs

/**
 * ==============================================================================
 * MODULE: Shared-To-Common Rename Test
 * DESCRIPTION:
 * The rename of `_shared` to `common` is replayed on a dev other branches
 * changed since it was written (plan restructure-final.md, section 5).
 * This test proves its token rules on the cases that broke a blind replace: a
 * Lua local named `_shared` stays, a folder name in a regular-expression
 * alternation and a word of a block comment are renamed, and a Linux package
 * tree keeps `_shared` while its checkout path is renamed. It also plans the
 * rename on the current tree, so a keep rule that no longer matches anything
 * fails here before a replay meets it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	classify,
	commentStart,
	rewriteText,
	plan
} = require('../maintainer/rename-shared-to-common.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const BUILD_SCRIPT = repoPaths.rel('tools.build', 'x.sh');
const OLD_ROOT = repoPaths.rel('ergoptia.shared');
const NEW_ROOT = OLD_ROOT.replace(/_shared$/, 'common');

const at = (line) => line.indexOf('_shared');

// Paths, literals and prose are renamed; identifiers in code are not.
assert.equal(
	classify('local root = dir .. "/../_shared"', at('local root = dir .. "/../_shared"'), '.lua'),
	'path'
);
assert.equal(
	classify("appPath('_shared', 'ui')", at("appPath('_shared', 'ui')"), '.cjs'),
	'quoted'
);
assert.equal(classify('local _shared = nil', at('local _shared = nil'), '.lua'), 'identifier');
assert.equal(
	classify('if _shared ~= nil then', at('if _shared ~= nil then'), '.lua'),
	'identifier'
);
assert.equal(classify('-- the _shared tree', at('-- the _shared tree'), '.lua'), 'prose');
assert.equal(classify(' * @param {String} SharedDir The _shared folder.', 28, '.ahk'), 'prose');
assert.equal(
	classify('/^(windows|_shared)\\//', at('/^(windows|_shared)\\//'), '.cjs'),
	'alternation'
);
assert.equal(
	classify('error("the _shared tree is gone")', at('error("the _shared tree is gone")'), '.lua'),
	'string'
);
assert.equal(classify('the `_shared` folder', at('the `_shared` folder'), '.md'), 'quoted');

// A comment opener inside a string opens no comment.
assert.equal(commentStart('x = "a -- b" -- c', ['--']), 13);
assert.equal(commentStart('Send("a;b") ; c', [';']), 12);

// Identifier parts are never tokens.
const parts = rewriteText('a.lua', 'local x = M._shared_status() or test_shared_doc', []);
assert.equal(parts.text, 'local x = M._shared_status() or test_shared_doc');

// A package-tree file keeps the package path and renames the checkout path.
const keeps = [
	{
		file: globToRegExp(BUILD_SCRIPT),
		glob: 'x',
		mode: 'package-tree',
		line: null,
		pattern: '',
		reason: 'r',
		hits: 0
	}
];
const tree = rewriteText(
	BUILD_SCRIPT,
	`SRC="\${ROOT}/${OLD_ROOT}"\ncp -r "$SRC/." "$BUILD/_shared/"`,
	keeps
);
assert.equal(tree.text, `SRC="\${ROOT}/${NEW_ROOT}"\ncp -r "$SRC/." "$BUILD/_shared/"`);
assert.equal(keeps[0].hits, 1);

// The current tree plans, and every keep rule still matches.
const result = plan();
assert.deepEqual(
	result.unused.map((k) => k.glob),
	[],
	'a keep rule of rename-shared-to-common.keep.json matches nothing'
);
assert.ok(
	result.rewrites.length > 1000,
	`the rename rewrites only ${result.rewrites.length} files`
);
assert.ok(!result.rewrites.some((r) => r.text.includes(OLD_ROOT)), 'a checkout path is left');

// The Linux driver names the shared tree in two files, one per language: both
// give the repository's folder name for a checkout and _shared for a package.
const checkoutName = path.posix.basename(OLD_ROOT);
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
	'common_folder.lua CHECKOUT'
);
assert.equal(
	/^ERGOPTI_COMMON_CHECKOUT='([^']+)'$/m.exec(shell)?.[1],
	checkoutName,
	'common_folder.sh CHECKOUT'
);
assert.equal(/^\tpackage = "([^"]+)",$/m.exec(lua)?.[1], '_shared', 'common_folder.lua PACKAGE');
assert.equal(
	/^ERGOPTI_COMMON_PACKAGE='([^']+)'$/m.exec(shell)?.[1],
	'_shared',
	'common_folder.sh PACKAGE'
);
const renamed = result.rewrites.filter((r) => /common_folder\.(lua|sh)$/.test(r.file));
assert.equal(renamed.length, 2, 'the rename rewrites both common_folder files');
for (const r of renamed) {
	assert.ok(
		/(checkout = "common"|CHECKOUT='common')/.test(r.text),
		`${r.file}: the checkout name is renamed`
	);
	assert.ok(
		/(package = "_shared"|PACKAGE='_shared')/.test(r.text),
		`${r.file}: the package name stays`
	);
}

// The files about the rename stay where the rename looks for them.
const keepData = JSON.parse(
	fs.readFileSync(repoPaths.abs('tools.maintainer', 'rename-shared-to-common.keep.json'), 'utf8')
);
for (const template of keepData.describes)
	assert.ok(
		fs.existsSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(template))),
		`${template} is gone`
	);
console.log(`rename-shared-to-common: rules hold, ${result.rewrites.length} files planned`);
