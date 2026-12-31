// tools/test/mutation/tools/modules/menu-lua-parser.test.js

/**
 * ==============================================================================
 * MODULE: Lua Parsers Of The Menu Readers Tests
 * DESCRIPTION:
 * The Lua parser that menu-hotstring-language-binding.cjs and
 * menu-native-llm-parent-binding.cjs ({tools.lib}/menu) each carry: the shape it
 * gives to every statement and expression, and the error of each text it refuses.
 *
 * ROOT CAUSE ENCODED:
 * The readers prove facts about a tree, never about the text. An operator bound
 * to the wrong side, or a statement read as another one, proves a program that
 * the driver does not run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { internals } from '../lib/driver-owners.js';

const PARSERS = {
	hotstrings: internals('menu-hotstring-language-binding.cjs', ['luaTree']).luaTree,
	'artificial intelligence': internals('menu-native-llm-parent-binding.cjs', ['parseLuaProducer'])
		.parseLuaProducer
};

const all = (nodes, separator = ', ') => nodes.map(brief).join(separator);
const body = (nodes) => `{${all(nodes, '; ')}}`;
/** How a node of each type is written: one line, every operator in parentheses. */
const BRIEF = {
	id: (n) => n.name,
	string: (n) => JSON.stringify(n.value),
	number: (n) => String(n.value),
	literal: (n) => String(n.value),
	vararg: () => '...',
	unary: (n) => `(${n.op} ${brief(n.value)})`,
	binary: (n) => `(${brief(n.left)} ${n.op} ${brief(n.right)})`,
	field: (n) => `${brief(n.object)}.${n.key}`,
	index: (n) => `${brief(n.object)}[${brief(n.key)}]`,
	call: (n) => `${n.method ? 'method ' : ''}${brief(n.callee)}(${all(n.args)})`,
	table: (n) =>
		`{${n.fields.map((f) => (f.key ? `[${brief(f.key)}]=` : '') + brief(f.value)).join(', ')}}`,
	function: (n) => `function(${all(n.params)})${body(n.body)}`,
	empty: () => 'empty',
	local: (n) => `local ${all(n.names)} = ${all(n.values)}`,
	'local-function': (n) => `local ${brief(n.name)} = ${brief(n.value)}`,
	'assign-function': (n) => `${brief(n.target)} = ${brief(n.value)}`,
	if: (n) =>
		n.branches.map((b) => `${b.test ? `if ${brief(b.test)}` : 'else'} ${body(b.body)}`).join(' '),
	while: (n) => `while ${brief(n.test)} ${body(n.body)}`,
	repeat: (n) => `repeat ${body(n.body)} until ${brief(n.test)}`,
	do: (n) => `do ${body(n.body)}`,
	for: (n) => `for ${all(n.names)} ${n.numeric ? 'from' : 'in'} ${all(n.values)} ${body(n.body)}`,
	return: (n) => `return ${all(n.values)}`,
	break: () => 'break',
	goto: (n) => `goto ${brief(n.label)}`,
	label: (n) => `label ${brief(n.label)}`,
	assign: (n) => `${all(n.targets)} = ${all(n.values)}`,
	'call-statement': (n) => brief(n.call)
};
function brief(node) {
	return BRIEF[node.type](node);
}

const STATEMENTS = [
	[';', 'empty'],
	['local a, b = 1', 'local a, b = 1'],
	['local a', 'local a = '],
	['local function f(a, ...) return ... end', 'local f = function(a, ...){return ...}'],
	['function a.b:c() end', 'a.b.c = function(){}'],
	[
		'if a then b() elseif c then d() elseif e then else f() end',
		'if a {b()} if c {d()} if e {} else {f()}'
	],
	['while a do break end', 'while a {break}'],
	['repeat a() until b', 'repeat {a()} until b'],
	['do goto done end ::done::', 'do {goto done}; label done'],
	['for i = 1, 2 do end', 'for i from 1, 2 {}'],
	['for a, b in pairs(c) do end', 'for a, b in pairs(c) {}'],
	['return', 'return '],
	['return;', 'return '],
	['do return end', 'do {return }'],
	['return a, b;', 'return a, b'],
	['a.b, c[1] = 1, 2', 'a.b, c[1] = 1, 2'],
	['a:b(1)', 'method a.b(1)'],
	['a:b{1}', 'method a.b({1})'],
	['a{}', 'a({})'],
	["a'x'", 'a("x")'],
	["a.b'x'.c()", 'a.b("x").c()']
];

const EXPRESSIONS = [
	['0x1F', '31'],
	['12.5e1', '125'],
	['nil', 'null'],
	['not a == b', '((not a) == b)'],
	['-a ^ b', '(- (a ^ b))'],
	['a .. b .. c', '(a .. (b .. c))'],
	['a ^ b ^ c', '(a ^ (b ^ c))'],
	['a - b - c', '((a - b) - c)'],
	['a or b and c', '(a or (b and c))'],
	['(a or b) and c', '((a or b) and c)'],
	['a + b * c // d', '(a + ((b * c) // d))'],
	['a << 1 | b & ~c', '((a << 1) | (b & (~ c)))'],
	['a <= b', '(a <= b)'],
	['#a[1].b', '(# a[1].b)'],
	['{ 1, a = 2, ["b"] = 3; ... }', '{1, ["a"]=2, ["b"]=3, ...}'],
	['"not"', '"not"'],
	['function() end', 'function(){}']
];

const REFUSED = [
	['a = 1 1', 'Lua statement at 6'],
	['a', 'Lua statement at 0'],
	['a, b', 'Lua statement at 0'],
	['a, b()', 'Lua statement at 0'],
	['a =', 'Lua expression'],
	['a:b', 'Lua call arguments'],
	['a:b = 1', 'Lua call arguments'],
	['local end', 'Lua identifier'],
	["local 'a'", 'Lua identifier'],
	['a = then', 'Lua identifier'],
	['a(1', 'Lua expected ) at 3'],
	['if a do', 'Lua expected then at 5'],
	['for a do', 'Lua expected in at 6'],
	['goto', 'Lua expected undefined at 4'],
	['::a:', 'Lua expected :: at 3'],
	['repeat a()', 'Lua expected until at 10'],
	['a = { 1', 'Lua expected } at 7'],
	['end', 'Lua identifier']
];

for (const [name, parse] of Object.entries(PARSERS)) {
	test(`the ${name} parser gives every statement its own shape`, () => {
		for (const [source, shape] of STATEMENTS)
			assert.equal(all(parse(source).body, '; '), shape, source);
	});

	test(`the ${name} parser binds every operator to its side`, () => {
		for (const [source, shape] of EXPRESSIONS)
			assert.equal(all(parse(`return ${source}`).body), `return ${shape}`, source);
	});

	test(`the ${name} parser says why it refuses a text`, () => {
		for (const [source, message] of REFUSED)
			assert.throws(() => parse(source), { message }, source);
	});
}
