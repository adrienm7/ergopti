// tools/test/mutation/tools/build/features-manifest-model.test.js

/**
 * ==============================================================================
 * MODULE: Features Manifest Model Mutation Suite
 * DESCRIPTION:
 * Pins how build-features-manifest.js reads the manifest into its
 * sections and features, resolves platforms and values, and spells one value in
 * AutoHotkey, Lua and TOML.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { loadBuilder } from './lib/features-manifest.js';
import luaText from '../../../../lib/lua-literal.cjs';

const builder = loadBuilder();
const ALL = ['ahk', 'hs', 'linux'];

test('feature headers become flat entries, on whole lines only', () => {
	assert.equal(
		builder.preprocessManifestSource(
			[
				'[[features.alpha]]',
				'id = "a"',
				'[[features.alpha.sub]]\r',
				'# [[features.alpha]]',
				'[[features.alpha]] # note',
				'[[other.alpha]]',
				'[[features.]]'
			].join('\n')
		),
		[
			'[[entries]]',
			'path_prefix = "alpha"',
			'id = "a"',
			'[[entries]]',
			'path_prefix = "alpha.sub"',
			'# [[features.alpha]]',
			'[[features.alpha]] # note',
			'[[other.alpha]]',
			'[[features.]]'
		].join('\n')
	);
});

test('a manifest needs its three parts, and its scopes are normalised', () => {
	const parts = {
		manifest: '[manifest]\nversion = 1',
		sections: '[sections]\norder = []',
		scopes: '[scopes.x]\ny = 1',
		entries: '[[features.a]]\nid = "b"'
	};
	const { loadManifest } = loadBuilder({ manifest: Object.values(parts).join('\n') });
	// The parser may answer objects without a prototype.
	assert.deepEqual(structuredClone(loadManifest()), {
		manifest: { version: 1 },
		sections: { order: [] },
		scopes: { normalized: { x: { y: 1 } } },
		entries: [{ path_prefix: 'a', id: 'b' }]
	});
	for (const missing of ['manifest', 'sections', 'entries']) {
		const manifest = Object.values({ ...parts, [missing]: '' }).join('\n');
		assert.throws(() => loadBuilder({ manifest }).loadManifest(), {
			message:
				'manifest.toml must contain [manifest], [sections], and at least one [[features.*]] block'
		});
	}
});

test('an entry becomes a feature with its section and dotted path', () => {
	assert.deepEqual(
		builder.flattenFeatures([
			{ path_prefix: 'a.b', id: 'c', type: 'boolean' },
			{ path_prefix: 'd', id: 'e' }
		]),
		[
			{ id: 'c', type: 'boolean', section: 'a.b', path: 'a.b.c' },
			{ id: 'e', section: 'd', path: 'd.e' }
		]
	);
	assert.deepEqual(builder.flattenFeatures([]), []);
	assert.throws(() => builder.flattenFeatures([{ path_prefix: 'a' }]), {
		message: 'feature entry missing "id" at section [a]'
	});
	assert.throws(() => builder.flattenFeatures([{ id: 'c' }]), {
		message: 'feature entry missing "path_prefix" (preprocessor bug?) id=c'
	});
});

test('sections flatten parent first, each metadata field alone being enough', () => {
	assert.deepEqual(
		builder.flattenSections({
			order: ['a'],
			a: {
				description_key: 's.a',
				platforms: ['hs'],
				subsections: ['b'],
				b: { platforms: ['ahk'], c: { subsections: ['x'] } }
			},
			group: { d: { description_key: 's.d' } }
		}),
		[
			{ path: 'a', description_key: 's.a', platforms: ['hs'], subsections: ['b'] },
			{ path: 'a.b', description_key: '', platforms: ['ahk'], subsections: [] },
			{ path: 'a.b.c', description_key: '', platforms: ALL, subsections: ['x'] },
			{ path: 'group.d', description_key: 's.d', platforms: ALL, subsections: [] }
		]
	);
});

test('the sections root, plain values and reserved names are no section', () => {
	const section = { description_key: 's' };
	assert.deepEqual(builder.flattenSections({ description_key: 's.root' }), []);
	assert.deepEqual(builder.flattenSections({ a: 'text', b: null, c: 3 }), []);
	for (const reserved of ['order', 'description_key', 'platforms', 'subsections'])
		assert.deepEqual(builder.flattenSections({ [reserved]: section }), [], reserved);
	for (const nothing of [undefined, null, 'text'])
		assert.deepEqual(builder.flattenSections(nothing, ['a']), []);
});

test('a feature keeps its platforms or takes those of the nearest section', () => {
	const sections = [
		{ path: 'a', platforms: ['hs'] },
		{ path: 'a.b', platforms: ['linux', 'ahk'] },
		{ path: 'a.b.empty', platforms: [] },
		{ path: 'a.b.none' },
		{ path: 'none' }
	];
	const resolved = (section, platforms) => {
		const feature = { section, platforms };
		builder.resolvePlatforms([feature], sections);
		return feature.platforms;
	};
	assert.deepEqual(resolved('a.b', ['ahk']), ['ahk']);
	assert.deepEqual(resolved('a'), ['hs']);
	assert.deepEqual(resolved('a', []), ['hs']);
	assert.deepEqual(resolved('a.b'), ['linux', 'ahk']);
	assert.deepEqual(resolved('a.b.empty'), ['linux', 'ahk']);
	assert.deepEqual(resolved('a.b.none'), ['linux', 'ahk']);
	assert.deepEqual(resolved('a.unknown.deep'), ['hs']);
	assert.deepEqual(resolved('unknown'), ALL);
	assert.deepEqual(resolved('unknown', []), ALL);
	assert.deepEqual(resolved('none'), ALL);
	assert.notEqual(resolved('a.b'), sections[1].platforms, 'a feature must not share the list');
});

test('a default comes from the platform, then from the row', () => {
	const { resolveDefault } = builder;
	const feature = { path: 'a.b', default: 1, default_per_platform: { hs: false } };
	assert.equal(resolveDefault(feature, 'hs'), false);
	assert.equal(resolveDefault(feature, 'ahk'), 1);
	assert.equal(resolveDefault({ default: 'x' }, 'ahk'), 'x');
	assert.throws(() => resolveDefault({ path: 'a.b', default_per_platform: { hs: 1 } }, 'ahk'), {
		message: 'feature a.b has neither default nor default_per_platform.ahk'
	});
});

test('a recommendation comes from the platform, then from the row', () => {
	const { resolveRecommended } = builder;
	const feature = { path: 'a.b', recommended: 1, recommended_per_platform: { hs: false } };
	assert.equal(resolveRecommended(feature, 'hs'), false);
	assert.equal(resolveRecommended(feature, 'ahk'), 1);
	assert.equal(resolveRecommended({ recommended: 'x' }, 'ahk'), 'x');
	assert.throws(() => resolveRecommended({ path: 'a.b' }, 'linux'), {
		message: 'feature a.b has no recommended value for linux'
	});
});

test('a driver lists the features it lacks, with their reason', () => {
	const features = [
		{ path: 'a.b', section: 'a', platforms: ['ahk'], reason_key: 'r', description_key: 'd' },
		{ path: 'a.c', section: 'a', platforms: ['ahk'] },
		{ path: 'a.d', section: 'a', platforms: ['hs'] }
	];
	assert.deepEqual(builder.unavailableFor(features, 'hs'), [
		{ path: 'a.b', section: 'a', reason_key: 'r', platforms: ['ahk'] },
		{ path: 'a.c', section: 'a', reason_key: '', platforms: ['ahk'] }
	]);
});

test('AutoHotkey literals', () => {
	for (const [value, text] of [
		[null, '""'],
		[undefined, '""'],
		[true, 'true'],
		[false, 'false'],
		[-1.5, '-1.5'],
		['', '""'],
		['`` "" \\ \r\r\n\n\t\t', '"```` `"`" \\ `r`r`n`n`t`t"'],
		[[1, 'a', []], '[1, "a", []]'],
		[{ a: 1, 'b c': { d: null } }, 'Map("a", 1, "b c", Map("d", ""))'],
		[{}, 'Map()']
	])
		assert.equal(builder.ahkLiteral(value), text);
	for (const value of [1n, () => 1])
		assert.throws(() => builder.ahkLiteral(value), {
			message: `cannot represent ${typeof value} in AHK literal`
		});
});

test('Lua literals', () => {
	for (const [value, text] of [
		[null, 'nil'],
		[undefined, 'nil'],
		[true, 'true'],
		[false, 'false'],
		[-1.5, '-1.5'],
		['', '""'],
		['\\\\ "" \r\r\n\n\t\t', String.raw`"\\\\ \"\" \r\r\n\n\t\t"`],
		[[1, 'a', []], '{ 1, "a", {  } }'],
		[{ a: 1, _B9: null }, '{ a = 1, _B9 = nil }'],
		[
			{ '9a': 1, 'a b': 2, 'a-': 3, 'a"': 4, '': 5, '-a': 6 },
			String.raw`{ ["9a"] = 1, ["a b"] = 2, ["a-"] = 3, ["a\""] = 4, [""] = 5, ["-a"] = 6 }`
		]
	])
		assert.equal(luaText.luaLiteral(value), text);
	for (const value of [1n, () => 1])
		assert.throws(() => luaText.luaLiteral(value), {
			message: `cannot represent ${typeof value} in Lua literal`
		});
});

test('TOML literals', () => {
	for (const [value, text] of [
		[true, 'true'],
		[false, 'false'],
		[3, '3'],
		[-1.5, '-1.5'],
		['\\\\ "" \n\n\t\t', String.raw`"\\\\ \"\" \n\n\t\t"`],
		[[1, 'a', [true]], '[1, "a", [true]]'],
		[{ a: 1, b: { c: 'd' } }, '{ a = 1, b = { c = "d" } }']
	])
		assert.equal(builder.tomlValueLiteral(value), text);
	for (const value of [null, undefined, 1n, () => 1])
		assert.throws(() => builder.tomlValueLiteral(value), {
			message: `cannot represent value in TOML literal: ${typeof value}`
		});
});

test('a row the Lua drivers share marks only what they disagree on', () => {
	const base = {
		path: 'a.b',
		id: 'b',
		section: 'a',
		type: 'number',
		description_key: 'd',
		family: 'setting',
		platforms: ALL,
		default: 1,
		recommended: 2
	};
	assert.deepEqual(builder.sharedLuaRow(base), base);
	assert.deepEqual(Object.keys(builder.sharedLuaRow(base)), [
		'path',
		'id',
		'section',
		'default',
		'type',
		'description_key',
		'platforms',
		'recommended',
		'family'
	]);
	const { default: _default, recommended: _recommended, ...rest } = base;
	assert.deepEqual(
		builder.sharedLuaRow({
			...rest,
			default_per_platform: { hs: 1, linux: 3 },
			recommended_per_platform: { hs: 2, linux: 4 }
		}),
		{ ...rest, default_by: { hs: 1, linux: 3 }, recommended_by: { hs: 2, linux: 4 } }
	);
	assert.deepEqual(
		builder.sharedLuaRow({
			...rest,
			recommended: 2,
			default_per_platform: { ahk: 9, hs: { x: 1 }, linux: { x: 1 } }
		}),
		{ ...rest, default: { x: 1 }, recommended: 2 }
	);
});

test('a row one Lua driver lacks carries the reason, a Windows row only its place', () => {
	const windows = {
		path: 'a.b',
		id: 'b',
		section: 'a',
		family: 'feature',
		platforms: ['ahk'],
		default: 1,
		recommended: 2
	};
	assert.deepEqual(builder.sharedLuaRow(windows), {
		path: 'a.b',
		section: 'a',
		platforms: ['ahk']
	});
	assert.deepEqual(Object.entries(builder.sharedLuaRow({ ...windows, reason_key: 'r' })), [
		['path', 'a.b'],
		['section', 'a'],
		['reason_key', 'r'],
		['platforms', ['ahk']]
	]);
	assert.deepEqual(
		builder.sharedLuaRow({
			...windows,
			platforms: ['linux'],
			reason_key: 'r',
			enum_values: ['x'],
			choice_values: [1, 2],
			preset_values: [3, 4],
			cleared: false
		}),
		{
			...windows,
			type: '',
			description_key: '',
			platforms: ['linux'],
			reason_key: 'r',
			enum_values: ['x'],
			choice_values: [1, 2],
			preset_values: [3, 4],
			cleared: false
		}
	);
});

test('a template groups the keys by table, tables and empty slots apart', () => {
	const feature = (path, value, platforms = ALL) => {
		const at = path.lastIndexOf('.');
		return { path, section: path.slice(0, at), id: path.slice(at + 1), default: value, platforms };
	};
	const features = [
		feature('b.windows', 1, ['ahk']),
		feature('b.table', { on: true, n: 2 }),
		feature('b.list', [1]),
		feature('a.x', 'none'),
		feature('shortcuts.keyboard.c', 'none'),
		feature('shortcuts.keyboard.d', 'copy'),
		feature('b.late', false),
		feature('only.table', { k: 'v' })
	];
	assert.deepEqual(builder.driverTemplateSections(features, 'hs'), [
		{
			header: 'b',
			rank: [2],
			rows: [
				{ key: 'list', literal: '[1]', rank: [2] },
				{ key: 'late', literal: 'false', rank: [6] }
			]
		},
		{
			header: 'b.table',
			rank: [1],
			rows: [
				{ key: 'on', literal: 'true', rank: [1, 0] },
				{ key: 'n', literal: '2', rank: [1, 1] }
			]
		},
		{ header: 'a', rank: [3], rows: [{ key: 'x', literal: '"none"', rank: [3] }] },
		{
			header: 'shortcuts.keyboard',
			rank: [5],
			rows: [{ key: 'd', literal: '"copy"', rank: [5] }]
		},
		{ header: 'only.table', rank: [7], rows: [{ key: 'k', literal: '"v"', rank: [7, 0] }] }
	]);
	assert.deepEqual(builder.driverTemplateSections(features, 'ahk')[0].rank, [0]);
	assert.throws(() => builder.driverTemplateSections([feature('a.x', null)], 'hs'), {
		message: 'cannot represent value in TOML literal: object'
	});
});
