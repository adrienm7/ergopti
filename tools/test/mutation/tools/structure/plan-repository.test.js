// tools/test/mutation/tools/structure/plan-repository.test.js

/**
 * ==============================================================================
 * MODULE: What The Plan Reads Of The Repository
 * DESCRIPTION:
 * Every tracked text but records, binaries and pinned captures is searched, the
 * settings and the texts of the interface keep their keys, and each row says what
 * kind of file it is in, since that decides the gates of the step.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { rel } = repoPaths;
const { at, long, openPlan, planWorld } = worlds;

const MOVES = { 'linux/oo/a.lua': 'linux/nn/a.lua', 'linux/llm/x.lua': 'linux/ai/x.lua' };
const NAMED = '~/linux/oo/a.lua';
const ROW = 'path: ~/linux/oo/a.lua';

/** The files in which the plan finds the moved one. */
function found(files) {
	const { plan, map } = planWorld(MOVES, {
		files: Object.fromEntries(
			Object.entries(files).map(([file, text]) => [file, text === null ? null : long(text)])
		)
	});
	return plan.references(map).map(({ file }) => file);
}

test('a hook’s Git variables do not reach the plan', () => {
	const before = process.env.GIT_DIR;
	process.env.GIT_DIR = '/nowhere';
	openPlan({});
	assert.equal(process.env.GIT_DIR, undefined);
	if (before !== undefined) process.env.GIT_DIR = before;
});

test('every tracked text is searched', () => {
	assert.deepEqual(
		found({ 'a.txt': NAMED, '{docs}/x.md': NAMED, 'none.md': 'nothing', 'gone.md': null }),
		['a.txt', long('{docs}/x.md')]
	);
});

test('a binary is not a text', () => {
	const endings =
		'png jpg jpeg gif ico icns webp mp4 mov woff woff2 ttf otf zip gz xz tar dll exe dylib so a o bin db sqlite pdf keylayout.bin PNG';
	assert.deepEqual(
		found(Object.fromEntries(endings.split(' ').map((end) => [`x.${end}`, NAMED]))),
		[]
	);
	assert.deepEqual(found({ 'x.pngs': NAMED, png: NAMED }), ['x.pngs', 'png']);
});

test('a text of two mebibytes is searched, a larger one is not', () => {
	const sized = (size) => long(NAMED).padEnd(size, '\n');
	const limit = 2 * 1024 * 1024;
	assert.deepEqual(found({ 'full.txt': sized(limit), 'over.txt': sized(limit + 1) }), ['full.txt']);
});

test('records, third-party code and the plan’s own files are kept as written', () => {
	const kept = [
		'{docs}/audits/2026/x.md',
		'{docs}/design/structure-plan.md',
		'{docs}/design/structure-plan/steps.md',
		'{docs}/design/structure-plan/2026-11/edits.json',
		'CHANGELOG.md',
		'{tools}/audit/structure/x.cjs',
		`${rel('tools.test')}/test-structure-x.cjs`,
		'~/_shared/ui/vendor/x.js',
		'~/windows/vendor/ComVar.ahk',
		'~/windows/vendor/Promise.ahk',
		'~/windows/vendor/UIA.ahk',
		'~/windows/vendor/WebView2.ahk',
		'~/macos/vendor/hs_asm/x.c'
	];
	const searched = [
		'{docs}/audit.md',
		'{docs}/design/structure-planning.md',
		'{docs}/design/structure-plan/2026-11/rules.json',
		'x/CHANGELOG.md',
		'~/_shared/ui/vendor/deep/x.js',
		'~/windows/vendor/Own.ahk',
		'~/macos/vendor/x.c'
	].map(long);
	const files = Object.fromEntries([...kept, ...searched].map((file) => [file, NAMED]));
	assert.deepEqual(found(files), searched);
});

test('what a release already published is kept, whole or in part', () => {
	const plan = openPlan(
		{},
		{
			PUBLISHED_RECORDS: [
				{ file: 'a/one.json' },
				{ prefix: 'b/' },
				{ file: 'c/part.md', region: /old: .*/g },
				{ file: 'c/part.md', region: /was .*/i },
				{ file: 'c/other.md', region: /x/ }
			]
		}
	);
	const kept = ['a/one.json', 'b/x.json', 'c/part.md', 'a/two.json'].map((file) =>
		plan.neverRewritten(file)
	);
	assert.deepEqual(kept, [true, true, false, false]);
	assert.deepEqual(plan.publishedRegions('c/part.md'), [/old: .*/g, /was .*/i]);
	assert.deepEqual(plan.publishedRegions('a/one.json'), []);
});

const sha = (text) => createHash('sha256').update(text).digest('hex');

test('a capture another file pins by its bytes is kept, a tracked source is not', () => {
	const text = long(NAMED);
	assert.deepEqual(
		found({
			'x/tests/corpus/pinned.txt': NAMED,
			'x/tests/corpus/free.txt': `${NAMED}\n`,
			'x/src/pinned.txt': NAMED,
			'pins.json': `{ "sha256": "${sha(text)}" }`,
			'near.json': `x${sha(`${text}\n`)}`
		}),
		['x/tests/corpus/free.txt', 'x/src/pinned.txt']
	);
	const { plan } = planWorld(MOVES, {
		files: { 'tests/corpus/é.txt': 'é', 'pin.txt': `${sha('é')}`, 'gone.txt': null }
	});
	assert.deepEqual([...plan.pinnedBytes()], ['tests/corpus/é.txt'], 'by the bytes on the disk');
	const large = 'é'.repeat(1024 * 1024);
	const sized = (body) => [
		...planWorld(MOVES, {
			files: { 'tests/corpus/l.txt': body, 'pin.txt': sha(body) }
		}).plan.pinnedBytes()
	];
	assert.deepEqual(
		[sized(large).length, sized(`${large}x`).length],
		[1, 0],
		'two mebibytes at most'
	);
});

test('each row says what kind of file it is in', () => {
	const { plan, context } = planWorld(MOVES);
	const category = (file) => plan.scanFile(long(file), long(NAMED), context)[0]?.category;
	for (const [file, expected] of [
		['{github.workflows}/ci.yml', 'ci-workflow'],
		['x/{github.workflows}/ci.yml', 'other'],
		['{tools}/build/linux-manifest.txt', 'packaging-manifest'],
		['{tools}/build/deep/Manifest.cjs', 'packaging-manifest'],
		['x/manifest/paths.json', 'packaging-manifest'],
		['x/my_manifest_2.json', 'packaging-manifest'],
		['x/manifest.txt', 'other'],
		['{tools}/build/x.cjs', 'build'],
		[`${rel('tools.test')}/x.cjs`, 'repo-test'],
		['{tools}/lint/x.cjs', 'repo-test'],
		['{tools}/dev/x.cjs', 'tooling'],
		['x/{tools}/dev/x.cjs', 'other'],
		['{docs}/x.txt', 'docs'],
		['x/README.md', 'docs'],
		['~/linux/tests/unit/x.txt', 'driver-test'],
		['x/test/x.lua', 'driver-test'],
		['~/windows/x.ahk', 'ahk-include'],
		['~/linux/x.lua', 'lua-require'],
		['x/y.toml', 'other']
	])
		assert.equal(category(file), expected, file);
});

test('a token with the escapes of an expression is left to the rules that keep them', () => {
	const { rewrites } = planWorld({ 'linux/.hid/deep/a.lua': 'linux/nn/a.lua' });
	const own = (file, text) => rewrites(file, text).map((row) => row.split(':')[0]);
	assert.deepEqual(own('x.txt', 'linux\\/.hid\\/deep\\/a.lua'), []);
	assert.deepEqual(own('x.txt', 'linux/.hid/deep/a.lua'), ['path']);
	for (const [text, kind] of [
		['linux\\.hid\\deep\\a.lua', 'path'],
		['linux\\.hid\\deep\\', 'dir']
	]) {
		assert.deepEqual(own('x.txt', text), [], text);
		for (const end of ['ahk', 'ps1', 'psm1', 'bat', 'cmd'])
			assert.deepEqual(own(`x.${end}`, text), [kind], `a Windows source climbs with it: ${end}`);
	}
});

test('so are the other rows of a folder', () => {
	const { rewrites } = planWorld({
		'linux/.ss/deep/a.lua': 'linux/tt/x/a.lua',
		'linux/.ss/deep/b.lua': 'linux/tt/y/b.lua',
		'linux/.kk/deep/a.lua': 'linux/.kk/deep/a.lua',
		'linux/.kk/deep/b.lua': 'linux/tt/b.lua'
	});
	for (const [name, kind] of [
		['ss', 'dir-successor'],
		['kk', 'dir-kept']
	]) {
		const text = `f('linux\\.${name}\\deep')`;
		assert.deepEqual(rewrites('x.cjs', text), [], name);
		assert.equal(rewrites('x.ps1', text)[0].split(':')[0], kind);
	}
});

test('the keys of the settings come from the file their generator writes', () => {
	const generator = rel('tools.codegen', 'settings', 'codegen-config-keys.cjs');
	const read = (files, text = 'x = "llm.x"') =>
		planWorld(MOVES, { files }).rewrites('~/linux/still.lua', text);
	const keys = '~/linux/other_keys.lua';
	assert.deepEqual(
		read({ [generator]: `LUA_OUTPUT = '${long(keys)}'`, [keys]: 'A = "llm.x", B ="b.c"' }),
		[]
	);
	assert.equal(
		read({ [generator]: `LUA_OUTPUT = '${long(keys)}'`, [keys]: 'A = "llm.y"' }).length,
		1
	);
	for (const [text, named] of [
		['no output', 'undefined'],
		["LUA_OUTPUT = 'nowhere.lua'", 'nowhere.lua']
	])
		assert.throws(() => read({ [generator]: text }), {
			message: `codegen-config-keys.cjs names no Lua output the index holds (${named}): the plan needs the key list`
		});
});

test('the keys of the texts come from the English locale, wherever it is', () => {
	const read = (files) =>
		planWorld(MOVES, { files: { '~/_shared/i18n/locales/en.json': undefined, ...files } }).rewrites(
			'{tools}/linux/x.cjs',
			's.includes("oo.a")'
		);
	assert.equal(read({ '~/_shared/locales/en.json': '{ "oo.b": "x" }' }).length, 1);
	assert.deepEqual(read({ '~/_shared/locales/en.json': '{ "oo.a": "x" }' }), []);
	assert.deepEqual(read({ '~/_shared/a/b/locales/en.json': '{ "oo.a": "x" }' }), []);
	for (const file of [
		'~/linux/locales/en.json',
		'~/_shared/locales/fr.json',
		'~/_shared/my_locales/en.json'
	])
		assert.throws(() => read({ [file]: '{}' }), {
			message: 'locales/en.json not found under _shared: the plan needs the key list'
		});
});

test('a retired module, a folder and an entry point each have their place in the context', () => {
	const { context } = planWorld({
		'linux/oo/init.lua': 'linux/nn/init.lua',
		'linux/pp/init.lua': 'linux/pp.lua',
		'linux/gone/init.lua': null,
		'linux/still/s.lua': 'linux/still/s.lua',
		'linux/still/t.txt': 'linux/still/t.txt',
		'linux/oo/t.txt': 'linux/nn/t.txt',
		'_shared/lua/a/x.lua': '_shared/b/x.lua',
		'_shared/lua/ii/init.lua': '_shared/jj/init.lua'
	});
	assert.deepEqual(Object.fromEntries(context.byLuaName), {
		'_shared|ii': ['_shared/lua/ii/init.lua', '_shared/jj/init.lua', 'jj'],
		'_shared|ii.init': ['_shared/lua/ii/init.lua', '_shared/jj/init.lua', 'jj.init'],
		'linux|oo': ['linux/oo/init.lua', 'linux/nn/init.lua', 'nn'],
		'linux|oo.init': ['linux/oo/init.lua', 'linux/nn/init.lua', 'nn.init'],
		'linux|pp': ['linux/pp/init.lua', 'linux/pp.lua', 'pp'],
		'linux|pp.init': ['linux/pp/init.lua', 'linux/pp.lua', 'pp'],
		'linux|gone': ['linux/gone/init.lua', null, null],
		'_shared|a.x': ['_shared/lua/a/x.lua', '_shared/b/x.lua', 'b.x']
	});
	assert.deepEqual(
		[...context.presentNames].sort(),
		[
			'_shared|a.x',
			'_shared|ii',
			'_shared|ii.init',
			'linux|gone',
			'linux|gone.init',
			'linux|oo',
			'linux|oo.init',
			'linux|pp',
			'linux|pp.init',
			'linux|still.s'
		].sort()
	);
	assert.deepEqual([...context.targetNames].sort(), [
		'_shared|b.x',
		'_shared|jj',
		'linux|nn',
		'linux|pp',
		'linux|still.s'
	]);
	assert.deepEqual(Object.fromEntries(context.byRepoPath), {
		[at('linux/oo/init.lua')]: at('linux/nn/init.lua'),
		[at('linux/oo/t.txt')]: at('linux/nn/t.txt'),
		[at('_shared/lua/ii/init.lua')]: at('_shared/jj/init.lua'),
		[at('linux/pp/init.lua')]: at('linux/pp.lua'),
		[at('linux/gone/init.lua')]: at(''),
		[at('_shared/lua/a/x.lua')]: at('_shared/b/x.lua')
	});
});

test('the steps, the gates and the kinds other tools read keep their names', () => {
	const plan = openPlan({});
	assert.deepEqual(
		[...plan.REFUSED_KINDS],
		['dir-split', 'lua-prefix-split', 'join-split', 'folder-edit-stale']
	);
	assert.deepEqual(
		[...plan.REVIEWED_KINDS],
		['dir-kept', 'dir-successor', 'dir-split-prose', 'join-successor', 'scope-split']
	);
	assert.equal(plan.SHARED_LUA_ROOT, '_shared/lua/');
	assert.deepEqual(
		'github.com/adrienm7/ergopti/x github\\.com\\/adrienm7\\/ergopti\\/y other'.match(
			plan.GO_MODULE_PATH
		),
		['github.com/adrienm7/ergopti/x', 'github\\.com\\/adrienm7\\/ergopti\\/y']
	);
	assert.ok(planWorld(MOVES).rewrites('a.txt', NAMED)[0].startsWith(ROW));
});
