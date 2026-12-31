// tools/test/test-menu-delegation-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Evidence That A Driver Reaches A Shared Menu
 * DESCRIPTION:
 * Which spelling of a call, a render, a handler key or a wiring counts as
 * reaching a shared menu method, on planted Lua and AutoHotkey, and that the
 * Windows shortcut construction is credited only from the driver's own bodies.
 * A lookalike credited here would hide a menu no driver draws.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared, appPath } = require('../lib/paths.cjs');
const delegation = require('../lib/menu/menu-shared-delegation.cjs');
const { shortcutConstructionReaderEvidence } = require('../lib/menu/menu-row-availability.cjs');

const MODULE = 'menu.engine.personal_files';
const BUILDER = 'metrics.engine.view.menu_commands';
const text = (...lines) => lines.join('\n');

/** What native sources reach: each shared part with its handlers. */
function reached(native, sharedSource, rel = 'driver.lua') {
	return delegation
		.delegatedMenuSources([{ rel, src: native }], '/shared', () => sharedSource)
		.map(({ rel: part, handlers }) => [part, [...handlers].join(' ')]);
}
const IMPORT = `local P = require("${MODULE}")`;
const USES = `${IMPORT}\nP.build(x)`;
const shared1 = (body) => `local M = {}\nfunction M.build(manifest)\n${body}\nend\nreturn M`;
const DRAWS = 'return manifest.build("rows")';
const BUILD = `${MODULE}.build`;

// ==============================
// ======= 1/ Calls =======
// ==============================

assert.deepEqual(reached(USES, shared1(DRAWS)), [[BUILD, '']]);
for (const native of [`${IMPORT}\nreturn P.build()`, `${IMPORT}\nlocal a = { P.build(x) }`])
	assert.deepEqual(reached(native, shared1(DRAWS)), [[BUILD, '']], native);
for (const native of [
	`${IMPORT}\nP:build(x)`,
	`${IMPORT}\nP.build = x`,
	`${IMPORT}\nx.P.build(x)`,
	`${IMPORT}\nx:P.build(x)`,
	`${IMPORT}\nfunction P.build(x) end`,
	`${IMPORT}\n"P".build(x)`,
	`${IMPORT}\nP["build"](x)`,
	`local P = import("${MODULE}")\nP.build(x)`,
	`local P = require(${MODULE})\nP.build(x)`,
	`local P = require["${MODULE}"]\nP.build(x)`,
	`local P = require("${MODULE}", 1)\nP.build(x)`,
	`local P, require("${MODULE}")\nP.build(x)`
])
	assert.deepEqual(reached(native, shared1(DRAWS)), [], native);
assert.deepEqual(reached(USES, shared1(DRAWS), 'driver.ahk'), [], 'only Lua loads the shared Lua');
{
	const asked = [];
	delegation.delegatedMenuSources(
		[{ rel: 'a.lua', src: `${USES}\nrequire("${BUILDER}").build(x)` }],
		'/root',
		(file) => {
			asked.push(file);
			return '';
		}
	);
	assert.deepEqual(asked.sort(), [
		path.join('/root', 'menu/engine/personal_files.lua'),
		path.join('/root', 'metrics/engine/view/menu_commands.lua')
	]);
	const real = delegation.delegatedMenuSources([{ rel: 'a.lua', src: USES }], shared());
	assert.ok(real.length > 0, 'the shared tree is read by default');
}
assert.equal(
	delegation.delegatedMenuSources(
		['a.lua', 'b.lua'].map((rel) => ({ rel, src: USES })),
		'/shared',
		() => shared1(DRAWS)
	).length,
	1,
	'a method two files reach is listed once'
);

// ==============================
// ======= 2/ Renders =======
// ==============================

const TEMPLATE = 'local manifest = opts.manifest\n';
const RENDERS = {
	[DRAWS]: true,
	'return x.manifest.build("rows")': true,
	[`${TEMPLATE}return manifest.template_rows("rows")`]: true,
	'return manifest.template_rows("rows")': false,
	'manifest = opts.manifest\nreturn manifest.template_rows("rows")': false,
	'local manifest = opts\nreturn manifest.template_rows("rows")': false,
	'local manifest = other.manifest\nreturn manifest.template_rows("rows")': false,
	'local manifest = opts.other\nreturn manifest.template_rows("rows")': false,
	'local other = opts.manifest\nreturn manifest.template_rows("rows")': false,
	[`${TEMPLATE}return x.manifest.template_rows("rows")`]: false,
	[`${TEMPLATE}return x:manifest.template_rows("rows")`]: false,
	'return manifest.build(rows)': false,
	'return manifest.build "rows"': false,
	'return manifest:build("rows")': false,
	'return manifest.other("rows")': false,
	'return other.build("rows")': false,
	'return "manifest".build("rows")': false,
	'-- manifest.build("rows")': false
};
for (const [body, renders] of Object.entries(RENDERS))
	assert.deepEqual(reached(USES, shared1(body)), renders ? [[BUILD, '']] : [], body);
{
	const chain = (first, second) =>
		text(
			'local M = {}',
			'function M.build(manifest)',
			first,
			'end',
			'function M.other(manifest)',
			second,
			'end',
			'local function M_unused() return M.lost("rows") end',
			'return M'
		);
	const both = [
		[`${MODULE}.other`, ''],
		[BUILD, '']
	];
	assert.deepEqual(reached(USES, chain('M.other(manifest)', DRAWS)), both);
	assert.deepEqual(reached(USES, chain(DRAWS, DRAWS)), [[BUILD, '']], 'an unused neighbour');
	assert.deepEqual(reached(USES, chain('M.other(manifest)', 'M.build(manifest)')), [], 'a cycle');
	assert.deepEqual(reached(USES, chain('M.gone(manifest)', DRAWS)), []);
	assert.deepEqual(
		reached(USES, chain('M.other(manifest)', `M.build(manifest) ${DRAWS}`)),
		both,
		'a cycle that draws'
	);
}

// ==============================
// ======= 3/ Handler keys =======
// ==============================

const HANDLERS = {
	'a = command(x)': 'a',
	'a = mutation(x)': 'a',
	'a = function() end': 'a',
	'a = other(x)': '',
	'a == command(x)': '',
	'["a b"] = command(x)': 'a b',
	'["a"] = mutation(x), ["b"] = function() end': 'a b',
	'["a"] = other(x)': '',
	'[a] = command(x)': '',
	'["a"], command(x)': '',
	'"a" = command(x)': ''
};
for (const [fields, keys] of Object.entries(HANDLERS))
	assert.deepEqual(
		reached(USES, shared1(`return manifest.build("rows", { ${fields} })`)),
		[[BUILD, keys]],
		fields
	);
{
	const [part] = delegation.delegatedMenuSources([{ rel: 'a.lua', src: USES }], '/shared', () =>
		shared1(`${DRAWS} -- a = command(x)`)
	);
	assert.deepEqual([...part.handlers], []);
	assert.ok(part.src.startsWith('function M.build(manifest)'));
	assert.ok(!part.src.includes('command'), 'a comment is no evidence');
}

// ==============================
// ======= 4/ Shared builders =======
// ==============================

const COMMANDS = 'local COMMAND = require("settings._generated.keys").COMMAND';
const WIRING = 'M.WIRING = { { id = "one", port = x }, { sub = { id = COMMAND.METRICS_TOGGLE } } }';
const READS = 'function M.build(ports) return M.WIRING end';
const builder = ({ commands = COMMANDS, wiring = WIRING, reads = READS } = {}) =>
	text(commands, wiring, reads);
const CALLS = `x = require("${BUILDER}").build(x)`;
const WIRED = [[`${BUILDER}.WIRING`, 'one metrics_toggle']];
assert.deepEqual(reached(CALLS, builder()), WIRED);
assert.deepEqual(reached(`return require("${BUILDER}").build(x)`, builder()), WIRED);
assert.deepEqual(reached(`B = require("${BUILDER}")\nB.build(x)`, builder()), WIRED);
assert.deepEqual(reached(`${CALLS}\n${CALLS}`, builder()), WIRED);
for (const native of [
	`x = a.require("${BUILDER}").build(x)`,
	`x = a:require("${BUILDER}").build(x)`,
	`function require("${BUILDER}").build(x) end`,
	`x = load("${BUILDER}").build(x)`,
	`x = require "${BUILDER}".build(x)`,
	`x = require(${BUILDER}).build(x)`,
	`x = require("${BUILDER}"):build(x)`,
	`x = require("${BUILDER}").build`,
	`x = require("${BUILDER}").other(x)`,
	`x = require("${BUILDER}", 1).build(x)`,
	`B, require("${BUILDER}")\nB.build(x)`,
	`B = require("${BUILDER}")\nB.other(x)`,
	`"B" = require("${BUILDER}")\nB.build(x)`
])
	assert.deepEqual(reached(native, builder()), [], native);
for (const commands of [
	'',
	'COMMAND = require("settings._generated.keys").COMMAND',
	'local OTHER = require("settings._generated.keys").COMMAND',
	'local COMMAND, require("settings._generated.keys").COMMAND',
	'local COMMAND = load("settings._generated.keys").COMMAND',
	'local COMMAND = require("settings.other").COMMAND',
	'local COMMAND = require("settings._generated.keys"):COMMAND',
	'local COMMAND = require("settings._generated.keys").OTHER',
	'local COMMAND = require("settings._generated.keys").COMMAND.X'
])
	assert.deepEqual(reached(CALLS, builder({ commands })), [], commands);
for (const reads of [
	'',
	'function M.other(ports) return M.WIRING end',
	'function M.build(ports) return M.OTHER end',
	'function M.build(ports) return X.WIRING end',
	'function M.build(ports) return M:WIRING() end',
	'function M.build(ports) return "M".WIRING end'
])
	assert.deepEqual(reached(CALLS, builder({ reads })), [], reads);
for (const wiring of [
	'',
	'X.WIRING = { { id = "one" } }',
	'M:WIRING = { { id = "one" } }',
	'M.OTHER = { { id = "one" } }',
	'M.WIRING, { { id = "one" } }',
	'M.WIRING = f({ id = "one" })',
	'X.M.WIRING = { { id = "one" } }',
	'X:M.WIRING = { { id = "one" } }',
	'M.WIRING = { { id = "one" }',
	'M.WIRING = { { id = other } }',
	'M.WIRING = { { id = COMMAND } }',
	'M.WIRING = { { id = COMMAND:METRICS_TOGGLE } }',
	'M.WIRING = { { id = OTHER.METRICS_TOGGLE } }',
	'M.WIRING = { { id = "one" }, { id = COMMAND.NOT_ONE } }'
])
	assert.deepEqual(reached(CALLS, builder({ wiring })), [], wiring);
const WIRINGS = {
	'M.WIRING = { x.id == 1, "id", y.id = "no", id = "one" }': 'one',
	'M.WIRING = { f(id), [g[1]] = { id = "one" } }\nlate = { id = "two" }': 'one',
	'M.WIRING = {}': '',
	'M.WIRING = { "}", id = "one" }': 'one'
};
for (const [wiring, ids] of Object.entries(WIRINGS))
	assert.deepEqual(reached(CALLS, builder({ wiring })), [[`${BUILDER}.WIRING`, ids]], wiring);
{
	const [wired] = delegation.delegatedMenuSources([{ rel: 'a.lua', src: CALLS }], '/shared', () =>
		builder({ wiring: 'M.WIRING = { -- note\n id = "one" }' })
	);
	assert.match(wired.src, /^M\.WIRING = \{ *\n id = "one" \}$/);
}

// ==============================
// ======= 5/ Published templates =======
// ==============================

const LUA = 'ManifestMenu.template_rows("s", {}, {})';
const AHK = 'MenuRenderer_TemplateRows("s", Map())';
const PUBLISHED = [
	[LUA, '.lua', true],
	['return ManifestMenu.template_rows("s")', '.lua', true],
	['ManifestMenu.template_rows("t")', '.lua', false],
	['ManifestMenu.template_rows("s" .. x)', '.lua', false],
	['ManifestMenu.template_rows(s)', '.lua', false],
	['ManifestMenu.template_rows "s"', '.lua', false],
	['ManifestMenu:template_rows("s")', '.lua', false],
	['ManifestMenu.other("s")', '.lua', false],
	['Other.template_rows("s")', '.lua', false],
	['x.ManifestMenu.template_rows("s")', '.lua', false],
	['x:ManifestMenu.template_rows("s")', '.lua', false],
	['function ManifestMenu.template_rows("s")', '.lua', false],
	['function template_rows("s")', '.lua', false],
	[`-- ${LUA}`, '.lua', false],
	[LUA, '.ahk', false],
	[AHK, '.ahk', true],
	['MenuRenderer_TemplateRows("s")', '.ahk', true],
	['x.MenuRenderer_TemplateRows("s")', '.ahk', false],
	['MenuRenderer_TemplateRows("t")', '.ahk', false],
	['MenuRenderer_TemplateRows("s" x)', '.ahk', false],
	['MenuRenderer_Other("s")', '.ahk', false],
	[`; ${AHK}`, '.ahk', false],
	[AHK, '.lua', false]
];
for (const [source, extension, published] of PUBLISHED)
	assert.equal(delegation.publishesMenuTemplate(source, extension, 's'), published, source);
{
	const reader = delegation.menuTemplatePublicationReader(
		`${LUA}\n${LUA.replace('"s"', '"t"')}`,
		'.lua'
	);
	assert.deepEqual(['s', 't', 'u'].map(reader), [true, true, false], 'one reader, many sections');
	for (const section of ['personal_info_editor_frame', 'llm_download_shortcut_frame'])
		assert.equal(delegation.publishesMenuTemplate(LUA, '.lua', section), false, section);
	assert.equal(
		delegation.publishesMenuTemplate(
			LUA.replace('"s"', '"llm_download_shortcut_frame"'),
			'.lua',
			'llm_download_shortcut_frame'
		),
		true
	);
	assert.equal(
		delegation.publishesMenuTemplate(
			LUA.replace('"s"', '"personal_info_editor_frame"'),
			'.lua',
			'personal_info_editor_frame'
		),
		false,
		'the editor is published by its retained projection alone'
	);
	assert.equal(
		delegation.publishesMenuTemplate(
			AHK.replace('"s"', '"personal_info_editor_frame"'),
			'.ahk',
			'personal_info_editor_frame'
		),
		true
	);
}
assert.deepEqual(delegation.combineMenuVisibility(['a', 'b', 'c'], ['c', 'z'], ['a', 'y']), [
	'a',
	'c'
]);

// ==============================
// ======= 6/ The Windows shortcut construction =======
// ==============================

const RECIPE = 'shortcut_extension_construction_ahk';
const menu = JSON.parse(fs.readFileSync(shared('menu/_generated/menu_manifest.json'), 'utf8'));
const windows = fs.readFileSync(appPath('windows/shortcuts/ui/menu/shortcuts.ahk'), 'utf8');
const renderer = fs.readFileSync(appPath('windows/menu/engine/manifest_menu.ahk'), 'utf8');
const evidence = (changes = {}) => {
	const given = { menu, windows, renderer, ...changes };
	return shortcutConstructionReaderEvidence(given.menu, given.windows, given.renderer);
};
const recipe = menu[RECIPE];
assert.deepEqual(evidence(), {
	sections: [recipe.result_frame],
	captionGetters: ['shortcut_extension_name'],
	presentWhen: recipe.append_outcomes.map((outcome) => `shortcut_extension_builder_${outcome}`)
});
const marked = (list) => Object.assign([...list], { more: 1 });
const refusedMenus = [
	...[null, 'x', [], Object.create(menu)],
	{ ...menu, [RECIPE]: undefined },
	{ ...menu, [Symbol('s')]: 1 },
	Object.fromEntries(Object.entries(menu).filter(([key]) => key !== RECIPE)),
	...[
		{ kind: 'x' },
		{ program: 'x' },
		{ program: marked(recipe.program) },
		{ append_outcomes: marked(recipe.append_outcomes) },
		{ append_outcomes: Array(1) },
		{ result_frame: 'gone' }
	].map((changes) => ({ ...menu, [RECIPE]: { ...recipe, ...changes } })),
	{ ...menu, [recipe.result_frame]: 'x' },
	{ ...menu, [recipe.result_frame]: marked(menu[recipe.result_frame]) }
];
for (const [index, refused] of refusedMenus.entries())
	assert.equal(evidence({ menu: refused }), null, `menu ${index}`);
const HELPERS = { windows: '_SC_ObserveExtensionMenu(', renderer: '_MR_TemplateRows(' };
for (const [part, helper] of Object.entries(HELPERS)) {
	const source = { windows, renderer }[part];
	const own = `\n${helper}`;
	assert.equal(source.split(own).length, 2, `${helper} has one definition`);
	for (const [change, why] of [
		['', 'no source'],
		[3, 'no text'],
		[`${source}\n}`, 'an unbalanced brace'],
		[`${source}\n{`, 'an open brace'],
		[source.replace(own, `\nGone_${helper}`), 'a renamed owner'],
		[source.replace(own, `\n; ${helper}`), 'a commented owner'],
		[`${source}\n${helper}) {\n}\n`, 'a second owner'],
		[source.replace(own, `\nif x ${helper}`), 'an owner that does not start its line']
	])
		assert.equal(evidence({ [part]: change }), null, `${part}: ${why}`);
	const body = source.indexOf('\n', source.indexOf(own) + 1);
	assert.equal(
		evidence({ [part]: `${source.slice(0, body)}\n\tX := 1${source.slice(body)}` }),
		null,
		`${part}: one more statement`
	);
	assert.notEqual(evidence({ [part]: `; note\n${source}\n; } "\n` }), null, 'comments around it');
}

console.log('menu delegation evidence: ok');
