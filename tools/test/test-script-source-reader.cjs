// tools/test/test-script-source-reader.cjs

/**
 * ==============================================================================
 * MODULE: Script Source Reader
 * DESCRIPTION:
 * How the menu guards read a Lua or AutoHotkey file: its tokens, the text with
 * its comments blanked, the blocks of a Lua token list and the memory kept
 * between two readings. A comment read as code, or a string that swallows the
 * statement after it, makes every guard built on this reader answer for a
 * program that is not the driver's.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	deepFreeze,
	luaBlocks,
	memoizeBySource,
	stripComments,
	scriptTokens
} = require('../lib/drivers/script-source.cjs');

/** The code tokens of a text, each as [kind initial, value, start, end]. */
const read = (source, extension) =>
	scriptTokens(source, extension).map(({ kind, value, start, end }) => [
		kind.slice(0, 2),
		value,
		start,
		end
	]);

// ================================
// ======= 1/ Lua and shared =======
// ================================

const LUA = {
	'': [],
	' \t\n': [],
	'a_1 := 23': [
		['id', 'a_1', 0, 3],
		['sy', ':=', 4, 6],
		['sy', '2', 7, 8],
		['sy', '3', 8, 9]
	],
	// A text that never ends still reads its escape on the last character.
	'"a\\"': [['st', 'a"', 0, 4]],
	'a:b': [
		['id', 'a', 0, 1],
		['sy', ':', 1, 2],
		['id', 'b', 2, 3]
	],
	'a -- "b"\nc': [
		['id', 'a', 0, 1],
		['id', 'c', 9, 10]
	],
	'a --[[ b\n]] c': [
		['id', 'a', 0, 1],
		['id', 'c', 12, 13]
	],
	'a --[==[ ]] ]=] ]==] c': [
		['id', 'a', 0, 1],
		['id', 'c', 21, 22]
	],
	'--[[]]c': [['id', 'c', 6, 7]],
	'--[==[ ]==x ]==]c': [['id', 'c', 16, 17]],
	']]--[[x]]c': [
		['sy', ']', 0, 1],
		['sy', ']', 1, 2],
		['id', 'c', 9, 10]
	],
	']][[x]]c': [
		['sy', ']', 0, 1],
		['sy', ']', 1, 2],
		['st', 'x', 2, 7],
		['id', 'c', 7, 8]
	],
	'[=[ ]=x ]=]c': [
		['st', ' ]=x ', 0, 11],
		['id', 'c', 11, 12]
	],
	'a --[[ open': [['id', 'a', 0, 1]],
	'a -- last': [['id', 'a', 0, 1]],
	'a - -b': [
		['id', 'a', 0, 1],
		['sy', '-', 2, 3],
		['sy', '-', 4, 5],
		['id', 'b', 5, 6]
	],
	'[[ a "\n--]] b': [
		['st', ' a "\n--', 0, 11],
		['id', 'b', 12, 13]
	],
	'[=[ ]] ]=]b': [
		['st', ' ]] ', 0, 10],
		['id', 'b', 10, 11]
	],
	'[[]]b': [
		['st', '', 0, 4],
		['id', 'b', 4, 5]
	],
	't[1]': [
		['id', 't', 0, 1],
		['sy', '[', 1, 2],
		['sy', '1', 2, 3],
		['sy', ']', 3, 4]
	],
	'"a--b" c': [
		['st', 'a--b', 0, 6],
		['id', 'c', 7, 8]
	],
	'"a\\"b" \'c\'': [
		['st', 'a"b', 0, 6],
		['st', 'c', 7, 10]
	],
	'"a`"b': [
		['st', 'a`', 0, 4],
		['id', 'b', 4, 5]
	],
	'"it\'s"': [['st', "it's", 0, 6]],
	'"open': [['st', 'open', 0, 5]],
	'"end\\': [['st', 'end\\', 0, 5]],
	'a ; b': [
		['id', 'a', 0, 1],
		['sy', ';', 2, 3],
		['id', 'b', 4, 5]
	],
	'/* a': [
		['sy', '/', 0, 1],
		['sy', '*', 1, 2],
		['id', 'a', 3, 4]
	],
	'#Include': [
		['sy', '#', 0, 1],
		['id', 'Include', 1, 8]
	]
};
for (const [source, expected] of Object.entries(LUA))
	assert.deepEqual(read(source, '.lua'), expected, `Lua ${JSON.stringify(source)}`);

assert.deepEqual(
	scriptTokens('a [[ open "b', '.lua').map(({ kind, end }) => [kind, end]),
	[
		['identifier', 1],
		['string', 12]
	],
	'a long string never closed takes the rest of the file'
);

// ==============================
// ======= 2/ AutoHotkey =======
// ==============================

const AHK = {
	'a := "b;c" ; "d': [
		['id', 'a', 0, 1],
		['sy', ':=', 2, 4],
		['st', 'b;c', 5, 10]
	],
	'; a\nb': [['id', 'b', 4, 5]],
	'a;b': [
		['id', 'a', 0, 1],
		['sy', ';', 1, 2],
		['id', 'b', 2, 3]
	],
	'a ;b\nc': [
		['id', 'a', 0, 1],
		['id', 'c', 5, 6]
	],
	'a /* ; b\n*/ c': [
		['id', 'a', 0, 1],
		['id', 'c', 12, 13]
	],
	'/**/c': [['id', 'c', 4, 5]],
	'/*/ */c': [['id', 'c', 6, 7]],
	'a /* open': [['id', 'a', 0, 1]],
	'"a`"b" c': [
		['st', 'a"b', 0, 6],
		['id', 'c', 7, 8]
	],
	'"a\\" b': [
		['st', 'a\\', 0, 4],
		['id', 'b', 5, 6]
	],
	'a -- b': [
		['id', 'a', 0, 1],
		['sy', '-', 2, 3],
		['sy', '-', 3, 4],
		['id', 'b', 5, 6]
	],
	'[[a]]': [
		['sy', '[', 0, 1],
		['sy', '[', 1, 2],
		['id', 'a', 2, 3],
		['sy', ']', 3, 4],
		['sy', ']', 4, 5]
	],
	"#Include it's.ahk\na": [
		['in', "it's.ahk", 0, 17],
		['id', 'a', 18, 19]
	],
	"  #includeagain  b'c.ahk ; d\r\ne": [
		['in', "b'c.ahk", 2, 25],
		['id', 'e', 30, 31]
	],
	'#Include a;b.ahk\rc': [
		['in', 'a;b.ahk', 0, 16],
		['id', 'c', 17, 18]
	],
	'#Include a; b\nc': [
		['in', 'a; b', 0, 13],
		['id', 'c', 14, 15]
	],
	'#Include a `; b\nc': [
		['in', 'a `; b', 0, 15],
		['id', 'c', 16, 17]
	],
	'#Include a`\nb': [
		['in', 'a`', 0, 11],
		['id', 'b', 12, 13]
	],
	'#Include a`\r\nb': [
		['in', 'a`', 0, 11],
		['id', 'b', 13, 14]
	],
	'#Include a`': [['in', 'a`', 0, 11]],
	'#Include': [['in', '', 0, 8]],
	'#IncludeX a': [
		['sy', '#', 0, 1],
		['id', 'IncludeX', 1, 9],
		['id', 'a', 10, 11]
	],
	'a #Include b': [
		['id', 'a', 0, 1],
		['sy', '#', 2, 3],
		['id', 'Include', 3, 10],
		['id', 'b', 11, 12]
	],
	'a\r#Include b': [
		['id', 'a', 0, 1],
		['in', 'b', 2, 12]
	],
	'#Include a\n#Include b': [
		['in', 'a', 0, 10],
		['in', 'b', 11, 21]
	]
};
for (const [source, expected] of Object.entries(AHK))
	assert.deepEqual(read(source, '.ahk'), expected, `AHK ${JSON.stringify(source)}`);

// ==================================
// ======= 3/ Blanked comments =======
// ==================================

const BLANKED = [
	['.lua', 'a -- b\nc --[[ d\ne ]] f', 'a     \nc       \n     f'],
	['.lua', 'a "-- b" c', 'a "-- b" c'],
	['.lua', 'a -- "\nb "c" -- d', 'a     \nb "c"     '],
	['.ahk', 'a ; b\n/* c\nd */ e', 'a    \n    \n     e'],
	['.ahk', 'a -- b', 'a -- b'],
	['.lua', 'a ; b', 'a ; b']
];
for (const [extension, source, expected] of BLANKED) {
	assert.equal(stripComments(source, extension), expected, JSON.stringify(source));
	assert.equal(expected.length, source.length, 'every offset keeps its place');
}

// ==============================
// ======= 4/ Shared reads =======
// ==============================

const shared = scriptTokens('a b', '.lua');
assert.equal(scriptTokens('a b', '.lua'), shared, 'one text is read once');
assert.notEqual(scriptTokens('a b', '.ahk'), shared, 'each language has its own reading');
assert.ok(Object.isFrozen(shared) && shared.every(Object.isFrozen));

{
	const computed = [];
	const remember = memoizeBySource((source) => {
		computed.push(source);
		return { source };
	}, 4);
	const first = remember('aa');
	assert.deepEqual(first, { source: 'aa' });
	assert.equal(remember('aa'), first);
	remember('bb');
	assert.equal(remember('aa'), first, 'four characters fit a bound of four');
	assert.deepEqual(computed, ['aa', 'bb']);
	remember('c');
	remember('aa');
	assert.deepEqual(computed, ['aa', 'bb', 'c'], 'the text read again last stays');
	remember('bb');
	assert.deepEqual(computed, ['aa', 'bb', 'c', 'bb'], 'the least recently read text left');
	remember('too long');
	remember('too long');
	assert.deepEqual(computed.slice(4), ['too long'], 'a text over the bound is still kept alone');
	remember('d');
	remember('d');
	assert.deepEqual(computed.slice(5), ['d']);
	remember('too long');
	assert.deepEqual(computed.slice(6), ['too long']);
}
{
	let calls = 0;
	const remember = memoizeBySource((source) => ({ size: source.length, call: ++calls }));
	const megabyte = 1024 * 1024;
	const texts = Array.from({ length: 8 }, (_, index) => String(index).repeat(megabyte));
	for (const text of texts) remember(text);
	assert.equal(remember(texts[0]).call, 1, 'eight million characters are remembered');
	remember('x');
	assert.equal(remember(texts[1]).call, 10, 'one character more is not');
}

const tree = deepFreeze({ a: [{ b: 1 }], c: null, d: 'e' });
assert.ok([tree, tree.a, tree.a[0]].every(Object.isFrozen));
assert.equal(deepFreeze(3), 3);
assert.equal(deepFreeze(null), null);
const cycle = { name: 'a' };
cycle.self = cycle;
assert.equal(deepFreeze(cycle), cycle, 'a tree that holds itself ends');

// ==============================
// ======= 5/ Lua blocks =======
// ==============================

/** The blocks of a text: [scopes, functions, closes], or null. */
const blocks = (source) => {
	const found = luaBlocks(scriptTokens(source, '.lua'));
	return found && [found.scopes.join(''), found.functions.join(''), [...found.closes]];
};
const BLOCKS = {
	'': ['', '', []],
	'a = b': ['000', '000', []],
	'function f ( ) return end': ['011111', '011111', [[0, 5]]],
	'function f end b': ['0110', '0110', [[0, 2]]],
	'if a then do b end end': [
		'0111221',
		'0000000',
		[
			[3, 5],
			[0, 6]
		]
	],
	': end': ['00', '00', []],
	': : end': ['000', '000', []],
	'a : : end': ['0000', '0000', []],
	': a : : end': ['00000', '00000', []],
	'if a then b end c': ['011110', '000000', [[0, 4]]],
	'for a in b do c end d': ['01111110', '00000000', [[0, 6]]],
	'while a do do b end end': [
		'0111221',
		'0000000',
		[
			[3, 5],
			[0, 6]
		]
	],
	'while a do end do end': [
		'011101',
		'000000',
		[
			[0, 3],
			[4, 5]
		]
	],
	'repeat a until b': ['0110', '0000', [[0, 2]]],
	'repeat if a then end until b': [
		'0122210',
		'0000000',
		[
			[1, 4],
			[0, 5]
		]
	],
	't . end = 1': ['00000', '00000', []],
	't : repeat ( )': ['00000', '00000', []],
	'a . function b': ['0000', '0000', []],
	'while a do :: continue :: end b': ['0111111110', '0000000000', [[0, 8]]],
	'"end" "if"': ['00', '00', []]
};
for (const [source, expected] of Object.entries(BLOCKS))
	assert.deepEqual(blocks(source), expected, source);
for (const source of [
	'end',
	'until a',
	'if a then',
	'repeat a end',
	'if a then until b',
	'function f ( ) end end',
	'do repeat end until a',
	// Only a complete label is followed by code: these leave `end` a member name.
	'while a do : : c : end',
	'while a do x : c :: end',
	'while a do : x c :: end',
	'while a do :: "c" :: end',
	'while a do :: c . : end',
	'while a do :: c : . end'
])
	assert.equal(blocks(source), null, source);

console.log('script source: ok');
