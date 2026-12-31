// tools/test/lib/shared-lua-rules.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, What It Refuses And Writes
 * DESCRIPTION:
 * Holds the translator of the small Lua (lib/shared-lua) to its promise: what
 * AutoHotkey or Java would do differently is refused with its line, and what is
 * accepted is written as expected. That the three answer the same is proven by
 * the stories of learned_vectors.json. Run by test-dictionaries.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { writeAutoHotkey } = require('../../lib/shared-lua/autohotkey.cjs');
const { check } = require('../../lib/shared-lua/checker.cjs');
const { writeJava } = require('../../lib/shared-lua/java.cjs');
const { parse, signatures } = require('../../lib/shared-lua/parser.cjs');

const HOST = signatures(
	[
		'--- @param list list<T>',
		'--- @param item T',
		'function M.add(list, item)',
		'',
		'--- @param text string',
		'--- @return integer',
		'function M.length(text)'
	].join('\n')
);

/**
 * A module of one function.
 * @param {string} body Its lines.
 * @param {string} [notes] Its annotations.
 * @param {string} [params] Its parameters.
 * @returns {object} The checked module.
 */
function moduleOf(body, notes = '', params = '') {
	const source = `--- @class Pair
--- @field left string
--- @field size integer

${notes}
function M.run(${params})
${body}
end

return M`;
	return check(parse(source), HOST);
}

const REFUSED = [
	['for _, x in pairs(y) do end', /only ipairs\(\)/],
	['for i, x in ipairs(y) do end', /written « _ »/],
	['local x = {}', /names its type/],
	['local x = { left = "a" } --- @type Pair', /exactly the fields left, size/],
	['local x = missing', /« missing » is unknown/],
	['if 1 then return end', /boolean is expected, not integer/],
	['local x = "a" + 1', /integer is expected, not string/],
	['local x = 1 .. "a"', /string is expected, not integer/],
	['print("a")', /print\(\) is unknown/],
	['Host.gone()', /Host\.gone\(\) is unknown/],
	['Host.length()', /takes 1 values/],
	['return 1', /is not its @return/],
	['local list = {} --- @type list<string>\nHost.add(list, 1)', /string is expected, not integer/],
	['local x = 1\nlocal x = 2', /already a name/],
	['local x = 1 // 2', /not in the subset/],
	['local map = {} --- @type map<string, Pair>\nlocal n = map["a"].size', /may be nil/],
	['while true do', /not closed/],
	['local x = { left = nil, size = 1 } --- @type Pair', /nil is only compared/],
	['local x = { left = "a" } --- @type list<string>', /a map begins empty/],
	['local x = "a"\nlocal y = x.left', /string has no field/],
	['local x = {} --- @type list<Pair?>\nlocal y = x.left', /list<Pair\?> has no field/],
	['local x = {} --- @type map<string, Pair>\nlocal y = x.left', /map<string, Pair> has no field/],
	['local x = {} --- @type Gone', /Gone has no field/],
	['local x = { left = "a", size = 1 } --- @type Pair\nlocal y = x.top', /Pair has no field top/],
	['local x = {} --- @type list<string>\nlocal y = x["a"]', /only a map is read/],
	['local x = {} --- @type map<string, string>\nlocal y = x["a"]', /holds records, lists or maps/],
	['local x = #"a"', /# counts the items of a list/],
	['local x = 1 == nil', /compared with nil/],
	['local x = {} --- @type list<string>\nif x == 1 then return end', /compared with nil/],
	['local x = 1 --- @type string', /@type differs from its value/],
	['for _, x in ipairs("a") do end', /walks a list/],
	['local map = {} --- @type map<string, Pair>\nlocal x = map["a"]\nx = 1', /its type changes/],
	['local x = 1 --- @type number', /« number » is no type of the subset/],
	['local x 1', /« = » is expected, not « 1 »/],
	['local 1 = x', /a name is expected, not « 1 »/],
	['local x = then', /a value is expected, not « then »/],
	['1', /a statement is expected/]
];

/** Whole modules that are refused. */
const MODULES_REFUSED = [
	['local LIMIT = {}', /line 1: a constant is a number or a text/],
	['local LIMIT = true', /line 1: a constant is a number or a text/],
	['function N.run()\nend', /a function is local or belongs to M/],
	['--- @param a string\nfunction M.run(b)\nend', /line 2: run: its @param lines do not name/],
	['local function run(a)\nend', /line 1: run: its @param lines do not name/],
	['break', /a declaration is expected/]
];

/** Checks how a choice of several arms and a group are written, and a word of Java refused. */
function checkBranches() {
	const module = moduleOf(
		`	if (size + 1) * 2 > 4 then
		return 1
	elseif size == 0 then
		return 2
	else
		return 3
	end`,
		'--- @param size integer\n--- @return integer',
		'size'
	);
	const java = writeJava(module, { name: 'Core', host: 'Host' });
	const arms = (first, second) => [first, '1', second, '2', '} else {', '3', '}'];
	const lines = (text, from) =>
		text
			.split('\n')
			.map((line) => line.trim().replace(/^return (\d);?$/, '$1'))
			.slice(from)
			.slice(0, 7);
	const start = (text) => text.split('\n').findIndex((line) => line.trim().startsWith('if '));
	assert.deepEqual(
		lines(java, start(java)),
		arms('if ((size + 1) * 2 > 4) {', '} else if (size == 0) {')
	);
	const ahk = writeAutoHotkey(module, { prefix: 'Core', host: 'Host' });
	assert.deepEqual(
		lines(ahk, start(ahk)),
		arms('if (Size + 1) * 2 > 4 {', '} else if Size == 0 {')
	);
	assert.throws(() => writeJava(moduleOf('local new = 1'), { name: 'Core', host: 'Host' }), {
		message: '« new » is a word of Java'
	});
}

/** Checks what is refused and what is written. */
function checkSharedLua() {
	for (const [body, reason] of REFUSED) assert.throws(() => moduleOf(body), reason, body);

	for (const [source, reason] of MODULES_REFUSED)
		assert.throws(() => parse(`${source}\nreturn M`), reason, source);
	checkBranches();

	const module = moduleOf(
		`	local pair = known[key]
	if pair == nil or pair.left ~= "a\\t\\"" then
		known[key] = { size = 1, left = key }
		return 0
	end
	known[key] = nil
	for at = 2, pair.size do Host.length(key) end
	return pair.size`,
		'--- @param known map<string, Pair>\n--- @param key string\n--- @return integer',
		'known, key'
	);
	const java = writeJava(module, { name: 'Core', host: 'Host' });
	for (const line of [
		'public static int run(Map<String, Pair> known, String key) {',
		'if (pair == null || !pair.left.equals("a\\t\\"")) {',
		'known.put(key, new Pair(key, 1));',
		'known.remove(key);',
		'for (int at = 2; at <= atLast; at++) {'
	])
		assert.ok(java.includes(line), `Java: ${line}\n${java}`);
	assert.ok(!java.includes('->'), 'the Android build takes no lambda');

	const reserved = moduleOf('local map = 1');
	assert.throws(
		() => writeAutoHotkey(reserved, { prefix: 'Core', host: 'Host' }),
		/word of AutoHotkey/
	);
	const ahk = writeAutoHotkey(module, { prefix: 'Core', host: 'Host' });
	for (const line of [
		'if !IsObject(Pair) || Pair.Left !== "a`t`"" {',
		'Known[Key] := { Size: 1, Left: Key }',
		'Known.Delete(Key)',
		'loop Pair.Size - At {'
	])
		assert.ok(ahk.includes(line), `AutoHotkey: ${line}\n${ahk}`);
}

module.exports = { checkSharedLua };
