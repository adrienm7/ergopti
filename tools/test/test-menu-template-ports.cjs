// tools/test/test-menu-template-ports.cjs

/**
 * ==============================================================================
 * MODULE: Ports Handed To A Menu Template
 * DESCRIPTION:
 * When a native call binds a menu row to a real handler, on planted Lua and
 * AutoHotkey: the call itself, the table that carries the handler, the function
 * the handler names and the sections the template includes. A row credited
 * without a handler would be drawn and do nothing when chosen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	nativeTemplateBinding,
	nativeBuildCommandBinding
} = require('../lib/menu/menu-template-binding.cjs');

const text = (...lines) => lines.join('\n');
const quoted = (source) => JSON.stringify(source);

/** Holds a table of sources to whether they bind the row. */
function holds(binds, cases) {
	for (const [source, expected] of cases) assert.equal(binds(source), expected, quoted(source));
}

// ==============================
// ======= 1/ Lua =======
// ==============================

/** Whether a Lua source binds the key « go » of section « s » at a port. */
const lua = (source, port = 1, key = 'go', ...rest) =>
	nativeTemplateBinding(source, '.lua', 's', key, port, undefined, ...rest);
const call = (table, rest = ', {}') => `ManifestMenu.template_rows("s", ${table}${rest})`;
const INLINE = '{ go = function() run() end }';

holds(lua, [
	[call(INLINE), true],
	[call('{ go = function(a, b) if a then run() end end, other = x }'), true],
	[call('{ other = f(1, 2), go = function() run() end }'), true],
	[call('{ other = function() return 1, 2 end, go = function() run() end }'), true],
	[call('{ x = { 1, 2 }; go = function() run() end }'), true],
	[call("{ ['go'] = function() run() end }"), true],
	[call('{ ["go"] = function() run() end }'), true],
	[call('{ go = function() end }'), false],
	[call('{ go = function() run() end, 1 }'), false],
	[call('{ go = function() run() end, go = function() run() end }'), false],
	[call('{ other = function() run() end }'), false],
	[call('{ go = run() }'), false],
	[call('{ go = }'), false],
	[call('{ [go] = function() run() end }'), false],
	[call('{ ["g\\111"] = function() run() end }'), false],
	[call('{ [[go]] = function() run() end }'), false],
	[call('f({ go = function() run() end })'), false],
	[call('({ go = function() run() end })'), false],
	[call('{ go = function() run() end } or x'), false],
	[call(INLINE, ''), true],
	[call('x'), false],
	[`ManifestMenu.template_rows("t", ${INLINE}, {})`, false],
	[`ManifestMenu.template_rows(s, ${INLINE}, {})`, false],
	[`ManifestMenu.template_rows("s" .. x, ${INLINE}, {})`, false],
	[`x.ManifestMenu.template_rows("s", ${INLINE}, {})`, false],
	[`ManifestMenu:template_rows("s", ${INLINE}, {})`, false],
	[`ManifestMenu.other("s", ${INLINE}, {})`, false],
	[`-- ${call(INLINE)}`, false],
	[`ManifestMenu.template_rows("s", ${INLINE}, {}`, false],
	[`ManifestMenu.template_rows("s", ${INLINE}, ])`, false]
]);
holds(
	(source) => lua(source, 2),
	[
		[call('{}', `, ${INLINE}`), true],
		[call(INLINE), false],
		[call('{}', ''), false],
		[call('function() return 1, 2 end', `, ${INLINE}`), true]
	]
);

const NAMED = call('{ go = act }');
const ACT = 'local function act() run() end';
holds(lua, [
	[text(ACT, NAMED), true],
	[text('local act = function() run() end', NAMED), true],
	[text('local function act() end', NAMED), false],
	[text(NAMED, ACT), false],
	[text('function act() run() end', NAMED), false],
	[text('act = function() run() end', NAMED), false],
	[text('local act = 1', NAMED), false],
	[text(ACT, ACT, NAMED), false],
	[text(ACT, 'act = nil', NAMED), false],
	[text(ACT, 'x, act = 1, 2', NAMED), false],
	[text(ACT, 'act, x = 1, 2', NAMED), false],
	[text(ACT, 'x.act = nil', NAMED), true],
	[text(ACT, 'local act', NAMED), false],
	[text(ACT, 'local x, act', NAMED), false],
	[text(ACT, 'local x = act', NAMED), true],
	[text(ACT, 'local function other(act) run() end', NAMED), false],
	[text(ACT, 'local function other(x) act() end', NAMED), true],
	[text(ACT, NAMED, 'act = nil'), true],
	[text('do', ACT, 'end', NAMED), false],
	[text('do', ACT, NAMED, 'end'), true],
	[text('if x then', ACT, 'else', NAMED, 'end'), false],
	[text('if x then', 'else', ACT, NAMED, 'end'), true],
	[text('if x then', ACT, 'elseif y then', NAMED, 'end'), false],
	[text('repeat', ACT, 'until x', NAMED), false],
	[text('repeat', ACT, NAMED, 'until x'), true],
	[text('for i = 1, 2 do', ACT, 'end', NAMED), false],
	[text(ACT, 'local function build()', NAMED, 'end'), true],
	[text('local function build()', ACT, 'end', NAMED), false],
	[
		text('local function act() if x then run() elseif y then run() else run() end end', NAMED),
		true
	],
	[text('local function act() repeat run() until x end', NAMED), true],
	[text(ACT, call('{ go = act.x }')), false],
	[text(ACT, call('{ go = x.act }')), false],
	[text(ACT, call('{ go = act() }')), false],
	[text(ACT, call('{ go = "act" }')), false]
]);
assert.equal(lua(text('local function act() run()', NAMED)), false, 'an owner without its end');
assert.equal(lua(call('{ go = function() run() }')), false);

const CONSTANT = call('{ [COMMAND.METRICS_TOGGLE] = function() run() end }');
assert.equal(lua(CONSTANT, 1, 'metrics_toggle'), true);
for (const table of ['COMMAND.NOT_ONE', 'OTHER.METRICS_TOGGLE', 'COMMAND:METRICS_TOGGLE'])
	assert.equal(
		lua(CONSTANT.replace('COMMAND.METRICS_TOGGLE', table), 1, 'metrics_toggle'),
		false,
		table
	);

// ==============================
// ======= 2/ Included sections =======
// ==============================

const FROM_ROOT = `ManifestMenu.template_rows("root", ${INLINE}, {})`;
const include = (section, platforms) => ({
	type: 'include',
	section,
	...(platforms && { platforms })
});
const MENUS = [
	[{ root: [include('s')], s: [] }, true],
	[{ root: [include('mid')], mid: [null, { type: 'label' }, include('s')], s: [] }, true],
	[{ root: [include('mid'), include('s')], mid: [include('s')], s: [] }, true],
	[{ root: [include('s', ['hs', 'ahk'])], s: [] }, true],
	[{ root: [include('s', ['ahk'])], s: [] }, false],
	[{ root: [{ ...include('s'), type: 'group' }], s: [] }, false],
	[{ root: [], s: [] }, false],
	[{ root: [include('s')] }, false],
	[{ root: [include('s'), include('gone')], s: [] }, false],
	[{ root: [include('s'), include('')], s: [], '': [] }, false],
	[{ root: [include('s'), include(3)], s: [], 3: [] }, false],
	[{ root: [include('s')], s: [include('root')] }, false],
	[{ s: [include('s')] }, false],
	[{ s: [] }, false],
	[null, false]
];
for (const [menu, expected] of MENUS)
	assert.equal(lua(FROM_ROOT, 1, 'go', menu, 'hs'), expected, JSON.stringify(menu));
assert.equal(lua(FROM_ROOT, 1, 'go', MENUS[0][0], 'ios'), false);
assert.equal(lua(FROM_ROOT), false, 'without the menu, only the section itself');
assert.equal(lua(call(INLINE), 1, 'go', { s: [] }, 'linux'), true);

// ==============================
// ======= 3/ AutoHotkey =======
// ==============================

/** Whether an AutoHotkey source binds the key « go » of section « s » at a port. */
const ahk = (source, port = 1, key = 'go', sources) =>
	nativeTemplateBinding(source, '.ahk', 's', key, port, sources);
const row = (table, rest = ', Map()') => `Rows := MenuRenderer_TemplateRows("s", ${table}${rest})`;
const GO = 'Map("go", Act)';
const OWNER = 'Act(*) {\n\tRun()\n}';
holds(ahk, [
	[row('Map("go", (*) => Run())'), true],
	[row("Map('go', (*) => Run())"), true],
	[row('Map("x", F(1, 2), "go", (*) => Run())'), true],
	[row('Map("go", (*) => Run(), "x")'), false],
	[row('Map("go", (*) => Run(), "GO", 1)'), false],
	[row('Map("go", (*) => )'), false],
	[row('Map("go", (*) = Run())'), false],
	[row('Map("go", (*))'), false],
	[row('Map("g`o", (*) => Run())'), false],
	[row('Map(go, (*) => Run())'), false],
	[row('Map("go" x, (*) => Run())'), false],
	[row('Other("go", (*) => Run())'), false],
	[row('Map["go", (*) => Run()]'), false],
	[row('Map("go", (*) => Run()).Clone()'), false],
	[row('Map("x", (*) => Run())'), false],
	['x.MenuRenderer_TemplateRows("s", Map("go", (*) => Run()))', false],
	['MenuRenderer_TemplateRows("t", Map("go", (*) => Run()))', false],
	['MenuRenderer_Build("s", Map("go", (*) => Run()))', false],
	[text(OWNER, row(GO)), true],
	[text(row(GO), OWNER), true],
	[text('ACT(*) {\n\tRun()\n}', row(GO)), true],
	[text('Act(*) {\n}', row(GO)), false],
	[text(OWNER, OWNER, row(GO)), false],
	[text(OWNER, 'Act := 1', row(GO)), false],
	[text(OWNER, 'X.Act := 1', row(GO)), true],
	[text('class C {', OWNER, '}', row(GO)), false],
	[text('x Act(*) {\n\tRun()\n}', row(GO)), false],
	[text('Act(*)', row(GO)), false],
	[text(OWNER, 'Build(Act) {', row(GO), '}'), false],
	[text(OWNER, 'Build(X) {', row(GO), '}'), true],
	[text(OWNER, 'Build(X) {', 'local Act', row(GO), '}'), false],
	[text(OWNER, 'Build(X) {', 'global X, act', row(GO), '}'), false],
	[text(OWNER, 'Build(X) {', 'local X', row(GO), '}'), true],
	[text('Act(X := "a)") {\n\tif X {\n\t\tRun()\n\t}\n}', row(GO)), true],
	[row(GO), false]
]);
assert.equal(ahk(row('Map()', ', Map("go", (*) => Run())'), 2), true);
{
	const source = row(GO);
	const other = { src: OWNER };
	assert.equal(ahk(source, 1, 'go', [{ src: source }, other]), true, 'an owner of another file');
	assert.equal(ahk(source, 1, 'go', [{ src: source }, other, other]), false);
	assert.equal(ahk(source, 1, 'go', [{ src: source }, other, { src: 'Act := 1' }]), false);
	assert.equal(ahk(source, 1, 'go', [{ src: source }]), false);
}
assert.equal(ahk(row('Map(MenuCommand.METRICS_TOGGLE, (*) => Run())'), 1, 'metrics_toggle'), true);
for (const constant of [
	'MenuCommand.NOT_ONE',
	'Other.METRICS_TOGGLE',
	'MenuCommand[METRICS_TOGGLE]'
])
	assert.equal(ahk(row(`Map(${constant}, (*) => Run())`), 1, 'metrics_toggle'), false, constant);

// ==============================
// ======= 4/ A returned build =======
// ==============================

const RENDERER = { src: 'MenuRenderer_Build(Key) {\n\treturn Key\n}' };
const MENU = {
	s: [
		{ type: 'command', id: 'go' },
		{ type: 'command', id: 'named', caption_getter: 'name' },
		{ type: 'command', id: 'far', platforms: ['hs'] },
		{ type: 'toggle', id: 'switch' },
		{ type: 'command', id: 'twice' },
		{ type: 'label', id: 'twice' },
		{ type: 'command', id: 'here', platforms: ['ahk'] }
	]
};
const commands = 'Map("go", (*) => Run())';
const build = (table, getters = 'Map()', section = '"s"') =>
	`Own() {\n\treturn MenuRenderer_Build(${section}, 1, 2, 3, 4, ${table}, ${getters})\n}`;
const built = (
	source,
	{ owner = 'Own', key = 'go', port = 1, menu = MENU, more = [RENDERER] } = {}
) => nativeBuildCommandBinding(source, owner, 's', key, port, [{ src: source }, ...more], menu);
const BUILT = build(commands);
assert.equal(built(BUILT), true);
assert.equal(built(BUILT, { owner: 'own' }), true);
for (const [source, why] of [
	[BUILT.replace('Own()', 'Own(X)'), 'an owner with a parameter'],
	[BUILT.replace('return', 'Rows :='), 'rows it keeps'],
	[BUILT.replace('return', 'X := 1\n\treturn'), 'a statement before'],
	[BUILT.replace('\n}', '\n\tX := 1\n}'), 'a statement after'],
	[`${BUILT}\n${BUILT}`, 'two owners'],
	[`class C {\n${BUILT}\n}`, 'a method'],
	[BUILT.replace('Own()', 'Other()'), 'another owner'],
	[BUILT.replace('_Build', '_TemplateRows'), 'another renderer'],
	[build(commands, 'Map()', '"t"'), 'another section'],
	[build(commands, 'Map()', 's'), 'a section it computes']
])
	assert.equal(built(source), false, why);
assert.equal(built(`class C {\n}\n${BUILT}`), true, 'after a closed class');
for (const owner of ['', 3, null, 'Gone']) assert.equal(built(BUILT, { owner }), false);
for (const port of [0, 3]) assert.equal(built(BUILT, { port }), false);
for (const menu of [{}, null, { s: 'x' }, { s: [] }, { s: [...MENU.s, { id: 'go' }] }])
	assert.equal(built(BUILT, { menu }), false, JSON.stringify(menu));
assert.equal(built(BUILT, { more: [] }), false, 'no renderer defined');
const keyed = (key) => build(`Map("${key}", (*) => Run())`);
for (const [key, expected] of [
	['here', true],
	['far', false],
	['switch', false],
	['twice', false],
	['gone', false]
])
	assert.equal(built(keyed(key), { key }), expected, key);
const CAPTION = build('Map()', 'Map("name", (*) => Run())');
assert.equal(built(CAPTION, { key: 'name', port: 2 }), true);
assert.equal(built(CAPTION, { key: 'named', port: 2 }), false, 'a getter is found by its own name');

console.log('menu template ports: ok');
