// tools/test/tools-codegen/h-l/identifiers.test.cjs

/**
 * ==============================================================================
 * MODULE: Identifiers Codegen Tests
 * DESCRIPTION:
 * Runs a copy of codegen-identifiers.cjs on fixture identifiers and reads each
 * projection the way its consumer does (LuaJIT, sh, Python, a browser global):
 * which group reaches which language, and every refused input.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const MANIFEST = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const vm = require('node:vm');
const { makeTree, loadLua } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-identifiers.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const SOURCE = `${SHARED}/core/text/data/identifiers.json`;
const OUT = {
	lua: `${SHARED}/core/text/engine/identifiers.lua`,
	js: `${SHARED}/ui/_generated/identifiers.js`,
	sh: `${SHARED}/core/text/data/identifiers.sh`,
	py: `${SHARED}/core/text/data/identifiers.py`,
	swift: `${repoPath('{ergoptia.macos}')}/launcher/Sources/${MANIFEST.products.app.former[0].file_stem}/Identifiers.generated.swift`,
	ahk: `${repoPath('{ergoptia.windows}')}/_generated/identifiers.ahk`
};

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

const SHARED_GROUPS = [
	'app',
	'bundle_ids',
	'signing_ids',
	'service_labels',
	'hosts',
	'dev_source',
	'field_report'
];
const LUA_ONLY = [
	'bytecode_package',
	'linux_stage',
	'linux_archive',
	'linux_launchers',
	'linux_desktop',
	'linux_host_environment',
	'linux_input'
];
const LUA_AND_AHK = [
	'hotstring_template',
	'emoji_picker',
	'hotstring_import',
	'desktop_widgets',
	'clipboard_history',
	'locales'
];
const MACOS_ONLY = ['macos_notifications', 'macos_former', 'macos_host'];

/** One distinct value per group, so a group in the wrong projection shows. */
function source() {
	const s = { _comment: 'fixture' };
	for (const group of [
		...SHARED_GROUPS,
		...LUA_ONLY,
		...LUA_AND_AHK,
		...MACOS_ONLY,
		'windows_vendor'
	])
		s[group] = { [`${group}_key`]: `v-${group}` };
	s.app = { bundle: 'Appy.app' };
	s.linux_launchers = { system: '/usr/bin/appy' };
	s.linux_desktop = { secret_service_application: 'keyring-app' };
	s.linux_input = { keyboard: 'Appy virtual keyboard' };
	return s;
}

const PRODUCTS = {
	schema: 1,
	text_placeholders: { _comment: 'x', app_name: 'app.display', lab_name: 'lab.display' },
	products: {
		app: { current: { display: 'Appy+', slug: 'appy' }, former: [] },
		lab: { current: { display: 'The Lab', slug: 'lab' }, former: [] }
	}
};

const COPIES = [
	SCRIPT,
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	`${repoPath('{tools.lib}')}/product/products.cjs`,
	`${repoPath('{tools.lib}')}/paths.cjs`
];

/** Builds the tree of an edited fixture. */
function tree(t, edit = () => {}) {
	const identifiers = source();
	const products = structuredClone(PRODUCTS);
	edit(identifiers, products);
	return makeTree(t, COPIES, { [SOURCE]: identifiers, 'manifest/products.json': products });
}

/** Runs the generator on the fixture and returns the tree. */
function generate(t, edit) {
	const repo = tree(t, edit);
	repo.result = repo.ok(SCRIPT);
	return repo;
}

/** Asserts a refusal with its reason, and that nothing was written. */
function refused(t, edit, pattern) {
	const repo = tree(t, edit);
	const result = repo.refuses(SCRIPT, pattern);
	assert.equal(result.status, 1);
	assert.match(result.stderr, /^\[ERROR\] identifiers\.json: /);
	for (const file of Object.values(OUT)) assert.equal(repo.exists(file), false, file);
}

/** The planted declaration with the name every projection takes from the products manifest. */
function named() {
	const s = source();
	s.app.display_name = 'Appy+';
	return s;
}

/** The group names a projection declares, matched by one pattern. */
const declared = (text, pattern) => [...text.matchAll(pattern)].map((m) => m[1]);

// ==============================
// ==============================
// ======= 2/ Projections =======
// ==============================
// ==============================

test('Lua reads every group but the Windows one, and the product names', (t) => {
	const repo = generate(t);
	const value = loadLua(repo.at(OUT.lua));
	const expected = named();
	delete expected._comment;
	delete expected.windows_vendor;
	expected.product_names = { app_name: 'Appy+', lab_name: 'The Lab' };
	assert.deepEqual(value, expected);
});

test('the shell file defines the shared groups only and fills placeholders', (t) => {
	const repo = generate(t);
	const sh = spawnSync(
		bashExecutable(),
		['-c', `env -i sh -c '. "$1"; set' sh "$1"`, 'sh', repo.at(OUT.sh)],
		{
			encoding: 'utf8'
		}
	);
	assert.equal(sh.status, 0, sh.stderr);
	const names = declared(sh.stdout, /^(ERGOPTI_\w+)=/gm).sort();
	assert.deepEqual(
		names,
		[
			'ERGOPTI_APP_BUNDLE',
			'ERGOPTI_APP_DISPLAY_NAME',
			'ERGOPTI_BUNDLE_ID_BUNDLE_IDS_KEY',
			'ERGOPTI_SIGNING_ID_SIGNING_IDS_KEY',
			'ERGOPTI_SERVICE_LABEL_SERVICE_LABELS_KEY',
			'ERGOPTI_HOST_HOSTS_KEY',
			'ERGOPTI_DEV_SOURCE_DEV_SOURCE_KEY',
			'ERGOPTI_FIELD_REPORT_FIELD_REPORT_KEY',
			'ERGOPTI_PRODUCT_NAME_APP_NAME',
			'ERGOPTI_PRODUCT_NAME_LAB_NAME'
		].sort()
	);
	assert.match(sh.stdout, /^ERGOPTI_APP_BUNDLE='?Appy\.app'?$/m);
	const fill = spawnSync(
		bashExecutable(),
		['-c', '. "$1"; ergopti_product_fill', 'sh', repo.at(OUT.sh)],
		{
			input: 'Open {@app_name} and {@lab_name}, {@app_name} {name}\n',
			encoding: 'utf8'
		}
	);
	assert.equal(fill.status, 0, fill.stderr);
	assert.equal(fill.stdout, 'Open Appy+ and The Lab, Appy+ {name}\n');
});

test('the Python module exposes one dictionary per shared group', (t) => {
	const repo = generate(t);
	const py = spawnSync(
		'python3',
		[
			'-I',
			'-c',
			'import json,runpy,sys; m=runpy.run_path(sys.argv[1]); print(json.dumps({k:v for k,v in m.items() if k.isupper()}))',
			repo.at(OUT.py)
		],
		{ encoding: 'utf8' }
	);
	assert.equal(py.status, 0, py.stderr);
	const expected = Object.fromEntries(SHARED_GROUPS.map((g) => [g.toUpperCase(), named()[g]]));
	expected.PRODUCT_NAMES = { app_name: 'Appy+', lab_name: 'The Lab' };
	assert.deepEqual(JSON.parse(py.stdout), expected);
});

test('the browser script defines one frozen global of the shared groups', (t) => {
	const repo = generate(t);
	const read = vm.runInNewContext(
		`${repo.read(OUT.js)};
		({ json: JSON.stringify(ERGOPTI_IDENTIFIERS),
		   frozen: [ERGOPTI_IDENTIFIERS, ...Object.values(ERGOPTI_IDENTIFIERS)].every(Object.isFrozen) })`
	);
	const expected = Object.fromEntries(SHARED_GROUPS.map((g) => [g, named()[g]]));
	expected.product_names = { app_name: 'Appy+', lab_name: 'The Lab' };
	assert.deepEqual(JSON.parse(read.json), expected);
	assert.equal(read.frozen, true);
});

test('the browser script leaves out the engine files, which no page shows', (t) => {
	const repo = generate(t, (s) => {
		s.app.engine_bundle = 'Motor.app';
		s.app.engine_executable = 'Motor';
	});
	assert.doesNotMatch(repo.read(OUT.js), /engine_|Motor/);
	assert.equal(loadLua(repo.at(OUT.lua)).app.engine_bundle, 'Motor.app');
});

test('Swift gets the shared and macOS groups as camel-cased enums', (t) => {
	const swift = generate(t).read(OUT.swift);
	assert.deepEqual(declared(swift, /^\tenum (\w+) \{/gm), [
		'App',
		'BundleIds',
		'SigningIds',
		'ServiceLabels',
		'Hosts',
		'DevSource',
		'FieldReport',
		'MacosNotifications',
		'MacosFormer',
		'MacosHost',
		'ProductNames'
	]);
	assert.match(
		swift,
		/\tenum App \{\n\t\tstatic let bundle = "Appy\.app"\n\t\tstatic let displayName = "Appy\+"\n\t\}/
	);
	assert.match(swift, /static let macosHostKey = "v-macos_host"/);
	assert.match(swift, /"app_name": "Appy\+",\n\t\t\t"lab_name": "The Lab",\n\t\t\]/);
});

test('AutoHotkey gets its own groups as upper-cased statics, BOM first', (t) => {
	const ahk = generate(t).read(OUT.ahk);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	assert.deepEqual(declared(ahk, /^\tclass (\w+) \{/gm), [
		'App',
		'BundleIds',
		'SigningIds',
		'ServiceLabels',
		'Hosts',
		'DevSource',
		'FieldReport',
		'HotstringTemplate',
		'EmojiPicker',
		'HotstringImport',
		'DesktopWidgets',
		'ClipboardHistory',
		'Locales',
		'WindowsVendor',
		'ProductNames'
	]);
	assert.match(ahk, /static BUNDLE := "Appy\.app"\n\t\tstatic DISPLAY_NAME := "Appy\+"/);
	assert.match(ahk, /static WINDOWS_VENDOR_KEY := "v-windows_vendor"/);
	assert.match(
		ahk,
		/static ByName := Map\(\n\t\t\t"app_name", "Appy\+",\n\t\t\t"lab_name", "The Lab"\n\t\t\)/
	);
});

test('each written file is reported and the values are counted', (t) => {
	const repo = generate(t);
	for (const file of Object.values(OUT))
		assert.ok(repo.result.stdout.includes(`wrote ${file}\n`), file);
	// One value per group and per product, and app with two.
	assert.match(repo.result.stdout, /\[OK\] identifiers generated: 25 value\(s\) in 7 group\(s\)\./);
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('a missing, empty or unknown group is refused', async (t) => {
	const cases = [
		['missing', (s) => delete s.hosts, /"hosts" must be a non-empty object\./],
		['the app missing', (s) => delete s.app, /"app" must be a non-empty object\./],
		['empty', (s) => (s.hosts = {}), /"hosts" must be a non-empty object\./],
		['a string', (s) => (s.hosts = 'x'), /"hosts" must be a non-empty object\./],
		['unknown', (s) => (s.extra = { a: 'b' }), /unknown group "extra"\./]
	];
	for (const [name, edit, pattern] of cases) await t.test(name, (st) => refused(st, edit, pattern));
});

test('a key that is not snake_case is refused', async (t) => {
	for (const key of ['Key', '1key', '_key', 'a-b', 'aB'])
		await t.test(key, (st) =>
			refused(
				st,
				(s) => (s.hosts = { [key]: 'h.com' }),
				new RegExp(`hosts\\.${key}: key must be snake_case`)
			)
		);
});

test('a value outside the shape of its group is refused', async (t) => {
	const cases = [
		['hosts', 7],
		['hosts', ''],
		['hosts', 'a b'],
		['hosts', 'a/b'],
		['hosts', 'a"b'],
		['hosts', '.hidden'],
		['hosts', '$(x)'],
		['app', 'a b'],
		['app', '/x'],
		['field_report', '/abs'],
		['field_report', 'a//b'],
		['bytecode_package', 'a b'],
		['hotstring_import', 'a//b'],
		['linux_desktop', 'a b'],
		['linux_desktop', 'a@b@c'],
		['linux_input', 'two  spaces'],
		['linux_input', ' lead'],
		['linux_input', 'x'.repeat(80)],
		['linux_input', 'a-b'],
		['linux_launchers', 'usr/bin/appy'],
		['linux_launchers', '/usr/bin/'],
		['linux_launchers', '/usr/a b']
	];
	for (const [group, value] of cases)
		await t.test(`${group}=${value}`, (st) =>
			refused(
				st,
				(s) => (s[group] = { ...s[group], probe: value }),
				new RegExp(`${group}\\.probe: .* is not a plain identifier, host or path\\.`)
			)
		);
});

test('the special shapes of the path, desktop, device and launcher groups are accepted', (t) => {
	const values = {
		app: 'A+b_c.d-e',
		field_report: `${repoPath('{docs}')}/reports/`,
		bytecode_package: 'linux/a.lua',
		hotstring_import: 'a/b',
		linux_desktop: '/org/x_1',
		linux_input: 'y'.repeat(79),
		linux_launchers: '/opt/a.b/c-d'
	};
	const repo = generate(t, (s) => {
		for (const [group, value] of Object.entries(values)) s[group].probe = value;
		s.linux_desktop.dot_file = '.XCompose.state';
		s.linux_desktop.uuid = 'appy@appy.example';
	});
	const lua = loadLua(repo.at(OUT.lua));
	for (const [group, value] of Object.entries(values)) assert.equal(lua[group].probe, value, group);
	assert.equal(lua.linux_desktop.dot_file, '.XCompose.state');
	assert.equal(lua.linux_desktop.uuid, 'appy@appy.example');
});

test('two names for one value are refused, except within the app names', async (t) => {
	await t.test('two groups', (st) =>
		refused(
			st,
			(s) => (s.hosts = { other: 'v-dev_source', hosts_key: 'h' }),
			/dev_source\.dev_source_key repeats hosts\.other \(v-dev_source\)\./
		)
	);
	await t.test('one group', (st) =>
		refused(
			st,
			(s) => (s.hosts = { a: 'h.com', b: 'h.com' }),
			/hosts\.b repeats hosts\.a \(h\.com\)/
		)
	);
	await t.test('an app value reused elsewhere', (st) =>
		refused(st, (s) => (s.hosts = { a: 'Appy.app' }), /hosts\.a repeats app\.bundle/)
	);
	await t.test('within app', (st) => {
		generate(st, (s) => (s.app.name = 'Appy.app'));
	});
});

test('only the frozen keyring identity may repeat an app name', async (t) => {
	await t.test('frozen key', (st) => {
		const repo = generate(st, (s) => (s.linux_desktop.secret_service_application = 'Appy.app'));
		assert.equal(loadLua(repo.at(OUT.lua)).linux_desktop.secret_service_application, 'Appy.app');
	});
	await t.test('another desktop key', (st) =>
		refused(
			st,
			(s) => (s.linux_desktop.other = 'Appy.app'),
			/linux_desktop\.other repeats app\.bundle/
		)
	);
	await t.test('the frozen key repeating a non-app value', (st) =>
		refused(
			st,
			(s) => (s.linux_desktop.secret_service_application = 'v-hosts'),
			/linux_desktop\.secret_service_application repeats hosts\.hosts_key/
		)
	);
});

test('the display name comes from the product manifest and is refused in the declaration', (t) => {
	refused(
		t,
		(s) => (s.app.display_name = 'Other'),
		/app\.display_name is read from manifest\/products\.json, never stored\./
	);
});

test('a product name that sed or a quoted string cannot carry is refused', async (t) => {
	for (const value of ['a"b', "a'b", 'a\\b', 'a$b', 'a`b', 'a&b', 'a/b', 'a\nb'])
		await t.test(JSON.stringify(value), (st) =>
			refused(
				st,
				(s, p) => (p.products.lab.current.display = value),
				/text placeholder lab_name: .* cannot be projected\./
			)
		);
});
