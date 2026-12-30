// tools/test/mutation/tools/structure/apply-rewrite.test.js

/**
 * ==============================================================================
 * MODULE: What A Step Rewrites In One File
 * DESCRIPTION:
 * The plan lists the references a file makes to what moves; the applier turns
 * each into its new spelling. A reference is a whole token: what only looks
 * like it stays, and what no rule can spell stops the step.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { rewriteText } from '../../../../audit/structure/apply-step.cjs';
import { TREES_REL } from '../../../../lib/paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const FILE = `${TREES_REL}/linux/user.lua`;
const at = (treePath) => `${TREES_REL}/${treePath}`;

/** Rewrites a text with rows given as [kind, old, new, more]. */
function rewrite(text, rows, file = FILE) {
	const full = rows.map(([kind, old, next, more]) => ({ kind, old, new: next, file, ...more }));
	return rewriteText(text, full, new Map(), file);
}

/** A path row whose target is given from the drivers' root. */
const tree = (old, target, kind = 'path') => [
	kind,
	old,
	target,
	{ resolution: { form: 'tree', lead: '', newRepo: at(target) } }
];

test('a path is replaced as a whole token and never inside a longer one', () => {
	const row = [tree('linux/a/x.lua', 'linux/b/x.lua')];
	const same = [
		'my_linux/a/x.lua',
		'9linux/a/x.lua',
		'.linux/a/x.lua',
		'-linux/a/x.lua',
		'y/linux/a/x.lua',
		'y\\linux/a/x.lua',
		'linux/a/x.lua2',
		'linux/a/x.lua_',
		'linux/a/x.lua-old',
		'linux/a/x.lua.bak',
		'linux/a/xzlua'
	];
	assert.equal(rewrite(same.join('\n'), row), same.join('\n'));
	assert.equal(
		rewrite('"linux/a/x.lua", (linux/a/x.lua). linux/a/x.lua/ linux/a/x.lua', row),
		'"linux/b/x.lua", (linux/b/x.lua). linux/b/x.lua/ linux/b/x.lua'
	);
});

test('a folder is not replaced as the head of a longer path', () => {
	for (const kind of ['dir', 'dir-successor']) {
		const row = [tree('linux/a', 'linux/b', kind)];
		assert.equal(rewrite('linux/a, linux/a/ "linux/a"', row), 'linux/b, linux/b/ "linux/b"');
		for (const longer of ['linux/a/x', 'linux/a\\x', 'linux/a/.x', 'linux/a/%s', 'linux/a/-'])
			assert.equal(rewrite(longer, row), longer);
	}
	const file = [tree('linux/a', 'linux/b')];
	assert.equal(rewrite('linux/a/x', file), 'linux/b/x', 'a file row has no such bound');
});

test('the longest row runs first, and what it wrote is never rewritten again', () => {
	const rows = [
		tree('linux/a', 'linux/z', 'dir'),
		tree('linux/a/a/x.lua', 'linux/a/y.lua'),
		['join', "'a', 'x'", "'linux/a'"]
	];
	assert.equal(
		rewrite("linux/a linux/a/a/x.lua 'a', 'x'", rows),
		"linux/z linux/a/y.lua 'linux/a'"
	);
});

test('a path read as shared is left to the driver whose folder stands before it', () => {
	const row = [
		'path',
		'a/x.lua',
		'',
		{ resolution: { form: 'shared', lead: '', newRepo: at('_shared/b/x.lua') } }
	];
	const own = 'DRIVER_DIR .. "a/x.lua"';
	assert.equal(rewrite(`${own}; SHARED .. "a/x.lua"`, [row]), `${own}; SHARED .. "b/x.lua"`);
	const plain = ['path', 'a/x.lua', '', { resolution: { ...row[3].resolution, form: 'root' } }];
	assert.equal(rewrite(own, [plain]), 'DRIVER_DIR .. "../_shared/b/x.lua"');
	assert.equal(rewrite('a/x.lua', [tree('a/x.lua', 'linux/b.lua')]), 'linux/b.lua');
});

test('the kinds that quote a whole site are replaced as written, every time', () => {
	for (const kind of [
		'lua-rewrite',
		'lua-tail',
		'lua-climb',
		'folder-edit',
		'lua-module-quoted',
		'lua-module-member',
		'lua-module-list',
		'lua-prefix-pattern',
		'scope-split',
		'shared-prefix',
		'source-check',
		'tree-list',
		'lua-concat',
		'ahk-scriptdir',
		'join',
		'join-successor'
	])
		assert.equal(
			rewrite('xf(a.b)y f(a.b) f(a1b)', [[kind, 'f(a.b)', 'g($&)']]),
			'xg($&)y g($&) f(a1b)',
			kind
		);
});

test('a listed edit whose text is gone, and a refused reference, stop the step', () => {
	assert.throws(
		() => rewrite('text', [['lua-rewrite', 'gone', 'new']]),
		new RegExp(`^Error: ${FILE}: the listed runtime edit no longer matches$`)
	);
	assert.equal(rewrite('text', [['folder-edit', 'gone', 'new']]), 'text');
	for (const kind of ['dir-split', 'lua-prefix-split', 'join-split', 'folder-edit-stale'])
		assert.throws(
			() => rewrite('old', [[kind, 'old', 'new']]),
			/refused reference .*user\.lua: old/
		);
});

test('what a reader has to judge is left as written', (t) => {
	const said = t.mock.method(console, 'log', () => {});
	const text = 'linux/a "gone" kept';
	const rows = [
		['lua-module', 'gone', '(retired)'],
		['dir-kept', 'kept', 'other'],
		['dir-split-prose', 'linux/a', '(split)']
	];
	assert.equal(rewrite(text, rows), text);
	assert.deepEqual(
		said.mock.calls.map((call) => call.arguments),
		[[`  review by hand: ${FILE} names retired gone`]]
	);
});

test('a module name is replaced between its quotes', () => {
	const row = [['lua-module', 'a.b', 'c.d']];
	assert.equal(
		rewrite(`require("a.b"), 'a.b', "a.b', "a.b.c", "axb", a.b`, row),
		`require("c.d"), 'c.d', "a.b', "a.b.c", "axb", a.b`
	);
	assert.equal(rewrite('require("a." .. n)', [['lua-prefix', 'a.', 'c.']]), 'require("c." .. n)');
});

test('a name of one word is a module only where it is loaded', () => {
	const row = (more) => [['lua-module', 'json', 'core.json', more]];
	const text = 'require("json") kind = "json"';
	assert.equal(rewrite(text, row()), 'require("core.json") kind = "json"');
	const key = [['lua-module', 'a.json', 'core.json', { resolution: { loadOnly: true } }]];
	const loads = 'require("a.json") kind = "a.json" Logger.error("a.json", x)';
	assert.equal(
		rewrite(loads, key),
		'require("core.json") kind = "a.json" Logger.error("core.json", x)'
	);
	assert.equal(rewrite('Logger.error("json", x)', row()), 'Logger.error("json", x)');
	const everywhere = [['lua-module', 'a.json', 'core.json', { resolution: {} }]];
	assert.equal(rewrite('kind = "a.json"', everywhere), 'kind = "core.json"');
});

test('a listed tool names its modules in its own values', () => {
	const tool = repoPaths.rel('tools.lib', 'menu', 'linux-menu-parts.cjs');
	const row = [['lua-module', 'a.b', 'c.d', { resolution: { listed: true } }]];
	const text = `const X = ['a.b', "a.b"]; say 'a.b'`;
	assert.equal(rewrite(text, row, tool), `const X = ['c.d', "a.b"]; say 'a.b'`);
	assert.equal(rewrite(text, row), text, 'another file lists nothing');
});

test('a module key spelled as a field, escaped or inside a text has its own bounds', () => {
	const field = [['lua-module-field', 'package.loaded.json', 'package.loaded["c.json"]']];
	assert.equal(
		rewrite('package.loaded.json = package.loaded.jsonx', field),
		'package.loaded["c.json"] = package.loaded.jsonx'
	);
	const escaped = [['lua-module-escaped', 'a%.b', 'c%.d']];
	assert.equal(
		rewrite('a%.b, xa%.b, %a%.b, .a%.b, a%.bc', escaped),
		'c%.d, xa%.b, %a%.b, .a%.b, a%.bc'
	);
	const inline = [['lua-module-inline', 'a.b', 'c.d']];
	assert.equal(
		rewrite(`a.b "load a.b, xa.b %a.b .a.b a.bc a.b.c a.b." 'a.b'`, inline),
		`a.b "load c.d, xa.b %a.b .a.b a.bc a.b.c c.d." 'c.d'`
	);
	const regex = [['path-regex', 'a\\/b', 'c\\/d']];
	assert.equal(rewrite('/a\\/b/ xa\\/b \\a\\/b a\\/bc', regex), '/c\\/d/ xa\\/b \\a\\/b a\\/bc');
});

test('a Go module path and a published region keep what they name', () => {
	const go = 'import "github.com/adrienm7/ergopti/linux/a/x.lua"';
	assert.equal(rewrite(go, [['join', 'linux/a/x.lua', 'z']]), go);
	const upgrade = repoPaths.rel('tools.test', 'test-compiled-save-upgrade.cjs');
	const text = 'extracted_assets: [\n\t\t"old"\n\t] old';
	assert.equal(
		rewrite(text, [['join', 'old', 'new']], upgrade),
		'extracted_assets: [\n\t\t"old"\n\t] new'
	);
	assert.equal(rewrite(text, [['join', 'old', 'new']]), 'extracted_assets: [\n\t\t"new"\n\t] new');
});

test('the shared root switches after every path, on what they left', () => {
	const rows = [
		['shared-root', '_shared/lua', '_shared'],
		tree('_shared/lua/a.lua', '_shared/b/a.lua')
	];
	assert.equal(
		rewrite('_shared/lua/a.lua _shared/lua/?.lua', rows),
		'_shared/b/a.lua _shared/?.lua'
	);
	assert.equal(rewrite('_shared/lua/?.lua', rows.slice(1)), '_shared/lua/?.lua');
});

test('more than ten references of one file all come back in their place', () => {
	const names = Array.from({ length: 12 }, (_, i) => `f${String(i).padStart(2, '0')}`);
	const rows = names.map((name) => ['join', name, `<${name}>`]);
	assert.equal(rewrite(names.join(' '), rows), names.map((name) => `<${name}>`).join(' '));
	assert.equal(rewrite('nothing of it', rows), 'nothing of it');
});

test('a token is replaced wherever it stands, not only the first time', () => {
	for (const [kind, old, fresh] of [
		['lua-module-field', 'package.loaded.json', 'package.loaded["c"]'],
		['lua-module-escaped', 'a%.b', 'c%.d'],
		['path-regex', 'a\\/b', 'c\\/d'],
		['lua-module', 'a.b', 'c.d'],
		['lua-prefix', 'a.', 'c.']
	]) {
		const spelled = (token) =>
			kind === 'lua-module' || kind === 'lua-prefix' ? `"${token}"` : token;
		const text = (token) => `${spelled(token)} , ${spelled(token)}`;
		assert.equal(rewrite(text(old), [[kind, old, fresh]]), text(fresh), kind);
	}
});

test('what a rewritten path leaves inconsistent is repaired, a file it leaves alone is not', () => {
	const check = (n, text) => `p:sub(1, ${n}) == "${text}"`;
	assert.equal(rewrite(check(3, 'ab/'), [['join', 'ab/', 'abcd/']]), check(5, 'abcd/'));
	const ladder = 'for _, d in ipairs({ r, r .. "/a/b" }) do mkdir(d) end';
	assert.equal(rewrite(ladder, [['join', 'gone', 'new']]), ladder);
});
