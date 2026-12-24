// tools/test/test-lib-linux-menu-parts.cjs

/**
 * ==============================================================================
 * MODULE: Linux Menu Parts Wiring Test
 * DESCRIPTION:
 * Recomposes a planted tray root from planted parts, and refuses each wiring the
 * composition would not read as Lua does, with the reason.
 *
 * ROOT CAUSE ENCODED:
 * The menu gates read the composed root. A definition moved, renamed or left out
 * by the composition is a gate that proves a menu no user has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const parts = require('../lib/linux-menu-parts.cjs');

const ROOT = parts.LINUX_MENU_ROOT;
const at = (name) => `linux/menu/ui/builder/${name}.lua`;
const lines = (...text) => `${text.join('\n')}\n`;
const planted = () => ({
	[ROOT]: lines(
		'-- the root',
		'local M = {}',
		'local Shared = require("core.shared")',
		'local LOG = "menu.ui.builder.builder"',
		'local _build_quit = require("menu.ui.builder.quit").build',
		'local _quit_row = require("menu.ui.builder.quit")._quit_row',
		'-- between',
		'local _build_reload = require("menu.ui.builder.reload").build',
		'function M.build()',
		'	return { _build_quit(), _quit_row(), _build_reload(Shared) }',
		'end',
		'return M'
	),
	[at('quit')]: lines(
		'-- quit',
		'local M = {}',
		'local Shared = require("core.shared")',
		'local Prompt = require("core.prompt")',
		'local ask = require("menu.ui.builder.dialogs").ask',
		'local LOG = "menu.ui.builder.quit"',
		'-- a row',
		'local function _quit_row()',
		'	return ask(Prompt)',
		'end',
		'local TITLE = "Quit"',
		'local COUNT = 12',
		'local function _build_quit()',
		'	return _quit_row(TITLE, Shared)',
		'end',
		'M.build = _build_quit',
		'M._quit_row = _quit_row',
		'return M'
	),
	[at('dialogs')]: lines(
		'local M = {}',
		'local Prompt = require("core.prompt")',
		'local LIMIT = 5',
		'local function ask(x)',
		'	return Prompt(x, LIMIT)',
		'end',
		'M.ask = ask',
		'return M'
	),
	[at('reload')]: lines(
		'local M = {}',
		'local ok, Clock = pcall(require, "core.clock")',
		'if not ok then Clock = nil end',
		'local ask = require("menu.ui.builder.dialogs").ask',
		'local function _build_reload(x)',
		'	return { x.M, ask(Clock) }',
		'end',
		'M.build = _build_reload',
		'return M'
	)
});
const compose = (change = () => {}) => {
	const sources = planted();
	change(sources);
	return parts.composeLinuxMenuRoot(sources);
};
const swap = (file, from, to) => (sources) => {
	assert.ok(sources[file].includes(from), from);
	sources[file] = sources[file].replace(from, () => to);
};

// ================================
// ======= 1/ A whole wiring ======
// ================================

const guarded = 'if not ok then Clock = nil end';
const clock = 'local ok, Clock = pcall(require, "core.clock")';
const held = (...changes) =>
	compose((sources) => {
		swap(ROOT, '-- between', `${clock}\n${guarded}`)(sources);
		for (const change of changes) change(sources);
	});
const composed = held();
assert.equal(composed.reason, undefined);
const expected = lines(
	'-- the root',
	'local M = {}',
	'local Shared = require("core.shared")',
	'local LOG = "menu.ui.builder.builder"',
	'local Prompt = require("core.prompt")',
	'local LIMIT = 5',
	'local function ask(x)',
	'	return Prompt(x, LIMIT)',
	'end',
	'',
	'local function _quit_row()',
	'	return ask(Prompt)',
	'end',
	'local TITLE = "Quit"',
	'local COUNT = 12',
	'local function _build_quit()',
	'	return _quit_row(TITLE, Shared)',
	'end',
	clock,
	guarded,
	'local function _build_reload(x)',
	'	return { x.M, ask(Clock) }',
	'end',
	'function M.build()',
	'	return { _build_quit(), _quit_row(), _build_reload(Shared) }',
	'end',
	'return M'
);
assert.deepEqual(composed, {
	ok: true,
	source: expected,
	parts: [at('dialogs'), at('quit'), at('reload')]
});
const alone = lines('local M = {}', 'return M');
assert.deepEqual(parts.composeLinuxMenuRoot({ [ROOT]: alone }), {
	ok: true,
	source: alone,
	parts: []
});

// ================================
// ======= 2/ What is refused =====
// ================================

const refused = (said, change, base = held) => {
	const result = base(change);
	assert.equal(result.ok, false, `${said} is refused`);
	assert.match(result.reason, said);
	assert.equal(result.source, undefined);
};
const root = (from, to) => swap(ROOT, from, to);
const quit = (from, to) => swap(at('quit'), from, to);
const dialogs = (from, to) => swap(at('dialogs'), from, to);
const reload = (from, to) => swap(at('reload'), from, to);

for (const sources of [
	undefined,
	{},
	{ [ROOT]: 5 },
	{ [ROOT]: 'local x = {' },
	{ [ROOT]: 'if x then' }
])
	assert.match(parts.composeLinuxMenuRoot(sources).reason, /unreadable root/);

const BIND = 'local _build_reload = require("menu.ui.builder.reload").build';
for (const [said, change] of [
	[
		/the root names itself outside its LOG/,
		root('return M', 'print("menu.ui.builder.builder")\nreturn M')
	],
	[
		/_build_other is bound from core\.other, which is no part module/,
		root(BIND, `${BIND}\nlocal _build_other = require("core.other").build`)
	],
	...[
		'local _build_reload = require("menu.ui.builder.reload")',
		'_build_reload = require("menu.ui.builder.reload").build',
		'local _build_reload = load("menu.ui.builder.reload").build',
		'local _build_reload = require["menu.ui.builder.reload"].build',
		'local _build_reload = require("menu.ui.builder.reload"):build()',
		'local _build_reload = "menu.ui.builder.reload"',
		'local 5 = require("menu.ui.builder.reload").build',
		'local _build_reload = require("menu.ui.builder.reload"].build',
		'local _build_reload = require["menu.ui.builder.reload").build',
		...['.x', ':x()', '()', '["x"]', '{}'].map((more) => `${BIND}${more}`),
		'do\nlocal _build_reload = require("menu.ui.builder.reload").build\nend'
	].map((wiring) => [/menu\.ui\.builder\.reload is wired other than/, root(BIND, wiring)]),
	[
		/menu\.ui\.builder\.quit is wired other than/,
		root('local _build_quit = require', '_build_quit = require')
	],
	[
		/builder\.lua: _build_reload reads a foreign field/,
		root(BIND, BIND.replace(').build', ')._build_reload'))
	],
	[
		/builder\.lua: _reload reads a foreign field/,
		root(BIND, BIND.replace('_build_reload', '_reload'))
	],
	...[
		'_build_quit = nil',
		'local _build_quit',
		'function _build_quit() end',
		'local x, _build_quit = 1',
		'local x, _build_quit',
		'local x, y, _build_quit',
		'for _build_quit in x do end'
	].map((write) => [/_build_quit is bound more than once/, root('return M', `${write}\nreturn M`)]),
	[/_build_quit is bound more than once/, root('local M = {}', '_build_quit = nil\nlocal M = {}')],
	[
		/menu\.ui\.builder\.quit is bound in two places/,
		(sources) => {
			root('local _quit_row = require("menu.ui.builder.quit")._quit_row\n', '')(sources);
			root(BIND, `${BIND}\nlocal _quit_row = require("menu.ui.builder.quit")._quit_row`)(sources);
		}
	],
	[
		/quit\.lua does not export _other as _other/,
		root(
			'_quit_row = require("menu.ui.builder.quit")._quit_row',
			'_other = require("menu.ui.builder.quit")._other'
		)
	],
	[
		/menu\.ui\.builder\.dialogs is bound after a part composed it/,
		root(BIND, `${BIND}\nlocal tell = require("menu.ui.builder.dialogs").tell`)
	]
])
	refused(said, change);

// A part: its opening, its exports and its end.
for (const [said, change] of [
	[/quit\.lua: unbalanced Lua blocks/, (sources) => delete sources[at('quit')]],
	[/quit\.lua: unbalanced Lua blocks/, quit('return M', 'if x then return M')],
	[/quit\.lua: must open with/, quit('local M = {}', 'local N = {}')],
	[/quit\.lua: must open with/, quit('local M = {}', 'local M = { 1 }')],
	[/quit\.lua: must end with/, quit('return M', 'return N')],
	[/quit\.lua: must end with/, quit('return M', 'return M, 1')],
	...[
		'M.build = _other',
		'M:build()',
		'M:build = _build_quit',
		'M.build = "_build_quit"',
		'M.build = 5',
		'M["build"] = _build_quit',
		'M.build(_build_quit)'
	].map((line) => [/quit\.lua: an export must be/, quit('M.build = _build_quit', line)]),
	[/duplicate export of build/, quit('M._quit_row = _quit_row', 'M.build = _quit_row')],
	[/duplicate export of row/, quit('M._quit_row = _quit_row', 'M.row = _build_quit')],
	[/`M\.row = _quit_row` exports under a foreign field/, quit('M._quit_row =', 'M.row =')],
	[/`M\._build_quit = _build_quit` exports under/, quit('M.build =', 'M._build_quit =')],
	[/quit\.lua: a statement follows the exports/, quit('M._quit_row = _quit_row', 'local x = 1')],
	[/quit\.lua: exports nothing/, quit('M.build = _build_quit\nM._quit_row = _quit_row\n', '')],
	[
		/quit\.lua: unsupported top-level statement at `print`/,
		quit('local TITLE', 'print(1)\nlocal TITLE')
	],
	[
		/quit\.lua: unsupported top-level statement at `function`/,
		quit('local TITLE', 'function x() end\nlocal TITLE')
	],
	...['', 'local x = 1', 'local x = 1\nreturn M', 'return M'].map((rest) => [
		/dialogs\.lua: exports nothing/,
		(sources) => {
			sources[at('dialogs')] = `local M = {}\n${rest}`;
		}
	]),
	[
		/quit\.lua: unsupported top-level statement at `;`/,
		quit('end\nlocal TITLE', 'end;\nlocal TITLE')
	],
	[/reload\.lua: unsupported top-level statement at `;`/, reload(guarded, `${guarded};`)],
	[
		/quit\.lua: unsupported top-level statement at `do`/,
		quit('-- a row', 'local A = 1 do local B = A end')
	]
])
	refused(said, change);

// A part: what stands before its definitions, and among them.
for (const [said, change] of [
	[
		/a part binding follows a definition/,
		quit('local TITLE', 'local ask = require("menu.ui.builder.dialogs").ask\nlocal TITLE')
	],
	[/binding ask reads a foreign field/, quit('dialogs").ask', 'dialogs").asks')],
	[
		/duplicate or unnamed definition/,
		quit('local TITLE = "Quit"', 'local function _quit_row() end')
	],
	[/duplicate constant/, quit('local COUNT = 12', 'local TITLE = 12')],
	[
		/LOG must name this module/,
		quit('LOG = "menu.ui.builder.quit"', 'LOG = "menu.ui.builder.reload"')
	],
	[
		/unsupported top-level statement at `\.`/,
		quit('LOG = "menu.ui.builder.quit"', 'LOG = "menu.ui.builder.quit" .. x')
	],
	[
		/LOG follows a definition/,
		quit('local TITLE', 'local LOG = "menu.ui.builder.quit"\nlocal TITLE')
	],
	[
		/an import follows a definition: local TITLE = require\("x"\)/,
		quit('local TITLE = "Quit"', 'local TITLE = require("x")')
	],
	[
		/an import follows a definition: local TITLE = "Quit" \.\. "x"/,
		quit('local TITLE = "Quit"', 'local TITLE = "Quit" .. "x"')
	],
	[/an import follows a definition: local COUNT = -5/, quit('COUNT = 12', 'COUNT = -5')],
	[
		/an import follows a definition: if x then y = 1 end/,
		quit('local TITLE', 'if x then y = 1 end\nlocal TITLE')
	],
	[
		/`local A = Other` reads Other, which the module never declared/,
		quit('-- a row', 'local A = Other')
	],
	[
		/`if ok then Global = nil end` reads Global, which/,
		reload(guarded, 'if ok then Global = nil end')
	],
	[/`local A = A` reads A, which/, quit('-- a row', 'local A = A')],
	[/`local A, B = B` reads B, which/, quit('-- a row', 'local A, B = B')],
	[/`if A then Prompt = nil end` reads A, which/, quit('-- a row', 'if A then Prompt = nil end')],
	[
		/`if A == 1 then Prompt = nil end` reads A, which/,
		quit('-- a row', 'if A == 1 then Prompt = nil end')
	],
	...['return M', 'x = M.ask', 'M.x = 1'].map((line) => [
		/a definition touches the module table/,
		quit('	return ask(Prompt)', `	${line}`)
	]),
	...['ask = nil', 'local ask = 1'].map((line) => [
		/dialogs\.lua: ask is written more than once/,
		dialogs('	return Prompt', `	${line}\n	return Prompt`)
	])
])
	refused(said, change);

// What only a part holds, once in the root.
for (const [said, change] of [
	[/reload\.lua: the root does not hold `if not ok then Clock = nil end`/, root(guarded, '')],
	[
		/dialogs\.lua: `local Prompt = require\("core\.other"\)` declares Prompt another part declares otherwise/,
		(sources) => {
			root(BIND, '')(sources);
			root('_build_reload(Shared)', '1')(sources);
			dialogs('core.prompt', 'core.other')(sources);
			quit('local ask', 'local Late = 1\nlocal ask')(sources);
		}
	],
	[
		/quit\.lua: the root reads Prompt, which only `local Prompt = require\("core\.prompt"\)` declares/,
		root('_build_reload(Shared)', 'Prompt')
	],
	[/quit\.lua: the root reads Prompt, which/, root('local M = {}', 'Prompt = nil\nlocal M = {}')],
	// A statement of the root is the part's only when it is the same to the byte, and whole.
	[/quit\.lua: the root reads Shared, which/, quit('"core.shared"', "'core.shared'")],
	...['.x', ':x()', '("x")', '["x"]', '{}'].map((more) => [
		/quit\.lua: the root reads Shared, which/,
		root('require("core.shared")', `require("core.shared")${more}`)
	]),
	[
		/quit\.lua: the root reads Shared, which/,
		root(
			'local Shared = require("core.shared")',
			'local function x()\n	local Shared = require("core.shared")\nend'
		)
	],
	[
		/quit\.lua: the root reads ask, which only `local ask = .*` binds/,
		root('_build_reload(Shared)', 'ask()')
	],
	[
		/reload\.lua: Later is read before `local Later = require\("core\.later"\)` declares it/,
		(sources) => {
			quit('ask(Prompt)', 'ask(Prompt, Later)')(sources);
			reload('local ask', 'local Later = require("core.later")\nlocal ask')(sources);
		}
	],
	[
		/quit\.lua: menu\.ui\.builder\.dialogs does not export tell as tell/,
		quit(
			'ask = require("menu.ui.builder.dialogs").ask',
			'tell = require("menu.ui.builder.dialogs").tell'
		)
	],
	[
		/part modules bind each other in a cycle/,
		dialogs('local LIMIT = 5', 'local probe = require("menu.ui.builder.quit").probe')
	],
	[
		/quit\.lua: menu\.ui\.builder\.dialogs must be bound in the root first/,
		root(BIND, `${BIND}\nlocal ask = require("menu.ui.builder.dialogs").ask`)
	],
	[/quit\.lua: menu\.ui\.builder\.reload must be bound in the root first/, quit('-- a row', BIND)]
])
	refused(said, change);

// What looks like one of them and is none.
for (const change of [
	root('return M', 'print("menu.ui.builder.other")\nreturn M'),
	root('return M', 'local other = require("core.other").build\nreturn M'),
	root(
		'return M',
		'x._build_quit = nil\nlocal t = { _build_quit = 1 }\nif _build_quit == nil then end\nreturn M'
	),
	root('_build_reload(Shared)', 'Shared.Prompt, Shared:ask()'),
	root('return M', 'f(x, _build_quit)\nlocal a = b, _build_quit\nreturn M'),
	root('return M', 'return { f(1), [2] = 3, _build_quit = 1 }, _build_quit'),
	root(BIND, `${BIND};`),
	root(
		'local M = {}\nlocal Shared = require("core.shared")',
		'local Shared = require("core.shared")'
	),
	quit('ask(Prompt)', 'ask(Prompt, "(")'),
	(sources) => {
		quit('ask(Prompt)', 'ask(Prompt, Shared.Later, Shared:Later(), "Later")')(sources);
		reload('local ask', 'local Later = require("core.later")\nlocal ask')(sources);
	},
	quit('ask(Prompt)', 'ask(Prompt, Shared.Later)'),
	reload('x.M', 'x.M, x.y.M')
])
	assert.equal(held(change).reason, undefined);

// Each statement of a part's header stands alone, whatever its value ends with.
for (const value of [
	'ok and Clock or not ok',
	'package.loaded',
	'package["loaded"]',
	'package:loaded()',
	'type(package) == "table" and rawget(package, "x") or nil',
	'{}',
	'true',
	'false',
	'"x"',
	'12',
	'ask'
]) {
	const statement = `local Extra = ${value}`;
	const { reason, source } = held(
		reload('").ask\n', `").ask\n${statement}\nlocal Shared = require("core.shared")\n`)
	);
	assert.equal(reason, undefined, statement);
	assert.equal(source.split(`${statement}\n`).length, 2, `${statement} is written once`);
	assert.equal(source.split('local Shared =').length, 2, `the root holds what follows ${value}`);
}

// The dialogs may be bound by the root itself, ahead of the parts that bind them.
const FIRST = 'local _build_quit = require("menu.ui.builder.quit").build';
const rooted = held(root(FIRST, `local ask = require("menu.ui.builder.dialogs").ask\n${FIRST}`));
assert.deepEqual(rooted.parts, composed.parts, rooted.reason);
assert.equal(rooted.source.split('local function ask(').length, 2);

// A module named menu_<section> builds that section.
const about = parts.composeLinuxMenuRoot({
	[ROOT]: 'local M = {}\nlocal _build_about = require("updater.ui.menu_about").build',
	'linux/updater/ui/menu_about.lua': lines(
		'local M = {}',
		'local function _build_about() end',
		'M.build = _build_about',
		'return M'
	)
});
assert.equal(about.source, 'local M = {}\nlocal function _build_about() end', about.reason);

// ================================
// ======= 3/ From the disk =======
// ================================

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-menu-parts-'));
try {
	assert.throws(
		() => parts.readLinuxMenuSources(folder),
		/^Error: Linux menu part \S+ is listed but linux\/\S+\.lua does not exist$/
	);
	const write = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(folder, file)), { recursive: true });
		fs.writeFileSync(path.join(folder, file), text);
	};
	// Every listed part must exist, even one nothing binds.
	for (;;) {
		try {
			parts.readLinuxMenuSources(folder);
			break;
		} catch (error) {
			const missing = /but (linux\/\S+\.lua) does not exist/.exec(error.message)?.[1];
			if (!missing) {
				assert.equal(error.code, 'ENOENT', 'then the root itself');
				break;
			}
			write(missing, 'unread');
		}
	}
	const sources = planted();
	root('-- between', `${clock}\n${guarded}`)(sources);
	for (const [file, text] of Object.entries(sources)) write(file, text);
	assert.deepEqual(parts.readLinuxMenuSources(folder), sources, 'the parts of a part follow');
	assert.equal(parts.linuxMenuRootSource(folder), expected);
	assert.equal(parts.readSourceFile(path.join(folder, ROOT)), expected);
	assert.equal(parts.readSourceFile(path.join(folder, at('quit'))), sources[at('quit')]);
	assert.equal(
		parts.readSourceFile(path.relative(process.cwd(), path.join(folder, ROOT))),
		expected,
		'a relative path names the same root'
	);
	write(ROOT, 'local x = {');
	assert.throws(
		() => parts.linuxMenuRootSource(folder),
		/^Error: Linux menu root refused: .*unreadable/
	);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log(
	'[OK] Linux menu wiring: a faithful split composes as written, and any other is refused.'
);
