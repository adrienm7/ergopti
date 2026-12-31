// tools/test/test-module-registry-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of The Module Registry
 * DESCRIPTION:
 * The messages and the bounds behind the module gates, on planted modules: the
 * schema validator, the place a folder gives a module and the breaches of the
 * template. The gates themselves run on the real tree, which breaks no rule, so
 * what each rule still refuses, and in which words, is held here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const template = require('../lib/modules/module-template.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const PACKAGES = repoPaths.rel('packages');
const { SCHEMA_REL } = modules;
// The template's folders and a hop between modules; spelled once, as the
// repository root has folders of these names too.
const SRC = 'src';
assert.equal(modules.DEFAULT_ENTRY, `${SRC}/common/index.js`);
assert.equal(SCHEMA_REL, 'manifest/module.schema.json');
const text = (...lines) => lines.join('\n');

// ==============================
// ======= 1/ The schema =======
// ==============================

const violations = (value, schema) => modules.validateManifest(value, schema);
const SCHEMAS = [
	[{ type: 'object' }, {}, []],
	[{ type: 'object' }, [], ['(root): must be of type object']],
	[{ type: 'object' }, null, ['(root): must be of type object']],
	[{ type: 'null' }, null, []],
	[{ type: 'array' }, [], []],
	[{ type: 'integer' }, 3, []],
	[{ type: 'integer' }, 3.5, ['(root): must be of type integer']],
	[{ type: 'number' }, 3, []],
	[{ type: 'number' }, 3.5, []],
	[{ type: 'number' }, '3', ['(root): must be of type number']],
	[{ type: 'string' }, 3, ['(root): must be of type string']],
	[{ type: 'boolean' }, false, []],
	[{ const: 1 }, 1, []],
	[{ const: 'a' }, 'b', ['(root): must be "a"']],
	[{ const: undefined }, 1, ['(root): must be undefined']],
	[{ enum: ['a', 'b'] }, 'b', []],
	[{ enum: ['a', 'b'] }, 'c', ['(root): must be one of a, b']],
	[{ minLength: 2 }, 'ab', []],
	[{ minLength: 2 }, 'a', ['(root): must hold at least 2 characters']],
	[{ minLength: 2 }, 3, []],
	[{ pattern: '^a$' }, 3, []],
	[{ minLength: 2 }, [], []],
	[{ pattern: 'a' }, 'a', []],
	[{ minItems: 1 }, {}, []],
	[{ minItems: 1 }, '', []],
	[{ pattern: '^a$' }, 'a', []],
	[{ pattern: '^\\p{L}$' }, 'é', []],
	[{ pattern: '^a$' }, 'b', ['(root): must match ^a$']],
	[{ type: 'string', minLength: 2 }, 3, ['(root): must be of type string']],
	[{ minItems: 1 }, [1], []],
	[{ minItems: 1 }, [], ['(root): must hold at least 1 items']],
	[{ minItems: 1 }, 'a', []],
	[
		{ items: { type: 'string' } },
		['a', 1, 'b', 2],
		['/1: must be of type string', '/3: must be of type string']
	],
	[{ items: { type: 'string' } }, { 0: 1 }, []],
	[{ required: ['a', 'b'] }, { b: 1 }, ['(root): missing « a »']],
	[{ required: ['toString'] }, {}, ['(root): missing « toString »']],
	[{ required: ['a'] }, 'text', []],
	[
		{ properties: { a: { properties: { b: { const: 1 } } } } },
		{ a: { b: 2 }, c: 3 },
		['/a/b: must be 1']
	],
	[
		{ properties: { a: {} }, additionalProperties: false },
		{ a: 1, c: 3 },
		['(root): unknown key « c »']
	],
	[{ additionalProperties: false }, { toString: 1 }, ['(root): unknown key « toString »']],
	[{ additionalProperties: true }, { c: 3 }, []],
	[{ oneOf: [{ const: 1 }, { type: 'string' }] }, 'a', []],
	[{ oneOf: [{ const: 1 }, { type: 'string' }] }, 2, ['(root): matches 0 of the allowed forms']],
	[{ oneOf: [{ const: 1 }, { type: 'integer' }] }, 1, ['(root): matches 2 of the allowed forms']],
	[{ $ref: '#/$defs/x/y', $defs: { x: { y: { const: 1 } } } }, 2, ['(root): must be 1']],
	[
		{
			$schema: '',
			$comment: '',
			title: '',
			description: '',
			properties: { a: { $ref: '#/$defs/x' } },
			$defs: { x: { items: { const: 1 } } }
		},
		{ a: [1, 2] },
		['/a/1: must be 1']
	]
];
for (const [schema, value, expected] of SCHEMAS)
	assert.deepEqual(violations(value, schema), expected, JSON.stringify([schema, value]));
for (const [schema, message] of [
	[{ maxLength: 3 }, 'unsupported keyword « maxLength »'],
	[{ $ref: 'other.json' }, 'unsupported $ref « other.json »'],
	[{ $ref: '#/$defs/x', $defs: {} }, 'unresolved $ref « #/$defs/x »']
])
	assert.throws(() => violations('a', schema), { message: `${SCHEMA_REL}: ${message}` });

// ==============================
// ======= 2/ The registry =======
// ==============================

const place = (kind, group = null, parent = null) => ({ kind, group, parent });
const LOCATIONS = {
	'apps/a': place('app'),
	'apps/a/b': null,
	apps: null,
	'other/a': null,
	[`${PACKAGES}/features/a`]: place('package', 'features'),
	[`${PACKAGES}/analysis/a`]: place('package', 'analysis'),
	[`${PACKAGES}/layout/a`]: place('package', 'layout'),
	[`${PACKAGES}/services/a`]: place('package', 'services'),
	[`${PACKAGES}/misc/a`]: null,
	[`${PACKAGES}/features`]: null,
	[`${PACKAGES}/features/a/b`]: null,
	'other/features/a': null,
	'apps/a/catalog': place('catalog', null, 'apps/a'),
	[`${PACKAGES}/features/a/catalog`]: place('catalog', 'features', `${PACKAGES}/features/a`),
	[`${PACKAGES}/features/a/catalog/catalog`]: null,
	[`${PACKAGES}/features/a/web`]: place('package', 'features', `${PACKAGES}/features/a`),
	[`${PACKAGES}/features/a/web/web`]: null,
	[`${PACKAGES}/features/a/web/catalog`]: place(
		'catalog',
		'features',
		`${PACKAGES}/features/a/web`
	),
	'apps/a/web': null,
	'other/a/catalog': null,
	catalog: null
};
for (const [dir, expected] of Object.entries(LOCATIONS))
	assert.deepEqual(modules.locationOf(dir), expected, dir);

const OPEN = { type: 'object' };
/** Validates planted modules: { dir: [manifest, files, package.json text] }. */
function validate(planted, schema = OPEN) {
	const files = new Set();
	const packages = {};
	const sources = Object.entries(planted).map(([dir, [manifest, own, pkg]]) => {
		for (const file of own) files.add(`${dir}/${file}`);
		packages[`${dir}/package.json`] = pkg === undefined ? null : pkg;
		return {
			dir,
			manifest: typeof manifest === 'string' ? manifest : JSON.stringify(manifest),
			files
		};
	});
	return modules.validateModules(sources, { schema, readPackage: (rel) => packages[rel] });
}
const manifest = (name, kind, extra) => ({
	name,
	kind,
	description: `About ${name}`,
	entry: 'e.js',
	test: 't',
	platforms: { web: true },
	...extra
});
const FILES = ['e.js', 'README.md'];
const GO = `${SRC}/linux/go.lua`;
const pkg = (name) => JSON.stringify({ name: `@ergopti/${name}` });
const where = [
	{ task: 'one', path: 'e.js' },
	{ task: 'two', path: 'data' }
];
assert.deepEqual(
	validate({
		'apps/zz': [manifest('zz', 'app'), FILES, pkg('zz')],
		[`${PACKAGES}/features/aa`]: [
			manifest('aa', 'package', { where }),
			[...FILES, 'data/a.json'],
			pkg('aa')
		],
		'apps/mm': [manifest('mm', 'app'), FILES, pkg('mm')]
	}),
	[
		{
			name: 'aa',
			dir: `${PACKAGES}/features/aa`,
			kind: 'package',
			group: 'features',
			parent: null,
			packageName: '@ergopti/aa',
			description: 'About aa',
			entry: 'e.js',
			test: 't',
			platforms: { web: true },
			programs: [],
			starts: {},
			where
		},
		...['mm', 'zz'].map((name) => ({
			name,
			dir: `apps/${name}`,
			kind: 'app',
			group: null,
			parent: null,
			packageName: `@ergopti/${name}`,
			description: `About ${name}`,
			entry: 'e.js',
			test: 't',
			platforms: { web: true },
			programs: [],
			starts: {},
			where: []
		}))
	]
);
// An application names the file each system starts; a package is imported, and has an index.
assert.deepEqual(
	validate({
		'apps/a': [manifest('a', 'app', { starts: { linux: GO } }), [...FILES, GO], pkg('a')]
	})[0].starts,
	{ linux: GO }
);
/** The refusals of planted modules. */
function refusals(planted, schema) {
	let message = '';
	assert.throws(
		() => validate(planted, schema),
		(error) => {
			message = error.message;
			return true;
		}
	);
	const [first, ...rest] = message.split('\n  ');
	assert.equal(first, 'invalid module manifests:');
	return rest;
}
for (const [starts, folder, kind, expected] of [
	[{ linux: GO }, `${PACKAGES}/features/a`, 'package', 'only an application has « starts »'],
	[{ macos: GO }, 'apps/a', 'app', `macos starts « ${GO} », which is no file of its own folder`],
	[
		{ linux: `${SRC}/linux/no.lua` },
		'apps/a',
		'app',
		`linux starts « ${SRC}/linux/no.lua », which is no file of its own folder`
	]
])
	assert.deepEqual(
		refusals({ [folder]: [manifest('a', kind, { starts }), [...FILES, GO], pkg('a')] }),
		[`${folder}/module.json: ${expected}`]
	);
const single = (...module) => refusals({ 'apps/a': module });
assert.deepEqual(
	refusals({
		'apps/a': [manifest('b', 'package', { where }), [], pkg('a')],
		'apps/a/catalog': [manifest('catalog', 'catalog'), FILES, pkg('catalog')],
		'apps/b': [manifest('b', 'app'), FILES],
		'far/c': [manifest('c', 'app'), FILES, pkg('c')]
	}),
	[
		'apps/a/module.json: kind « package » but its folder makes it « app »',
		'apps/a/module.json: name « b » must be « a »',
		'apps/a/module.json: entry « e.js » does not exist',
		'apps/a/module.json: the module has no README.md',
		'apps/a/package.json: name « @ergopti/a » must be « @ergopti/b »',
		'apps/a/module.json: where path « e.js » does not exist',
		'apps/a/module.json: where path « data » does not exist',
		'apps/a/catalog/module.json: name « catalog » must be « a-catalog »',
		'apps/b/module.json: name « b » is also declared by apps/a/module.json',
		'apps/b/module.json: the module has no package.json',
		`far/c/module.json: a module lives at apps/<name>, ${PACKAGES}/<analysis|core|features|layout|services>/<name>, <module>/catalog or <package>/web`
	]
);
assert.match(single('{', FILES, pkg('a'))[0], /^apps\/a\/module\.json: invalid JSON \(.+\)$/);
assert.equal(single('{', FILES, pkg('a')).length, 1);
{
	const problems = single(manifest('a', 'app'), FILES, '{');
	assert.equal(problems.length, 1);
	assert.match(problems[0], /^apps\/a\/package\.json: invalid JSON \(.+\)$/);
}
assert.deepEqual(
	refusals({ 'apps/a': [{ name: 'a' }, [], undefined] }, { required: ['kind', 'entry'] }),
	['apps/a/module.json: (root): missing « kind »', 'apps/a/module.json: (root): missing « entry »'],
	'a manifest the schema refuses is judged no further'
);
assert.deepEqual(
	single(
		manifest('a', 'app', { where: [{ task: 'x', path: 'dat' }] }),
		[...FILES, 'data/a'],
		pkg('a')
	),
	['apps/a/module.json: where path « dat » does not exist'],
	'a recipe names a whole file or folder'
);

{
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-modules-'));
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), content);
	};
	const git = (...args) =>
		execFileSync('git', args, { cwd: root, env: isolatedGitEnv(process.env), stdio: 'pipe' });
	try {
		write(SCHEMA_REL, JSON.stringify(OPEN));
		write('apps/a/module.json', JSON.stringify(manifest('a', 'app')));
		write('apps/a/e.js', '');
		write('apps/a/README.md', '');
		write('apps/a/package.json', pkg('a'));
		write('apps/a/not-module.json', '{');
		write('apps/a/gone.js', '');
		write('.gitignore', 'ignored\n');
		git('init', '-q');
		git('add', '.');
		write('apps/a/new.js', '');
		write('ignored', '');
		fs.rmSync(path.join(root, 'apps/a/gone.js'));
		assert.deepEqual(
			modules.repositoryFiles(root).sort(),
			[
				'.gitignore',
				'apps/a/README.md',
				'apps/a/e.js',
				'apps/a/module.json',
				'apps/a/new.js',
				'apps/a/not-module.json',
				'apps/a/package.json',
				SCHEMA_REL
			].sort(),
			'a new file counts, a deleted and an ignored one do not'
		);
		assert.deepEqual(
			modules.loadModules(root).map((module) => module.dir),
			['apps/a']
		);
		assert.throws(
			() => modules.loadModules(root, ['apps/a/module.json', 'apps/a/e.js', 'apps/a/README.md']),
			/the module has no package\.json/,
			'a package.json outside the given files does not count'
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ==============================
// ======= 3/ The template =======
// ==============================

const CALLS = {
	'a.lua': {
		'io.open(a)': 'file or process I/O',
		'os.time()': 'operating system call',
		'hs.alert(a)': 'Hammerspoon call',
		'require("lfs")': 'native library',
		"require 'socket.http'": 'native library',
		'require("core.fs.adapters.x")': 'driver file-system module',
		'radio.open(a)': '',
		'x.hs.alert(a)': '',
		'aths.alert(a)': '',
		'(hs.alert(a))': 'Hammerspoon call',
		'require  "core.fs.engine.paths"': 'driver file-system module',
		'a() -- os.time()': '',
		'-- os.time()\nio.open(a)': 'file or process I/O'
	},
	'a.ts': {
		"import a from 'fs'": 'Node system module',
		'require("node:child_process")': 'Node system module',
		'process.env': 'process state',
		'x.process.env': '',
		'(document.a)': 'browser page call',
		'adocument.a': '',
		'import a from   "fs"': 'Node system module',
		'localStorage.a': 'browser page call',
		'navigator.a': 'browser page call',
		'/* process.env\n document.a */ b': '',
		'/* a */process.env': 'process state',
		'"http://a" + process.env': 'process state',
		'a // process.env': ''
	},
	'a.py': {
		'\n  from os import path': 'operating system module',
		'import tempfile': 'operating system module',
		'import osmium': '',
		'import   os': 'operating system module',
		'a = import os': '',
		'(open(a))': 'file I/O',
		'reopen(a)': '',
		'a.read_text()': 'file I/O',
		'a.write_bytes(b)': 'file I/O',
		'x # open(a)': ''
	},
	'a.toml': { 'os.time()': '' },
	'a.lua.toml': { 'os.time()': '' },
	'a.js.map': { 'process.env': '' },
	'a.py.toml': { 'open(a)': '' }
};
for (const [file, cases] of Object.entries(CALLS))
	for (const [source, kind] of Object.entries(cases))
		assert.deepEqual(template.impureCalls(file, source), kind ? [kind] : [], `${file}: ${source}`);
for (const file of ['a.cjs', 'a.js', 'a.mjs', 'a.tsx'])
	assert.deepEqual(template.impureCalls(file, 'process.env'), ['process state'], file);

const everywhere = { windows: true, macos: true, linux: true, web: true };
const breach = (key, detail) => ({ key: `m/${key}`, detail });
assert.deepEqual(
	template.purity(
		{ dir: 'm' },
		['m/src/common/a.lua', 'm/src/common/b.lua', 'm/src/commons/a.lua', 'm/src/web/a.lua'],
		(file) => (file.endsWith('b.lua') ? '' : 'os.time() io.open(a)')
	),
	[breach(`${SRC}/common/a.lua`, 'file or process I/O, operating system call')]
);
const parity = (files, platforms = everywhere) => template.parity({ dir: 'm', platforms }, files);
assert.deepEqual(parity(['m/src/macos/a']), [
	breach(`${SRC}/windows`, 'nothing runs on windows'),
	breach(`${SRC}/linux`, 'nothing runs on linux'),
	breach(`${SRC}/web`, 'nothing runs on web')
]);
for (const folder of [`${SRC}/common`, `${SRC}/web`, 'catalog', 'common', 'languages', 'platforms'])
	assert.deepEqual(parity([`m/${folder}/a`]), [], `${folder} serves every platform`);
assert.deepEqual(parity(['m/src/a', 'm/catalogue/a']).length, 4);
assert.deepEqual(
	parity(['m/src/common/a', 'm/src/linux/a'], { ...everywhere, linux: 'A reason.', web: 'One.' }),
	[breach(`${SRC}/linux`, 'module.json excuses linux')]
);

const entries = (files, mounted = []) => template.entry({ dir: 'm' }, files, new Set(mounted));
assert.deepEqual(entries(['m/src/common/a.js', 'm/src/web/a.js', 'm/src/web/index.js']), [
	breach(`${SRC}/common`, 'no index file')
]);
assert.deepEqual(entries(['m/src/linux/a.json', 'm/src/linux/b.js'], ['m/src/linux/b.js']), []);
assert.deepEqual(entries(['m/src/linux/deep/index.js']).length, 1, 'the index of a deeper folder');
for (const extension of [
	...['ahk', 'c', 'cjs', 'js', 'lua', 'mjs', 'py', 'sh', 'swift', 'ts', 'tsx', 'ps1']
])
	assert.equal(entries([`m/src/macos/a.${extension}`]).length, 1, extension);

assert.deepEqual(
	template.generated(
		['m/_generated/a', 'm/_generated/b', 'm/c', 'm/d', 'm/_generated.js'],
		new Set(['m/_generated/a', 'm/c']),
		() => false
	),
	[breach('_generated/b', 'no generator writes it'), breach('c', 'generated outside _generated/')]
);
assert.deepEqual(
	template.generated(['m/public/c', 'm/d'], new Set(['m/public/c', 'm/d']), (file) =>
		file.startsWith('m/public/')
	),
	[breach('d', 'generated outside _generated/')]
);

const runs = (programs) => ({ dir: 'm', programs });
const impure = () => 'import os';
const python = ['m/src/common/a.py', 'm/src/common/a.pyx/b.py', 'm/src/linux/b.py'];
assert.deepEqual(
	template.purity(runs([`${SRC}/common/a.py`]), python, impure).map(({ key }) => key),
	[python[1]]
);
assert.deepEqual(template.entry(runs([`${SRC}/linux`, `${SRC}/common`]), python, new Set()), []);
assert.deepEqual(
	template.programs(
		runs([`${SRC}/linux/b.py`, `${SRC}/common`, `${SRC}/macos`]),
		python,
		impure,
		new Set()
	),
	[breach(`${SRC}/macos`, 'no rule needs it declared as a program')]
);
assert.deepEqual(template.programs({ dir: 'm' }, python, impure, new Set()), []);
assert.deepEqual(
	template.entry({ dir: 'm', entry: `${SRC}/web/app.html` }, ['m/src/web/a.js'], new Set()),
	[]
);

console.log('module registry rules: ok');
