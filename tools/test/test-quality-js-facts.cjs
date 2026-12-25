// tools/test/test-quality-js-facts.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Facts Of JavaScript
 * DESCRIPTION:
 * What the code-quality scan reads from one JavaScript or TypeScript file:
 * the length and the McCabe complexity of each function, the names it exports,
 * the relative modules it imports and its tokens. Every expected value is
 * counted by hand on a small program, so a branch the reader stops counting or
 * an export form it stops seeing fails here instead of lowering the ratchet.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { jsFacts } = require('../lib/quality/js-facts.cjs');

/** The functions of a program, each as [line, lines, complexity]. */
const functions = (text, rel = 'x.js') =>
	jsFacts(rel, text).functions.map((f) => [f.line, f.lines, f.complexity]);

// ===================================
// ======= 1/ Function lengths =======
// ===================================

assert.deepEqual(functions('const a = 1;'), []);
const FORMS = {
	declaration: 'x;\nfunction f() {\n\treturn 1;\n}',
	expression: 'x;\nconst f = function () {\n\treturn 1;\n};',
	arrow: 'x;\nconst f = () => {\n\treturn 1;\n};',
	'object method': 'x;\nconst o = { f() {\n\treturn 1;\n} };',
	'class method': 'x;\nclass A { f() {\n\treturn 1;\n} }',
	'private method': 'x;\nclass A { #f() {\n\treturn 1;\n} }'
};
for (const [form, text] of Object.entries(FORMS))
	assert.deepEqual(functions(text), [[2, 3, 1]], `${form}: starts on line 2 and spans 3 lines`);
assert.deepEqual(
	functions('function f() {}'),
	[[1, 1, 1]],
	'a function on one line has one line, not zero'
);

// A wrapper that only gives a script its scope has no length of its own.
const WRAPPED = {
	'called function': '(function () {\n\tx;\n})();',
	'called arrow': '(() => {\n\tx;\n})();',
	'negated call': '!function () {\n\tx;\n}();',
	'void call': 'void function () {\n\tx;\n}();',
	'call with this': '(function () {\n\tx;\n}).call(this);',
	'stored result': 'const A = (function () {\n\tx;\n})();',
	'assigned result': 'window.A = (function () {\n\tx;\n})();',
	'exported constant': 'export const A = (function () {\n\tx;\n})();',
	'second declarator': 'let a, B = (function () {\n\tx;\n})();'
};
for (const [form, text] of Object.entries(WRAPPED))
	assert.deepEqual(functions(text), [[1, 0, 1]], `${form}: a module wrapper is not measured`);
const NOT_WRAPPED = {
	'a function only defined': '(function () {\n\tx;\n});',
	'an asynchronous call': '(async function () {\n\tx;\n})();',
	'a generator call': '(function* () {\n\tx;\n})();',
	'a function given to a call': 'run(function () {\n\tx;\n});',
	'a call inside a block': '{ (function () {\n\tx;\n})(); }',
	'a declared function': 'export default function f() {\n\tx;\n}',
	'an exported class': 'export default class { f() {\n\tx;\n} }'
};
for (const [form, text] of Object.entries(NOT_WRAPPED))
	assert.deepEqual(functions(text), [[1, 3, 1]], `${form} keeps its length`);
assert.deepEqual(functions('export { a };\nconst a = () => 1;'), [[2, 1, 1]]);
assert.deepEqual(functions('let a;\nexport default a;'), []);

// ==============================
// ======= 2/ Complexity =======
// ==============================

const BRANCHES = {
	'if (a) b;': 2,
	'if (a) b; else c;': 2,
	'if (a) b; else if (c) d;': 3,
	'return a ? b : c;': 2,
	'for (;;) b;': 2,
	'for (const k in a) b;': 2,
	'for (const k of a) b;': 2,
	'while (a) b;': 2,
	'do b; while (a);': 2,
	'try { a; } catch { b; }': 2,
	'try { a; } finally { b; }': 1,
	'return a && b;': 2,
	'return a || b;': 2,
	'return a ?? b;': 2,
	'return a && b || c;': 3,
	'return a + b;': 1,
	'switch (a) { case 1: b; case 2: c; default: d; }': 3,
	'switch (a) { default: d; }': 1
};
for (const [body, expected] of Object.entries(BRANCHES))
	assert.deepEqual(functions(`function f() { ${body} }`), [[1, 1, expected]], body);
assert.deepEqual(
	functions('if (a) b;\nfunction f() { if (a) b; const g = () => a && b && c; if (d) e; }'),
	[
		[2, 1, 3],
		[2, 1, 3]
	],
	'a branch counts for the innermost function, and none counts outside one'
);

// =====================================
// ======= 3/ Exports and imports =======
// =====================================

const EXPORTS = {
	'export const a = 1, b = 2;': ['a', 'b'],
	'export function f() {}': ['f'],
	'export class K {}': ['K'],
	'const a = 1;\nexport { a, a as b };': ['a', 'b'],
	"export { a } from './x.js';": [],
	'export const { a } = b;': [],
	'module.exports = { a, b: 1, "c-d": 2, ...e };': ['a', 'b', 'c-d'],
	'module.exports = f;': [],
	'module.exports.a = 1;': ['a'],
	'exports.$b_1 = 1;': ['$b_1'],
	'exports.a = 1;\nexports.a = 2;': ['a'],
	'other.exports.a = 1;': [],
	'my.module.exports.a = 1;': [],
	'module.exports.a.b = 1;': [],
	"module['exports'].a = 1;": [],
	'module[exports] = { a };': [],
	'f().exports = { a };': [],
	'f().a = 1;': [],
	'exports = 1;': [],
	'this.a = { b };': [],
	'other = { b };': [],
	'[a] = b;': [],
	'class A { #x; f() { exports.#x = 1; } }': [],
	'const a = 1;\nexport { a as "b c" };': []
};
for (const [text, expected] of Object.entries(EXPORTS))
	assert.deepEqual(jsFacts('x.js', text).exports, expected, text);

const IMPORTS = {
	"import a from './a.js';": ['./a.js'],
	"import '../b.js';": ['../b.js'],
	"import a from 'node:fs';": [],
	"export * from './c.js';": ['./c.js'],
	"export { a } from './d.js';": ['./d.js'],
	"const a = require('./e.cjs');": ['./e.cjs'],
	"function f() { return import('./f.js'); }": ['./f.js'],
	"require('left');": [],
	"other('./g.js');": [],
	"a.require('./g.js');": [],
	'require(name);': [],
	'require();': [],
	'require(4);': [],
	"require('./a.js');\nrequire('./b.js');\nrequire('./c.js');\nrequire('./a.js');": [
		'./a.js',
		'./b.js',
		'./c.js',
		'./a.js'
	]
};
for (const [text, expected] of Object.entries(IMPORTS))
	assert.deepEqual(jsFacts('x.js', text).imports, expected, text);

// ===================================
// ======= 4/ Tokens and dialects =======
// ===================================

assert.deepEqual(
	jsFacts('x.js', '// note\nlet a = /* in */ 12;\nf("s");').tokens.map((t) => [t.value, t.line]),
	[
		['let', 2],
		['a', 2],
		['=', 2],
		['12', 2],
		[';', 2],
		['f', 3],
		['(', 3],
		['s', 3],
		[')', 3],
		[';', 3],
		['eof', 3]
	],
	'comments are no token, and a token without a value has its kind as its value'
);

const TYPED = 'const a = <T,>(b: T): T => b as T;\ninterface I { c: number }';
for (const rel of ['a.ts', 'a.mts', 'a.cts'])
	assert.deepEqual(functions(TYPED, rel), [[1, 1, 1]], `${rel} is TypeScript`);
for (const rel of ['a.js', 'a.ts.js', 'a.xts'])
	assert.throws(() => jsFacts(rel, TYPED), new RegExp(`^Error: ${rel}: does not parse: \\S`));
assert.deepEqual(functions('const a = () => <b>{c}</b>;'), [[1, 1, 1]], 'a .js file may hold JSX');
assert.equal(
	jsFacts('x.js', 'with (a) { b; }\nvar let = 010;').functions.length,
	0,
	'what only a classic script allows is read as a script'
);
assert.deepEqual(
	jsFacts('x.js', 'a<!--b;').tokens.map((t) => t.value),
	['a', '<', '!', '--', 'b', ';', 'eof'],
	'a text both dialects take is read as a module'
);
assert.deepEqual(jsFacts('x.ts', "export declare module 'm' {}").exports, []);
assert.deepEqual(functions('const [, a] = [, () => 1];'), [[1, 1, 1]], 'an array may have a hole');
assert.deepEqual(
	functions('return () => 1;'),
	[[1, 1, 1]],
	'a CommonJS module may return at its top level'
);
assert.deepEqual(jsFacts('x.js', "if (a) {\n\timport b from './b.js';\n}").imports, ['./b.js']);
assert.deepEqual(
	functions('with (a) b;\nawait c(() => 1);'),
	[[2, 1, 1]],
	'a script may wait at its top level'
);

console.log('js facts: ok');
