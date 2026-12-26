// tools/test/test-lib-feature-requirements-sources.cjs

/**
 * ==============================================================================
 * MODULE: Feature Requirements Sources Test
 * DESCRIPTION:
 * Reads planted manifests, comments, Lua tables and selectors: what the derivation
 * starts from.
 *
 * ROOT CAUSE ENCODED:
 * A signature found in a comment, or a selector that selects one section too
 * many, credits a feature with a need it does not have.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const requirements = require('../lib/features/feature-requirements.cjs');

// ================================
// ======= 1/ The manifest ========
// ================================

const manifest = `
[sections.a]
platforms = ["ahk", "linux"]
[sections.a.b]
[sections.a.empty]
platforms = []
[sections.a.c]
platforms = ["hs"]

[[features.a.b]]
id = "inherits"
requires = { linux = ["x"] }

[[features.a.empty]]
id = "still"

[[features.a.c]]
id = "nearest"

[[features.a.c.d]]
id = "own"
platforms = ["linux", "hs"]

[[features.a.c]]
id = "blank"
platforms = []

[[features.a.c]]
id = "single"
platforms = ["linux"]

[[features.none.deep]]
id = "unlisted"

[[features.other]]
id = "everywhere"
`;
const listed = requirements.loadFeatures(manifest);
assert.deepEqual(
	listed.map(({ path, section, oses }) => [path, section, oses]),
	[
		['a.b.inherits', 'a.b', ['linux', 'windows']],
		['a.empty.still', 'a.empty', ['linux', 'windows']],
		['a.c.nearest', 'a.c', ['macos']],
		['a.c.d.own', 'a.c.d', ['macos', 'linux']],
		['a.c.blank', 'a.c', ['macos']],
		['a.c.single', 'a.c', ['linux']],
		['none.deep.unlisted', 'none.deep', ['macos', 'linux', 'windows']],
		['other.everywhere', 'other', ['macos', 'linux', 'windows']]
	]
);
assert.equal(JSON.stringify(listed[0].requires), '{"linux":["x"]}');
assert.equal(listed[1].requires, undefined);
assert.equal(requirements.loadFeatures(manifest.replaceAll('\n', '\r\n')).length, 8);
assert.throws(() => requirements.loadFeatures('[sections.a]\n'), /no \[\[features/);
assert.equal(requirements.loadFeatures('[[features.a]]\nid = "x"\n')[0].oses.length, 3);

// ================================
// ======= 2/ The comments ========
// ================================

for (const [ext, source, code] of [
	['.lua', 'a -- b\nc', 'a \nc'],
	['.lua', 'a -- b', 'a '],
	['.lua', 'x = "-- kept" -- gone', 'x = "-- kept" '],
	['.lua', "x = '\\'-- kept' --gone", "x = '\\'-- kept' "],
	['.lua', 'x = "a--b" --c', 'x = "a--b" '],
	['.lua', "x = 'a\\'--b' --c", "x = 'a\\'--b' "],
	['.lua', 'x = "open\n-- gone', 'x = "open\n'],
	['.lua', 'a --[[ b\nc ]] d', 'a  d'],
	['.lua', 'a --[==[ b ]] c ]==] d', 'a  d'],
	['.lua', 'a --[[ b', 'a '],
	['.lua', 'x = [[ -- kept ]] y --z', 'x = [[ -- kept ]] y '],
	['.lua', 'x = [=[ ]] -- kept ]=] y', 'x = [=[ ]] -- kept ]=] y'],
	['.lua', 'some_name = [[ -- kept ]]', 'some_name = [[ -- kept ]]'],
	['.lua', 'x = [[ a --]] y', 'x = [[ a --]] y'],
	['.lua', 'x = [====[ a --]====] y', 'x = [====[ a --]====] y'],
	['.lua', 'x = [=======[ -- kept ]=======]', 'x = [=======[ -- kept ]=======]'],
	['.lua', 'x = [[a]]--c', 'x = [[a]]'],
	['.lua', 'x = [[ -- open', 'x = [[ -- open'],
	['.lua', 't[1] = a - b --c', 't[1] = a - b '],
	['.ahk', '; a\nb ; c\n\t; d\n"e;f"', '\nb \n\t\n"e;f"'],
	['.ahk', 'a /* b\n; c */ d', 'a  d'],
	['.ps1', '# a\nb # c\n<# d\ne #>f$#', '\nb \nf$#']
])
	assert.equal(requirements.stripComments(source, ext), code, `${ext} ${source}`);
assert.throws(() => requirements.stripComments('', '.py'), /no comment syntax known for \.py/);

// ================================
// ======= 3/ The Lua table =======
// ================================

const table = (body) => requirements.readLuaTable(`local M = {}\nM.T = ${body}\nreturn M`, 'T');
for (const [body, value] of [
	['{}', []],
	['{ "a", \'b\'; "c", }', ['a', 'b', 'c']],
	[
		'{ a = "1", b_2 = { "x" }, ["c.d"] = { why = "w" }, [ \'e\' ] = "f" }',
		{ a: '1', b_2: ['x'], 'c.d': { why: 'w' }, e: 'f' }
	],
	['{ "a\\"b\\\\", -- "no"\n "c" }', ['a"b\\', 'c']],
	['{ ["a"]="b" , c="d" ; }', { a: 'b', c: 'd' }],
	['{ "a" , "b" }', ['a', 'b']],
	['{{"a"},{}}', [['a'], []]]
])
	assert.deepEqual(table(body), value, body);
assert.deepEqual(requirements.readLuaTable('M.T={"a"}', 'T'), ['a']);
for (const [body, said] of [
	['{ a = 1 }', /only strings and tables are allowed, found "1 }/],
	['{ call("012345678901234567890") }', /found "call\("01234567890123"$/],
	['{ f() }', /only strings and tables are allowed, found "f\(\)/],
	['{ a == "b" }', /found "a ==/],
	['{ "a" ', /found "return M"/],
	['{ "a\n" }', /unterminated string/],
	['{ "a', /unterminated string/],
	['{ ["a" = "b" }', /expected \] after a key/],
	['{ ["a"] "b" }', /expected = after \[a\]/],
	['{ a = "1", a = "2" }', /duplicate key a/],
	['{ "a", b = "c" }', /mixes list items and keys/]
])
	assert.throws(() => table(body), said, body);
for (const source of ['-- M.T = { "a" }', 'x.M.T = {}', 'M.T2 = {}', 'M.T = 5'])
	assert.throws(() => requirements.readLuaTable(source, 'T'), /defines no M\.T table/, source);

// ================================
// ======= 4/ The selectors =======
// ================================

const feature = (section, id, oses = ['macos', 'linux', 'windows'], requires) => ({
	path: `${section}.${id}`,
	section,
	oses,
	requires
});
const tree = [feature('a', 'x'), feature('a.b', 'y'), feature('a.b', 'z'), feature('ab', 'w')];
const expand = (...selectors) => {
	const errors = [];
	return [[...requirements.expandSelectors(selectors, tree, 'here', errors)], errors];
};
for (const [selectors, paths] of [
	[['a.x'], ['a.x']],
	[['a.*'], ['a.x']],
	[['a.**'], ['a.x', 'a.b.y', 'a.b.z']],
	[['a.b.*', '!a.b.y'], ['a.b.z']],
	[
		['a.**', '!a.b.**', 'ab.w'],
		['a.x', 'ab.w']
	]
])
	assert.deepEqual(expand(...selectors), [paths, []], selectors.join());
for (const [selectors, paths, wrong] of [
	[['a'], [], 'a'],
	[['b.*'], [], 'b.*'],
	[['a.x', '!a.b.y'], ['a.x'], '!a.b.y'],
	[['a.x', 'c.**'], ['a.x'], 'c.**']
])
	assert.deepEqual(expand(...selectors), [
		paths,
		[`here: selector "${wrong}" selects no feature available on this OS`]
	]);
for (const selectors of [[], undefined, 'a.x']) {
	const errors = [];
	assert.equal(requirements.expandSelectors(selectors, tree, 'here', errors).size, 0);
	assert.match(errors.join(), /^here: an owner must name at least one/);
}
console.log('[OK] feature requirements sources: comments, tables and selectors read as written.');
