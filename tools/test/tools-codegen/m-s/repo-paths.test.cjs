// tools/test/tools-codegen/m-s/repo-paths.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths Generator Behaviour
 * DESCRIPTION:
 * Runs codegen-repo-paths.cjs on fixture manifests in a sandbox, then loads the
 * Python, shell and Lua it wrote with their own interpreters.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const { sandbox } = require('../helpers/script-tree-icons.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/codegen-repo-paths.cjs`;
const OUT = {
	python: 'kit/lib/_generated/repo_paths.py',
	shell: 'kit/lib/_generated/paths.env',
	lua: 'app/shared/core/text/_generated/repo_paths.lua',
	lua_root: 'manifest/_generated/paths.lua',
	shell_root: 'manifest/_generated/paths.env',
	ahk: 'app/win/_generated/repo_paths.ahk',
	shell_linux: 'app/lin/_generated/repo_folders.sh',
	docs: 'notes/tooling/repo-paths.md'
};
const BEGIN = '<!-- BEGIN GENERATED: repo-paths table -->';
const END = '<!-- END GENERATED: repo-paths table -->';

// ===============================
// ===============================
// ======= 1/ Fixtures ===========
// ===============================
// ===============================

const paths = () => ({
	schema: 1,
	roots: { app: 'app', kit: 'kit', notes: 'notes' },
	anchors: {
		'ergoptia.shared': '{app}/shared',
		'ergoptia.windows': '{app}/win',
		'ergoptia.linux': '{app}/lin',
		'ergoptia.macos': '{app}/mac',
		'layouts.registry': '{kit}/registry',
		'tools.lib': '{kit}/lib',
		'docs.tooling': '{notes}/tooling',
		'site-web.x_y': '{ergoptia.windows}/a much longer folder'
	},
	former: { app: ['first/app', 'second/app'] }
});

const products = () => ({
	schema: 1,
	reverse_dns: { current: 'org.example' },
	products: {
		app: { current: { display: 'My App', slug: 'my-app' }, former: [] },
		lab: { current: { display: 'Lab', slug: 'lab', file_stem: 'Lab$HOME' }, former: [] }
	}
});

function fixture(t, edit = {}) {
	const box = sandbox((cleanup) => t.after(cleanup), [SCRIPT]);
	box.write('manifest/paths.json', JSON.stringify(edit.paths || paths()));
	box.write('manifest/products.json', JSON.stringify(edit.products || products()));
	box.write(OUT.docs, 'docs' in edit ? edit.docs : `# Title\n\n${BEGIN}\nold\n${END}\n\nAfter.\n`);
	return box;
}

function generate(t, edit) {
	const box = fixture(t, edit);
	const run = box.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	return { box, run };
}

const IDS = {
	app: 'app',
	kit: 'kit',
	notes: 'notes',
	'ergoptia.shared': 'app/shared',
	'ergoptia.windows': 'app/win',
	'ergoptia.linux': 'app/lin',
	'ergoptia.macos': 'app/mac',
	'layouts.registry': 'kit/registry',
	'tools.lib': 'kit/lib',
	'docs.tooling': 'notes/tooling',
	'site-web.x_y': 'app/win/a much longer folder'
};
const NAMES = {
	reverse_dns: 'org.example',
	'app.display': 'My App',
	'app.slug': 'my-app',
	'lab.display': 'Lab',
	'lab.slug': 'lab',
	'lab.file_stem': 'Lab$HOME'
};

// =================================================
// =================================================
// ======= 2/ Outputs read by their languages ======
// =================================================
// =================================================

test('the Python module exposes ids, products, rel and the marker walk', (t) => {
	const { box } = generate(t);
	const probe = [
		'import json, sys, pathlib',
		'sys.path.insert(0, sys.argv[1])',
		'import repo_paths as r',
		'try:',
		'    r.repo_root(pathlib.Path("/"))',
		'    missing = False',
		'except FileNotFoundError:',
		'    missing = True',
		'print(json.dumps([r.MANIFEST_REL, r.IDS, r.PRODUCTS, r.rel("app"),',
		'    r.rel("ergoptia.windows", "a", "b"), str(r.repo_root()), missing,',
		'    [r.expand(x) for x in ("{ergoptia.windows}/a", "{app}", "a/{app}", "{app}x")]]))'
	].join('\n');
	const out = execFileSync('python3', ['-B', '-c', probe, path.dirname(box.abs(OUT.python))], {
		encoding: 'utf8'
	});
	assert.deepEqual(JSON.parse(out), [
		'manifest/paths.json',
		IDS,
		NAMES,
		'app',
		'app/win/a/b',
		box.root,
		true,
		['app/win/a', 'app', 'a/{app}', '{app}x']
	]);
});

test('the shell file defines every id and product as a variable', (t) => {
	const { box } = generate(t);
	const names = [
		...Object.keys(IDS).map((id) => `P_${id.toUpperCase().replace(/[.-]/g, '_')}`),
		...Object.keys(NAMES).map((id) => `PRODUCT_${id.toUpperCase().replace(/[.-]/g, '_')}`)
	];
	const out = execFileSync(
		bashExecutable(),
		[
			'-c',
			`set -eu; . "$1"; for n in ${names.join(' ')}; do echo "\${!n}"; done`,
			'sh',
			box.abs(OUT.shell)
		],
		{ encoding: 'utf8', env: { PATH: process.env.PATH, HOME: '' } }
	);
	const values = out.trimEnd().split('\n');
	const fields = values.splice(Object.keys(IDS).length);
	assert.deepEqual(values, Object.values(IDS));
	assert.equal(fields[0], 'org.example');
	assert.deepEqual(fields.slice(1, 5), ['My App', 'my-app', 'Lab', 'lab']);
	assert.ok(names.includes('P_SITE_WEB_X_Y'));
	assert.match(box.read(OUT.shell), /^# kit\/lib\/_generated\/paths\.env\n# AUTO-GENERATED/);
});

test('the Lua table holds the manifest, the ids and the products', (t) => {
	const { box } = generate(t);
	const probe =
		'local r = dofile(arg[1]); print(r.manifest_rel); for _, t in ipairs({r.ids, r.products}) do ' +
		'local k = {}; for n in pairs(t) do k[#k+1] = n end; table.sort(k); ' +
		'for _, n in ipairs(k) do print(n .. "=" .. t[n]) end end';
	const file = box.abs('probe.lua');
	box.write('probe.lua', probe);
	const out = execFileSync('luajit', [file, box.abs(OUT.lua)], { encoding: 'utf8' });
	const rows = (table) =>
		Object.keys(table)
			.sort()
			.map((key) => `${key}=${table[key]}`);
	assert.deepEqual(out.trimEnd().split('\n'), [
		'manifest/paths.json',
		...rows(IDS),
		...rows(NAMES)
	]);
	assert.match(
		box.read(OUT.lua),
		/^\tpublished_macos = "first\/app\/mac",$/m,
		'the first folder the root of the macOS driver ever had'
	);
	const shared = '--- shared/core/text/_generated/repo_paths.lua\n';
	assert.ok(box.read(OUT.lua).startsWith(shared));
	assert.equal(
		box.read(OUT.lua_root),
		box.read(OUT.lua).replace(shared, '--- manifest/_generated/paths.lua\n'),
		'a script that knows only the root reads the same tables'
	);
});

test('the AutoHotkey class starts with a BOM and lists both maps', (t) => {
	const { box } = generate(t);
	const ahk = box.read(OUT.ahk);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	assert.ok(ahk.startsWith('\uFEFF; _generated/repo_paths.ahk\n'));
	assert.equal(ahk.includes('\r'), false);
	assert.match(ahk, /static MANIFEST_REL := "manifest\/paths\.json"\n/);
	const map = (name) => {
		const body = new RegExp(`static ${name} := Map\\(\\n([\\s\\S]*?)\\n\\t\\)`).exec(ahk)[1];
		return Object.fromEntries(
			body.split(',\n').map((row) => {
				const [, key, value] = /^\t\t"([^"]*)", "([^"]*)"$/.exec(row);
				return [key, value];
			})
		);
	};
	assert.deepEqual(map('Ids'), IDS);
	assert.deepEqual(map('Products'), NAMES);
	assert.match(ahk, /static RepoRoot\(Start := A_LineFile\) \{/);
	assert.ok(ahk.includes('no caller counts ..\\ hops'));
	assert.ok(ahk.includes('StrReplace(RepoPaths.Ids[Id], "/", "\\")'));
});

test('the reference table replaces the marked block with padded rows', (t) => {
	const { box } = generate(t);
	const docs = box.read(OUT.docs);
	assert.ok(docs.startsWith(`# Title\n\n${BEGIN}\n\n| Id `));
	assert.ok(docs.endsWith(`|\n\n${END}\n\nAfter.\n`));
	assert.doesNotMatch(docs, /^old$/m);
	const table = docs.slice(docs.indexOf('| Id'), docs.indexOf(`\n\n${END}`)).split('\n');
	assert.equal(new Set(table.map((row) => row.length)).size, 1, 'every row is equally wide');
	const cells = table.map((row) =>
		row
			.split('|')
			.slice(1, -1)
			.map((cell) => cell.trim())
	);
	assert.deepEqual(cells[0], ['Id', 'Path today', 'Defined as']);
	assert.match(cells[1].join(''), /^-+$/);
	assert.deepEqual(cells[2], ['`app`', '`app`', 'root']);
	assert.deepEqual(cells.at(-1), [
		'`site-web.x_y`',
		'`app/win/a much longer folder`',
		'`{ergoptia.windows}/a much longer folder`'
	]);
});

test('a second run rewrites only what changed', (t) => {
	const { box, run } = generate(t);
	for (const file of Object.values(OUT)) assert.ok(run.stdout.includes(`wrote ${file}\n`), file);
	assert.equal(box.run(SCRIPT).stdout, '');
	box.write(OUT.shell, 'stale\n');
	assert.equal(box.run(SCRIPT).stdout, `wrote ${OUT.shell}\n`);
});

test('each output names its sources and the command that refreshes it', (t) => {
	const { box } = generate(t);
	for (const [name, mark] of [
		['python', '#'],
		['shell', '#'],
		['lua', '---'],
		['ahk', ';']
	]) {
		const source = box.read(OUT[name]);
		assert.ok(
			source.includes(
				`${mark} AUTO-GENERATED from manifest/paths.json and manifest/products.json.\n` +
					`${mark} DO NOT EDIT BY HAND — run \`node ${SCRIPT}\` to refresh.\n`
			),
			name
		);
	}
	assert.ok(
		box
			.read(OUT.shell)
			.includes(
				`\n# Source after a marker walk (repo_root.sh): every root and anchor\n` +
					'# as P_<ID>, repository-relative, and every current product name as\n' +
					'# PRODUCT_<PRODUCT>_<FIELD>.\n\n'
			)
	);
	// One entry per line, so a moved folder diffs as one line.
	assert.ok(box.read(OUT.python).includes('\n    "app": "app",\n    "kit": "kit",\n'));
	assert.ok(box.read(OUT.lua).includes('\n\t\t["app"] = "app",\n\t\t["kit"] = "kit",\n'));
});

test('a table at the very start of the reference page is replaced', (t) => {
	const { box } = generate(t, { docs: `${BEGIN}\n${END}\n` });
	assert.ok(box.read(OUT.docs).startsWith(`${BEGIN}\n\n| Id `));
});

test('requiring the generator names its outputs and writes nothing', (t) => {
	const box = fixture(t);
	assert.deepEqual(require(box.abs(SCRIPT)).OUTPUTS, OUT);
	assert.equal(box.exists(OUT.python), false);
});

// ===============================
// ===============================
// ======= 3/ Refusals ===========
// ===============================
// ===============================

for (const [name, value] of [
	['a double quote', 'a"b'],
	['a backslash', 'a\\b'],
	['a newline', 'a\nb']
])
	test(`a product name holding ${name} is refused`, (t) => {
		const bad = products();
		bad.products.lab.current.display = value;
		const box = fixture(t, { products: bad });
		const run = box.run(SCRIPT);
		assert.notEqual(run.status, 0);
		assert.ok(run.stderr.includes(`Unquotable manifest value: ${value}`));
		assert.equal(box.exists(OUT.python), false);
	});

for (const [name, docs] of [
	['no opening marker', `x\n${END}\n`],
	['no closing marker', `${BEGIN}\nx\n`],
	['reversed markers', `${END}\n${BEGIN}\n`]
])
	test(`a reference page with ${name} is refused and left as it was`, (t) => {
		const box = fixture(t, { docs });
		const run = box.run(SCRIPT);
		assert.notEqual(run.status, 0);
		assert.match(run.stderr, /repo-paths\.md lacks the generated table markers\./);
		assert.equal(box.read(OUT.docs), docs);
	});
