// tools/test/test-site-js-api-reader.cjs

/**
 * ==============================================================================
 * MODULE: Reader Of A JavaScript Public API
 * DESCRIPTION:
 * What the site documents of a JavaScript or TypeScript entry: the parts of a
 * doc comment, the names each export style gives, the signature of each kind
 * of declaration and the re-exports followed to the file that declares them.
 * The API pages are generated, so a name the reader drops would vanish from the
 * site without a drift.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { parseJsDoc, exportsOf, jsApi } = require('../lib/site/site-js-api.cjs');

const text = (...lines) => lines.join('\n');

// ==============================
// ======= 1/ Doc comments =======
// ==============================

const parsed = (extra) => ({
	description: '',
	params: [],
	returns: null,
	throws: [],
	deprecated: false,
	type: null,
	...extra
});
const param = (name, type, optional, description) => ({ name, type, optional, description });
const COMMENTS = [
	['', {}],
	[
		text('', ' * One.  ', ' *', ' *   Two.', ' * a@b.c', ' '),
		{ description: 'One.\n\n  Two.\na@b.c' }
	],
	[' One line. ', { description: 'One line.' }],
	[' @param {number} a The a.', { params: [param('a', 'number', false, 'The a.')] }],
	['* @param a', { params: [param('a', null, false, '')] }],
	['* @param {a} $b.c_1 - D - e.', { params: [param('$b.c_1', 'a', false, 'D - e.')] }],
	['* @param {a} [b] C.', { params: [param('b', 'a', true, 'C.')] }],
	['* @param {a} [b = 3 + 4] C.', { params: [param('b', 'a', true, 'C.')] }],
	['* @param {{a: {b: c}}} d E {f}.', { params: [param('d', '{a: {b: c}}', false, 'E {f}.')] }],
	['* @param { a |  b } c', { params: [param('c', 'a | b', false, '')] }],
	[
		text('* @param {{', '*   a: b', '* }} c The', '*   c.', '* @returns D', '* e'),
		{
			params: [param('c', '{ a: b }', false, 'The c.')],
			returns: { type: null, description: 'D e' }
		}
	],
	['* @returns {a} B.', { returns: { type: 'a', description: 'B.' } }],
	['* @return {a}', { returns: { type: 'a', description: '' } }],
	['* @returns {a B.', { returns: { type: null, description: '{a B.' } }],
	['* @returns a {b}', { returns: { type: null, description: 'a {b}' } }],
	[text('* @throws {Error} On a.', '* @throws {B}', '* @throws'), { throws: ['On a.', 'B', ''] }],
	['* @deprecated Use b.', { deprecated: true }],
	['* @type {a}', { type: 'a' }],
	['* @type a', { type: null }],
	['* @param   {a}   b   -   C   d.  ', { params: [param('b', 'a', false, 'C d.')] }],
	['* @param {a}b-C', { params: [param('b', 'a', false, 'C')] }],
	['* @param {a} [ b = c ] D', { params: [param('b', 'a', true, 'D')] }],
	['* @type{a}', { type: 'a' }],
	['* @returns', { returns: { type: null, description: '' } }],
	[text('* A.', '* @example', '* f();', '* @see b'), { description: 'A.' }]
];
for (const [block, expected] of COMMENTS)
	assert.deepEqual(parseJsDoc(block, 'here'), parsed(expected), JSON.stringify(block));
for (const tag of [
	...['typedef', 'property', 'template', 'example', 'see', 'private', 'internal', 'override'],
	...['callback', 'default', 'const', 'readonly', 'yields', 'async', 'this', 'link', 'satisfies'],
	...['description', 'module', 'file']
])
	assert.deepEqual(parseJsDoc(`* @${tag} {a} b`, 'here'), parsed({}), `@${tag} adds nothing`);
assert.throws(() => parseJsDoc('* @param {a}', 'here'), { message: 'here: @param without a name' });
assert.throws(() => parseJsDoc('* @param {a} - b', 'here'), /@param without a name/);
assert.throws(() => parseJsDoc('* @nope', 'here'), { message: 'here: unknown JSDoc tag @nope' });

// ==============================
// ======= 2/ Export styles =======
// ==============================

/** The exports of a text: its style, each name, and what it re-exports whole. */
const read = (source) => {
	const { style, names, reexportAll } = exportsOf(source, 'x.js');
	return [
		style,
		names.map(({ name, local, type, from }) =>
			[name, local === name ? '' : `=${local}`, type ? ' type' : '', from ? ` < ${from}` : ''].join(
				''
			)
		),
		reexportAll
	];
};
const EXPORTS = [
	['export * from \'./a.js\';\nexport *  from "b";', 'esm', [], ['./a.js', 'b']],
	['export { a, b as c, type D, type E as F };', 'esm', ['a', 'c=b', 'D type', 'F=E type']],
	['export type { A, B };', 'esm', ['A type', 'B type']],
	["export { a } from './a.js';\nexport { b };", 'esm', ['a < ./a.js', 'b']],
	["export {\n\ta, // the a\n\t/* no */\n\tb\n}\n\tfrom 'x';", 'esm', ['a < x', 'b < x']],
	['export {};', 'esm', []],
	['export function a() {}\nexport async function b() {}', 'esm', ['a', 'b']],
	['export function* a() {}\nexport class B {}', 'esm', ['a', 'B']],
	['export const a = 1;\nexport let b;\nexport var $c;', 'esm', ['a', 'b', '$c']],
	['export type A = b;\nexport interface B {}', 'esm', ['A type', 'B type']],
	['export declare function a(): b;\nexport default function c() {}', 'esm', ['a', 'c']],
	['export { z };\nexport const a = 1;', 'esm', ['z', 'a']],
	[
		'module.exports = { a, b: c, d() {}, async e() {}, f: () => 1, ...g };',
		'commonjs',
		['a', 'b=c', 'd', 'e', 'f']
	],
	[
		'module.exports = Object.freeze({\n\ta: { b, c },\n\td: f(g, h),\n\ti: [j, k],\n\tl\n});',
		'commonjs',
		['a', 'd', 'i', 'l']
	],
	['module.exports = { "a-b": 1, [c]: 2, 3: d };', 'commonjs', ['3=d']],
	['exports.a = 1;\nmodule.exports.b = 2;\nmodule.exports.a.c = 3;', 'commonjs', ['a', 'b']],
	['module.exports = {};', 'commonjs', []],
	['export const a = 1;\nexports.b = 2;', 'commonjs', ['a', 'b']],
	['/*\nexport const no = 1;\n*/\nexport const a = 1;', 'esm', ['a']],
	[
		'var LIB = (function () {\n\treturn { no };\n\treturn { a, b: c };\n})();',
		'global LIB',
		['a', 'b=c']
	]
];
for (const [source, style, names, whole = []] of EXPORTS)
	assert.deepEqual(read(source), [style, names, whole], source);
for (const source of [
	'const a = 1;',
	'  export const a = 1;',
	' module.exports = { a };',
	'x.exports.a = 1;',
	'var lib = (function () {\n\treturn { a };\n})();'
])
	assert.throws(() => exportsOf(source, 'x.js'), { message: 'x.js: no export the reader knows' });
assert.throws(() => exportsOf('export { a', 'x.js'), { message: 'x.js: unbalanced export list' });
assert.throws(() => exportsOf('var LIB = (function () {\n\treturn a;\n})();', 'x.js'), {
	message: 'x.js: LIB returns no object literal'
});

/** A source at its tightest and at its loosest: « ~ » is a needed space, « ? » a free one. */
const spacings = (source) => [
	source.replaceAll('~', ' ').replaceAll('?', ''),
	source.replaceAll('~', ' ').replaceAll('?', ' '),
	source.replaceAll(/[~?]/g, ' \t ')
];
const LOOSE = [
	["export?*?from?'./b.js'", 'esm', [], ['./b.js']],
	[
		"export~type~{?aa?,?type~bb?,?cc~as~dd?}?from?'x'",
		'esm',
		['aa type < x', 'bb type < x', 'dd=cc type < x']
	],
	['export~{?type~bb?,?type~cc~as~dd?}', 'esm', ['bb type', 'dd=cc type']],
	['export~default~async~function~aa() {}', 'esm', ['aa']],
	['export~declare~const~aa', 'esm', ['aa']],
	['module.exports?=?{?aa?:?bb?,?async~cc?()?{}?,?dd?()?{}?}', 'commonjs', ['aa=bb', 'cc', 'dd']],
	['module.exports?=?Object.freeze(?{?aa?}?)', 'commonjs', ['aa']],
	['exports.aa?=?1', 'commonjs', ['aa']],
	['var~LIB?=?(function?()?{\n\treturn { aa };\n})', 'global LIB', ['aa']]
];
for (const [pattern, style, names, whole = []] of LOOSE)
	for (const source of spacings(pattern))
		assert.deepEqual(read(source), [style, names, whole], source);
const NEAR = [
	['export { a, /* b,\n c */ d, // e, f\n g };', ['a', 'd', 'g']],
	['export { a, prototype, b as type, type };', ['a', 'prototype', 'type=b', 'type']],
	[
		'module.exports = {\n\t// a, b\n\tc, d: e.f(g), h: "i, j, (k", // http\n\ti: "l//", ...k(l),\n\tm,\n};',
		['c', 'd', 'h', 'i', 'm']
	],
	['module.exports = { ...(a), "b": (c) };', []],
	["module.exports = { a: 'b\\', c', d: \"e\\\\\", f: `g,\n\\`h, i` };", ['a', 'd', 'f']],
	['module.exports = { a: "\'b, c", d: \'"e, f\' };', ['a', 'd']],
	['module.exports = { get a() { return 1; }, *b() {}, [c]() {} };', []],
	[text('export {', '\ta', '};', "const b = 'c';", "import d from 'e';"), ['a']],
	[
		"export { a };\nexport const b = 1; export * from 'c'; export { d }; export type { e };",
		['a', 'b']
	],
	['export { a, b };\nexport { c as d };', ['a', 'b', 'd=c']],
	['var a = 1; exports.no = 1;\nexports.b = 2; var LIB = (function () {', ['b']]
];
for (const [source, names] of NEAR) assert.deepEqual(read(source)[1], names, source);
assert.throws(() => exportsOf('let a; var LIB = (function () {\n\treturn { a };\n})();', 'x.js'), {
	message: 'x.js: no export the reader knows'
});

// ==============================
// ======= 3/ Items =======
// ==============================

/** The API of planted files, entry first, each item as « kind signature ». */
const api = (files) => jsApi(Object.keys(files)[0], (rel) => files[rel] ?? null);
const signatures = (source, names) =>
	api({ 'x.js': `${source}\nexport { ${names} };` }).items.map(
		(item) => `${item.kind} ${item.signature}: ${item.description}`
	);
const DECLARATIONS = [
	['/** A. */\nfunction a(b,\n\tc = 1) {}', 'a', 'function a(b, c = 1): A.'],
	['/** A. */ async function a() {}', 'a', 'function a(): A.'],
	['/** A. */\nfunction* a() {}', 'a', 'function a(): A.'],
	['/** A. */\nfunction a<T, U>(b: T) {}', 'a', 'function a(b: T): A.'],
	['/** A. */\nconst a = 1;', 'a', 'value a: A.'],
	['/** A. */\nlet a = 1;', 'a', 'value a: A.'],
	['/** A. */\nvar a = 1;', 'a', 'value a: A.'],
	['/** A. */\nclass a {}', 'a', 'class a: A.'],
	['/** A. */\ntype a = b;', 'a', 'type a: A.'],
	['/** A. */\ninterface a {}', 'a', 'type a: A.'],
	['const o = {\n\t/** A. */\n\ta: function (b) {}\n};', 'a', 'function a(): A.'],
	['const o = {\n\t/** A. */\n\ta: (b,  c) => 1\n};', 'a', 'function a(b, c): A.'],
	['/** A. */\na = async () => 1;', 'a', 'function a(): A.'],
	['/** A. */\nconst a = 1;\n/** B. */\nfunction a() {}', 'a', 'value a: A.'],
	['/** Far. */\nother();\nfunction a() {}', 'a', 'value a: '],
	['/* Not a doc. */\nfunction a() {}', 'a', 'value a: '],
	['/** A * b / c. */\n\n\nfunction a() {}', 'a', 'function a(): A * b / c.'],
	['/** A. */\nfunction a(aa) {}', 'a as b', 'function b(aa): A.']
];
for (const [source, names, expected] of DECLARATIONS)
	assert.deepEqual(signatures(source, names), [expected], source);
const LOOSE_DECLARATIONS = [
	['/** A. */?export~function~aa?(?b,~c?)?{}', 'function aa(b, c)'],
	['/** A. */?export~declare~function~aa?<T>?(?b?)', 'function aa(b)'],
	['/** A. */?async~function~aa?()?{}', 'function aa()'],
	['/** A. */?function?*?aa?()?{}', 'function aa()'],
	['/** A. */?const~aa?=?1', 'value aa'],
	['/** A. */?class~aa?{}', 'class aa'],
	['/** A. */?interface~aa?{}', 'type aa'],
	['({\n/** A. */?aa?:?async~function?()?{}?})', 'function aa()'],
	['/** A. */?aa?=?async~(?b,~c?)?=>?1', 'function aa(b, c)'],
	['/** A. */?aa?=?(?)?=>?1', 'function aa()']
];
for (const [pattern, expected] of LOOSE_DECLARATIONS)
	for (const source of spacings(pattern))
		assert.deepEqual(signatures(source, 'aa'), [`${expected}: A.`], source);
for (const prefix of ['export ', 'export declare ', 'declare '])
	assert.equal(
		api({ 'x.ts': `/** A. */\n${prefix}function a(): b;\nexport { a };` }).items[0].signature,
		'a()',
		prefix
	);

assert.deepEqual(
	api({ 'x.ts': 'export type { a };\nexport { b };' }).items.map(({ name, kind }) => [name, kind]),
	[
		['a', 'type'],
		['b', 'value']
	],
	'a type exported without a comment is still a type'
);
assert.deepEqual(read('export/* a */const a = 1;')[1], ['a'], 'a comment parts two words');
assert.deepEqual(
	read(`// ${'x'.repeat(500)}\nexport { a } from './y.js';`)[1],
	['a < ./y.js'],
	'far from the start of the file'
);

const undocumented = api({ 'x.js': 'export const a = 1;' });
assert.deepEqual(undocumented, {
	style: 'esm',
	items: [
		{
			name: 'a',
			kind: 'value',
			signature: 'a',
			description: '',
			params: [],
			returns: null,
			throws: [],
			deprecated: false,
			source: 'x.js'
		}
	]
});
assert.deepEqual(
	api({
		'x.js': text(
			'/**',
			' * A.',
			' * @param {b} c D.',
			' * @returns {e} F.',
			' * @throws {G} H.',
			' * @deprecated',
			' */',
			'export function a(c) {}'
		)
	}).items[0],
	{
		name: 'a',
		kind: 'function',
		signature: 'a(c)',
		description: 'A.',
		params: [param('c', 'b', false, 'D.')],
		returns: { type: 'e', description: 'F.' },
		throws: ['H.'],
		deprecated: true,
		source: 'x.js'
	}
);
assert.throws(() => api({ 'x.js': '/** @nope */\nexport const a = 1;' }), {
	message: 'x.js a: unknown JSDoc tag @nope'
});

// ==============================
// ======= 4/ Re-exports =======
// ==============================

/** The items of planted files as « name@source ». */
const places = (files) => api(files).items.map((item) => `${item.name}@${item.source}`);
assert.deepEqual(
	places({
		'p/src/index.js': text(
			"export * from './all.js';",
			"export * from 'other-package';",
			"export { b as c, type T } from '../lib/named';",
			"export { gone } from 'other-package';",
			'export const all = 1;'
		),
		'p/src/all.ts': 'export const all = 2;\nexport const more = 3;',
		'p/lib/named.js': "export const a = 1;\nexport { b } from './deep.js';\nexport type T = b;",
		'p/lib/deep.js': 'export const b = 1;'
	}),
	[
		'c@p/lib/deep.js',
		'T@p/lib/named.js',
		'gone@p/src/index.js',
		'all@p/src/index.js',
		'more@p/src/all.ts'
	],
	'a name is taken once, where the entry gives it first, and only the asked names follow'
);
assert.deepEqual(places({ 'a/x.js': "export * from './y';", 'a/y.ts': 'export const b = 1;' }), [
	'b@a/y.ts'
]);
assert.deepEqual(
	places({ 'a/x.js': "export * from './y.js';", 'a/y.js': 'export const b = 1;', 'a/y.ts': '' }),
	['b@a/y.js'],
	'the file as named comes first'
);
assert.deepEqual(
	places({ 'x.js': "export * from './y.jsx.js';", 'y.jsx.ts': 'export const b = 1;' }),
	['b@y.jsx.ts'],
	'only the extension changes'
);
assert.deepEqual(
	places({
		'x.js': "export { a } from './y.js';",
		'y.js': "export * from './z.js';\nexport const no = 1;",
		'z.js': 'export const a = 1;\nexport const b = 2;'
	}),
	['a@z.js'],
	'a name asked of a file that re-exports another whole is looked for there'
);
assert.equal(
	api({ 'x.js': "export * from './y.js';", 'y.js': 'module.exports = { a };' }).style,
	'esm',
	'the style is the one of the entry'
);
assert.throws(() => api({ 'a/x.js': "export * from './y.js';" }), {
	message: 'a/x.js: cannot read the re-exported ./y.js'
});
assert.throws(() => jsApi('x.js', () => null), { message: 'x.js: missing' });

console.log('site JavaScript API: ok');
