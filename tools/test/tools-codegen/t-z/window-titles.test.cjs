// tools/test/tools-codegen/t-z/window-titles.test.cjs

/**
 * ==============================================================================
 * MODULE: Window Titles Generator Behaviour
 * DESCRIPTION:
 * The generated title composers must behave identically on every host, keep
 * policy data as data (escaping), and refuse any declaration or translation
 * that would ship a broken caption. The Lua twin is executed with LuaJIT.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/product/products.cjs');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const assert = require('node:assert/strict');
const generator = require('../../../codegen/menu/codegen-window-titles.cjs');
const { makeTree, runLua } = require('../helpers/script-tree-theme.cjs');
const {
	POLICY,
	PAIR,
	CONTEXT,
	WINDOW,
	badPlatforms,
	callable,
	CAPTIONS,
	project,
	manifest
} = require('../helpers/window-titles-fixture.cjs');

// =================================
// =================================
// ======= 1/ Title policy =========
// =================================
// =================================

test('a title policy must hold two plain one-line strings', () => {
	for (const policy of [
		undefined,
		null,
		{},
		{ prefix: 'a' },
		{ separator: 'a' },
		{ prefix: 1, separator: '' },
		{ prefix: '', separator: null }
	])
		assert.throws(() => generator.render(policy), /requires string prefix and separator/);
	for (const bad of ['\n', '\r', '\t', '\0', '\x1f', '\x7f', '\u2028', '\u2029', '\ud800'])
		for (const field of ['prefix', 'separator'])
			assert.throws(
				() => generator.render({ ...POLICY, [field]: `a${bad}b` }),
				/fit on one line/,
				`${field} ${JSON.stringify(bad)}`
			);
});

test('product names must be a list of distinct plain names', () => {
	const bad = [
		'Ergopti',
		null,
		undefined,
		[''],
		[1],
		[' Padded'],
		['Padded '],
		['a\nb'],
		['a\u2028b'],
		['\ud800'],
		['a"b'],
		['a`b'],
		['a;b'],
		['a\\b'],
		['Same', 'Same']
	];
	for (const names of bad)
		assert.throws(
			() => generator.render({ ...POLICY, product_names: names }),
			/product_names must list distinct plain one-line names/,
			JSON.stringify(names)
		);
});

test('the Lua composer applies prefix, product names and the empty cases', () => {
	const compose = (policy, labels) =>
		runLua(
			generator.render(policy).lua,
			labels.map((label) => `print("[" .. M.compose(${label}) .. "]")`).join('\n')
		);
	assert.deepEqual(
		compose(POLICY, ['nil', '""', '42', '"Stats"', `"${PRODUCTS.products.lab.former[0].display}"`]),
		['[Ergo]', '[Ergo]', '[Ergo]', '[Ergo - Stats]', `[${PRODUCTS.products.lab.former[0].display}]`]
	);
	assert.deepEqual(compose({ prefix: '', separator: ' - ' }, ['"Stats"', 'nil']), [
		'[Stats]',
		'[]'
	]);
	// Quotes, backslashes and accents are data, not Lua syntax.
	assert.deepEqual(compose({ prefix: 'a"]\\é', separator: '"..os.exit()--' }, ['"x"']), [
		'[a"]\\é"..os.exit()--x]'
	]);
});

test('the AHK and Swift composers carry the policy as escaped literals', () => {
	const { ahk, swift } = generator.render({
		prefix: 'a`b"c;d',
		separator: '`n',
		product_names: ['One', 'Two']
	});
	assert.ok(ahk.includes('\tPrefix := "a``b`"c`;d"\n'), ahk);
	assert.ok(ahk.includes('\tSeparator := "``n"\n'), ahk);
	assert.ok(ahk.includes('\tProductNames := Map("One", true, "Two", true)\n'), ahk);
	assert.ok(swift.includes('let prefix = "a`b\\"c;d"\n'), swift);
	assert.ok(swift.includes('let separator = "`n"\n'), swift);
	assert.ok(swift.includes('let productNames: Set<String> = ["One", "Two"]\n'), swift);
	const bare = generator.render({ prefix: 'p', separator: 's' });
	assert.ok(bare.ahk.includes('\tProductNames := Map()\n'));
	assert.ok(bare.swift.includes('Set<String> = []\n'));
	// Without a prefix the caption is the label alone, with no separator before it.
	assert.ok(bare.ahk.includes('\treturn Prefix . Separator . Label\n}'), bare.ahk);
	const plain = generator.render({ prefix: '', separator: 's' }).ahk;
	assert.ok(plain.includes('\treturn Label\n}'), plain);
});

// =================================
// =================================
// ======= 2/ App registry =========
// =================================
// =================================

test('app ids become sorted constants and map to their translation key', () => {
	const { lua, ahk } = generator.render(POLICY, {
		zeta_app: 'apps.zeta.title',
		alpha: 'apps.alpha.title'
	});
	assert.ok(
		ahk.includes(
			'class WindowApp {\n\tstatic ALPHA := "alpha"\n\tstatic ZETA_APP := "zeta_app"\n}'
		),
		ahk
	);
	assert.deepEqual(
		runLua(
			lua,
			`print(M.APP.ALPHA, M.APP.ZETA_APP)
print(M.key_for_app("alpha"), M.key_for_app("zeta_app"), M.key_for_app("none"))
print((pcall(function() return M.APP.NOPE end)))
print((pcall(function() M.APP.NEW = "x" end)))`
		),
		['alpha\tzeta_app', 'apps.alpha.title\tapps.zeta.title\tnil', 'false', 'false']
	);
});

test('translation entries require canonical ids and locale keys', () => {
	for (const entry of [
		{ 'Bad-App': 'apps.x' },
		{ '1app': 'apps.x' },
		{ 'app!': 'apps.x' },
		{ app: 'Apps.x' },
		{ app: 'apps x' },
		{ app: '.apps' },
		{ app: 7 },
		{ app: null },
		{ app: 'apps x.title' },
		{ 'a-b': 'apps.x' }
	])
		assert.throws(
			() => generator.render(POLICY, entry),
			/canonical app IDs and locale keys/,
			JSON.stringify(entry)
		);
});

test('every presentation kind refuses a malformed declaration', () => {
	const kinds = [
		[PAIR, /fields and platforms must be explicit/],
		[CONTEXT, /Contextual-title context fields/],
		[WINDOW, /Window-title context fields/]
	];
	for (const [valid, message] of kinds) {
		for (const platform of ['ahk', 'hs', 'linux'])
			assert.doesNotThrow(() =>
				generator.validatePresentations({ app: { id: { ...valid, platforms: [platform] } } })
			);
		assert.throws(
			() => generator.validatePresentations({ app: { id: callable(valid) } }),
			/must be explicit/
		);
		const bad = [
			{ ...valid, extra: 1 },
			{ ...valid, title_key: 'Bad Key' },
			{ ...valid, title_key: 3 },
			{ ...valid, title_key: null },
			{ ...valid, title_key: 'a.b c' },
			...badPlatforms().map((platforms) => ({ ...valid, platforms }))
		];
		if (valid === PAIR)
			bad.push(
				{ ...valid, label_key: 'Bad' },
				{ ...valid, label_key: null },
				{ ...valid, label_key: 'a.b c' },
				{ title_key: 'a', platforms: ['hs'] }
			);
		for (const entry of bad)
			assert.throws(
				() => generator.validatePresentations({ app: { id: entry } }),
				message,
				JSON.stringify(entry)
			);
		for (const id of ['Bad', '1a', 'a-b'])
			assert.throws(
				() => generator.validatePresentations({ app: { [id]: valid } }),
				/Window presentation fields/
			);
	}
	for (const entry of [null, 'x', [], Object.assign([], PAIR)])
		assert.throws(
			() => generator.validatePresentations({ app: { id: entry } }),
			/Window presentation fields/
		);
});

test('the presentation tables themselves must be keyed by canonical apps', () => {
	for (const value of [null, undefined, 'x', [], 3])
		assert.throws(() => generator.validatePresentations(value), /app-keyed object/);
	for (const value of [
		{ Bad: {} },
		{ '1a': {} },
		{ 'a-b': {} },
		{ app: null },
		{ app: [] },
		{ app: 'x' }
	])
		assert.throws(() => generator.validatePresentations(value), /canonical app contexts/);
	const valid = { app: { id: PAIR } };
	assert.equal(generator.validatePresentations(valid), valid);
});

test('native presentations require a kind, a title key and platforms', () => {
	for (const value of [null, undefined, 'x', [], 3])
		assert.throws(() => generator.validateNativePresentations(value), /explicitly keyed object/);
	const valid = { kind: 'dialog', title_key: 'n.title', platforms: ['ahk'] };
	for (const kind of ['dialog', 'notification'])
		assert.doesNotThrow(() => generator.validateNativePresentations({ a: { ...valid, kind } }));
	const bad = [
		null,
		'x',
		[],
		Object.assign([], valid),
		{ ...valid, extra: 1 },
		{ ...valid, kind: 'toast' },
		{ ...valid, title_key: 'Bad Key' },
		{ ...valid, title_key: 4 },
		{ ...valid, title_key: null },
		{ ...valid, title_key: 'a.b c' },
		callable(valid),
		...badPlatforms().map((platforms) => ({ ...valid, platforms }))
	];
	for (const entry of bad)
		assert.throws(
			() => generator.validateNativePresentations({ a: entry }),
			/explicit kind, title key and platforms/,
			JSON.stringify(entry)
		);
	assert.throws(() => generator.validateNativePresentations({ 'Bad-Id': valid }), /explicit kind/);
	assert.throws(() => generator.render(POLICY, {}, {}, { a: {} }), /explicit kind/);
	assert.throws(() => generator.render(POLICY, {}, { a: null }), /canonical app contexts/);
});

test('only apps declaring presentations are projected', () => {
	const projected = generator.projectPresentations({
		one: { presentations: { id: PAIR } },
		two: { title_key: 'x' }
	});
	assert.deepEqual(Object.keys(projected), ['one']);
	assert.deepEqual(projected.one, { id: PAIR });
	assert.throws(() => generator.projectPresentations({ one: { presentations: null } }));
});

test('the Lua projections return fresh copies for declared platforms only', () => {
	const { lua } = generator.render(
		POLICY,
		{},
		{ app: { pair: PAIR, context: CONTEXT, window: WINDOW } },
		{ note: { kind: 'notification', title_key: 'n.title', platforms: ['hs', 'linux'] } }
	);
	const out = runLua(
		lua,
		`local function show(v)
	if v == nil then print("nil") return end
	print(tostring(v.kind), v.title_key, tostring(v.label_key), table.concat(v.platforms, ","))
end
show(M.presentation_for_app("app", "pair", "linux"))
show(M.presentation_for_app("app", "context", "hs"))
show(M.presentation_for_app("app", "window", "ahk"))
show(M.presentation_for_app("app", "context", "ahk"))
show(M.presentation_for_app("app", "none", "hs"))
show(M.presentation_for_app("none", "pair", "hs"))
show(M.presentation_for_app(1, "pair", "hs"))
show(M.presentation_for_app("app", 1, "hs"))
show(M.presentation_for_app("app", "pair", nil))
local copy = M.presentation_for_app("app", "pair", "hs")
copy.platforms[1] = "changed"
show(M.presentation_for_app("app", "pair", "ahk"))
show(M.native_presentation("note", "notification", "linux"))
show(M.native_presentation("note", "dialog", "linux"))
show(M.native_presentation("note", "notification", "ahk"))
show(M.native_presentation("none", "notification", "hs"))
show(M.native_presentation(1, "notification", "hs"))
show(M.native_presentation("note", nil, "hs"))
show(M.native_presentation("note", "notification", nil))
local native = M.native_presentation("note", "notification", "hs")
native.platforms[1] = "changed"
show(M.native_presentation("note", "notification", "hs"))`
	);
	assert.deepEqual(out, [
		'nil\ta.title\ta.label\tahk,hs,linux',
		'contextual_title\ta.context\tnil\ths',
		'window_title\ta.window\tnil\tlinux,ahk',
		'nil',
		'nil',
		'nil',
		'nil',
		'nil',
		'nil',
		'nil\ta.title\ta.label\tahk,hs,linux',
		'notification\tn.title\tnil\ths,linux',
		'nil',
		'nil',
		'nil',
		'nil',
		'nil',
		'nil',
		'notification\tn.title\tnil\ths,linux'
	]);
});

test('a run writes the three composers, with a BOM on the AHK one only', (t) => {
	const tree = project(t, manifest());
	generator.main(tree.root);
	const ahk = tree.read(generator.AHK_OUTPUT);
	assert.ok(ahk.startsWith('\ufeff; _generated/window_titles.ahk'));
	const lua = tree.read(generator.LUA_OUTPUT);
	assert.ok(lua.startsWith('--- _shared/'));
	assert.ok(tree.read(generator.SWIFT_OUTPUT).startsWith('// Sources/'));
	assert.deepEqual(
		runLua(
			lua,
			`print(M.key_for_app("app"), M.presentation_for_app("app", "pair", "hs").label_key,
M.native_presentation("note", "dialog", "ahk").title_key)`
		),
		['apps.app.title\ta.label\tn.title']
	);
});

test('a manifest without presentations needs no locale inventory', (t) => {
	const tree = makeTree(t, {
		files: { [generator.SOURCE]: { window_title: POLICY, apps: { app: { title_key: 'k' } } } }
	});
	generator.main(tree.root);
	assert.ok(tree.exists(generator.LUA_OUTPUT));
});

test('a manifest needs an apps object and a title key per app', (t) => {
	for (const apps of [undefined, null, [], 'x']) {
		const tree = project(t, manifest({ apps }));
		assert.throws(() => generator.main(tree.root), /requires an apps object/);
	}
	for (const title_key of [undefined, '', 5]) {
		const tree = project(t, manifest({ apps: { app: { title_key } } }));
		assert.throws(() => generator.main(tree.root), /app requires a non-empty title_key/);
		assert.equal(tree.exists(generator.LUA_OUTPUT), false);
	}
});

test('the locale inventory must be a list of distinct two-letter codes', (t) => {
	const orders = [[], 'en', ['en', 'en'], ['eng'], ['EN'], ['1en'], [3], ['en', 'eng'], [['en']]];
	for (const order of orders) {
		const tree = project(t, manifest(), { en: CAPTIONS }, order);
		assert.throws(() => generator.main(tree.root), /canonical locale inventory/, String(order));
	}
});

test('every locale must hold a plain one-line caption for each declared key', (t) => {
	for (const key of Object.keys(CAPTIONS))
		for (const value of [undefined, '', 4, 'a\nb', 'a\u2029b', '\ud800']) {
			const fr = { ...CAPTIONS, [key]: value };
			const tree = project(t, manifest(), { en: CAPTIONS, fr });
			const kind = key === 'n.title' ? 'Native' : 'Window';
			assert.throws(
				() => generator.main(tree.root),
				new RegExp(`${kind} presentation fr:${key.replace('.', '\\.')} requires`),
				`${key} ${JSON.stringify(value)}`
			);
			assert.equal(tree.exists(generator.LUA_OUTPUT), false);
		}
});

test('native presentations alone still require their captions', (t) => {
	const tree = project(t, manifest({ apps: { app: { title_key: 'k' } } }), { en: {} });
	assert.throws(() => generator.main(tree.root), /Native presentation en:n\.title/);
});

test('window presentations alone still require their captions', (t) => {
	const tree = project(t, manifest({ native_presentations: {} }), { en: {} });
	assert.throws(() => generator.main(tree.root), /Window presentation en:/);
});

// =================================
// =================================
// ======= 3/ Determinism ==========
// =================================
// =================================

test('declaration order never changes the output, one entry per line, sorted', () => {
	const two = { kind: 'contextual_title', title_key: 'c.k', platforms: ['hs', 'linux'] };
	const note = { kind: 'dialog', title_key: 'n.k', platforms: ['ahk', 'hs'] };
	const forward = generator.render(
		POLICY,
		{ a: 'k.a', b: 'k.b' },
		{ a: { x: two, y: PAIR }, b: { x: two } },
		{ m: note, n: note }
	);
	const backward = generator.render(
		POLICY,
		{ b: 'k.b', a: 'k.a' },
		{ b: { x: two }, a: { y: PAIR, x: two } },
		{ n: note, m: note }
	);
	assert.deepEqual(backward, forward);
	const entries = forward.lua.split('\n').filter((line) => /^\t+\[/.test(line));
	assert.deepEqual(
		entries.map((line) => line.trim().split(' ')[0]),
		['["a"]', '["b"]', '["a"]', '["x"]', '["y"]', '["b"]', '["x"]', '["m"]', '["n"]']
	);
	assert.ok(forward.ahk.includes('\tstatic A := "a"\n\tstatic B := "b"\n'), forward.ahk);
	assert.deepEqual(
		runLua(
			forward.lua,
			`print(table.concat(M.presentation_for_app("a", "x", "linux").platforms, ","),
table.concat(M.native_presentation("n", "dialog", "hs").platforms, ","), M.compose("${productName('lab', 'display')}"))`
		),
		[`hs,linux\tahk,hs\t${productName('lab', 'display')}`]
	);
});

test('the command regenerates from the repository that holds it', (t) => {
	const tree = makeTree(t, {
		copy: [
			`${repoPath('{tools.codegen}')}/menu/codegen-window-titles.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			`${repoPath('{tools.lib}')}/product/products.cjs`,
			'manifest/paths.json',
			'manifest/products.json'
		],
		files: { [generator.SOURCE]: { window_title: POLICY, apps: { app: { title_key: 'k' } } } }
	});
	const run = tree.run(`${repoPath('{tools.codegen}')}/menu/codegen-window-titles.cjs`);
	assert.equal(run.status, 0, run.stderr);
	assert.ok(tree.read(generator.LUA_OUTPUT).includes('["app"] = "k",'));
});
