// tools/test/test-quality-lua-facts.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Facts Of Lua
 * DESCRIPTION:
 * What the code-quality scan reads from one Lua file: its tokens with their
 * line, the length and the McCabe complexity of each function, the fields its
 * module table exports and the modules it requires. The Lua text is small and
 * every expected value is counted by hand: a string or a comment read as code
 * would invent functions, exports or clones.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { luaFacts } = require('../lib/quality/lua-facts.cjs');

/** The tokens of a text, each as « kind value line ». */
const tokens = (text) => luaFacts(text).tokens.map((t) => `${t.kind} ${t.value} ${t.line}`);

// =========================
// ======= 1/ Tokens =======
// =========================

const TOKENS = {
	'': [],
	' \t\r\n a': ['name a 2'],
	'_a1 b_2': ['name _a1 1', 'name b_2 1'],
	'0x1F 0XaBp+4 0x1p-12 12 3.25 .5 6e3 7E-10 8e+2': [
		'num 0x1F 1',
		'num 0XaBp+4 1',
		'num 0x1p-12 1',
		'num 12 1',
		'num 3.25 1',
		'op . 1',
		'num 5 1',
		'num 6e3 1',
		'num 7E-10 1',
		'num 8e+2 1'
	],
	'a==b~=c<=d>=e': [
		'name a 1',
		'op == 1',
		'name b 1',
		'op ~= 1',
		'name c 1',
		'op <= 1',
		'name d 1',
		'op >= 1',
		'name e 1'
	],
	'a..b::c//d<<e>>f': [
		'name a 1',
		'op .. 1',
		'name b 1',
		'op :: 1',
		'name c 1',
		'op // 1',
		'name d 1',
		'op << 1',
		'name e 1',
		'op >> 1',
		'name f 1'
	],
	'f(...)-1': ['name f 1', 'op ( 1', 'op ... 1', 'op ) 1', 'op - 1', 'num 1 1'],
	't[1]=2': ['name t 1', 'op [ 1', 'num 1 1', 'op ] 1', 'op = 1', 'num 2 1'],
	'0x1p4': ['num 0x1p4 1'],
	'[=x [[y]]': ['op [ 1', 'op = 1', 'name x 1', 'str STR 1'],
	']][[x]] b': ['op ] 1', 'op ] 1', 'str STR 1', 'name b 1'],
	'[=x': ['op [ 1', 'op = 1', 'name x 1'],
	'-- a comment\nb': ['name b 2'],
	'a -- to the end': ['name a 1'],
	'a --[[ two\nlines ]] b': ['name a 1', 'name b 2'],
	'--[==[ ]] ]=] \n]==] b': ['name b 2'],
	'--[ one line\nb': ['name b 2'],
	'--[[ never closed\nb': [],
	'[[ two\nlines ]] b': ['str STR 1', 'name b 2'],
	'[=[ ]] ]=] b': ['str STR 1', 'name b 1'],
	'[[ never closed\nb': ['str STR 1'],
	'"a" \'b\'': ['str "a" 1', "str 'b' 1"],
	'"a\\"b" c': ['str "a\\"b" 1', 'name c 1'],
	'"a\'b" c': ['str "a\'b" 1', 'name c 1'],
	'"a\\\\" c': ['str "a\\\\" 1', 'name c 1'],
	'"a\\\nb" c': ['str "a\\\nb" 1', 'name c 2'],
	'"open\nb': ['str "open\n 1', 'name b 2'],
	'"open': ['str "open 1'],
	'"end\\': ['str "end\\ 1'],
	é: ['op é 1']
};
for (const [text, expected] of Object.entries(TOKENS))
	assert.deepEqual(tokens(text), expected, JSON.stringify(text));
const LONG_NAME = 'n'.repeat(200);
assert.deepEqual(tokens(`${LONG_NAME} b`), [`name ${LONG_NAME} 1`, 'name b 1']);

// ============================
// ======= 2/ Functions =======
// ============================

/** The functions of a text, each as [line, lines, complexity]. */
const functions = (text) => luaFacts(text).functions.map((f) => [f.line, f.lines, f.complexity]);

const FUNCTIONS = [
	['local a = 1', []],
	['function f() end', [[1, 1, 1]]],
	['\nlocal function f()\n\treturn 1\nend\nx = 2', [[2, 3, 1]]],
	['function f() if a then b() end end\nx()', [[1, 1, 2]]],
	['function f() if a then b() elseif c then d() else e() end end', [[1, 1, 3]]],
	['function f() while a do b() end end', [[1, 1, 2]]],
	['function f() for i = 1, 2 do b() end end', [[1, 1, 2]]],
	['function f() repeat b() until c end', [[1, 1, 2]]],
	['function f() return a and b or c end', [[1, 1, 3]]],
	['function f() do b() end end', [[1, 1, 1]]],
	['function f() return not a end', [[1, 1, 1]]],
	['if a then b() end\nfunction f() end\nif c and d then e() end', [[2, 1, 1]]],
	[
		'function f()\n\tlocal g = function()\n\t\tif a then b() end\n\tend\n\tif c or d then e() end\nend',
		[
			[1, 6, 3],
			[2, 3, 2]
		]
	],
	[
		'function f()\n\trepeat\n\t\tb()\n\tuntil c\n\tdo\n\t\td()\n\tend\nend\nfunction g() end',
		[
			[1, 8, 2],
			[9, 1, 1]
		]
	],
	// A field may be named like a keyword; a string or a comment holds none.
	['function f()\n\ta["b"].end_ = t.if_\n\tx.function_ = 1\nend', [[1, 4, 1]]],
	['function f()\n\tt.end = t:if\nend', [[1, 3, 1]]],
	['function f()\n\tlocal s = "end" -- end\nend', [[1, 3, 1]]],
	['function f()\n\tlocal s = a .. "x"\n\tif a then end\nend', [[1, 4, 2]]],
	['end function f() end', [[1, 1, 1]]],
	['until x function f()\nend', [[1, 2, 1]]],
	['function f()\n\tb()', [[1, 1, 1]]]
];
for (const [text, expected] of FUNCTIONS) assert.deepEqual(functions(text), expected, text);

// ======================================
// ======= 3/ Exports and imports =======
// ======================================

const EXPORTS = {
	'local M = {}\nM.a = 1\nfunction M.b() end\nfunction M:c() end\nreturn M': ['a', 'b', 'c'],
	'local M = {}\nM.a = 1\nM.a = 2\nreturn M': ['a'],
	'local M = {}\nM.a = 1\nreturn M\n': ['a'],
	'local M = {}\nM.a = 1': [],
	'local M = {}\nM.a = 1\nreturn { M }': [],
	'local M = {}\nlocal N = {}\nN.a = 1\nM.b = 2\nreturn M': ['b'],
	'local M = {}\nfunction M.b() return N end\nM.c = 1\nreturn M': ['b', 'c'],
	'M.a == 1\nx = M.b = 1\nreturn M': [],
	'M.a = = 1\nreturn M': [],
	'if x then M.a = 1 end\nreturn M': [],
	'print(M.a)\nM.b()\nreturn M': [],
	'M["a"] = 1\nM.b, M.c = 1, 2\nreturn M': [],
	'M = 1\nM, a = 1\nM . "x" = 1\nreturn M': [],
	'local M = {}\nM.a.b = 1\nreturn M': [],
	'M.a = 1 return M': ['a'],
	'local M.a = 1\nreturn M': ['a'],
	'x = 1\ny = function M.d() end\nreturn M': ['d'],
	'"M".a = 1\nreturn M': [],
	'return M\nM.a = 1': ['a'],
	'local M = {}\nM.a = 1\nlocal x = M': [],
	'"M".a = 1\nreturn "M"': [],
	'': [],
	return: []
};
for (const [text, expected] of Object.entries(EXPORTS))
	assert.deepEqual(luaFacts(text).exports, expected, text);

const IMPORTS = {
	'local a = require("core.text")': ['core.text'],
	"local a = require 'b'": ['b'],
	'require("a")\nrequire("b")\nrequire("a")': ['a', 'b', 'a'],
	'require("")': [],
	'require(name)': [],
	require: [],
	'require(': [],
	'load("a")': [],
	'"require" "a"': [],
	'pcall(require, "a")': []
};
for (const [text, expected] of Object.entries(IMPORTS))
	assert.deepEqual(luaFacts(text).imports, expected, text);

console.log('lua facts: ok');
