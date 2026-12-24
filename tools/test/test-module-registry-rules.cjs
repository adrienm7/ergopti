// tools/test/test-module-registry-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of The Module Registry
 * DESCRIPTION:
 * The messages and the bounds behind the module gates, on planted modules: the
 * schema validator, the place a folder gives a module, the dependency graph,
 * the README sections, the template's folders and its breaches. The gates
 * themselves run on the real tree, which breaks no rule, so what each rule
 * still refuses, and in which words, is held here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules.cjs');
const graphs = require('../lib/module-graph.cjs');
const readmes = require('../lib/module-readme.cjs');
const structure = require('../lib/module-structure.cjs');
const template = require('../lib/module-template.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const PACKAGES = repoPaths.rel('packages');
const { SCHEMA_REL } = modules;
// The template's folders and a hop between modules; spelled once, as the
// repository root has folders of these names too.
const SRC = 'src';
const MODULE_DOCS = 'docs';
const UP = '..';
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
			where: []
		}))
	]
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
		`far/c/module.json: a module lives at apps/<name>, ${PACKAGES}/<analysis|features|layout|services>/<name> or <module>/catalog`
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
// ======= 3/ The graph =======
// ==============================

const node = (name, dir = `m/${name}`, kind = 'package') => ({
	name,
	kind,
	dir,
	packageName: `@ergopti/${name}`
});
/** The edges of planted files, as « from>to file spec ». */
const edges = (registry, files) =>
	graphs
		.buildGraph(registry, Object.keys(files), (rel) => files[rel])
		.edges.map((edge) => `${edge.from}>${edge.to} ${edge.file} ${edge.spec}`);
const REGISTRY = ['c', 'a', 'b'].map((name) => node(name));
const IMPORTS = {
	"require('@ergopti/b')": '@ergopti/b',
	'require( "@ergopti/b/deep/x.js" )': '@ergopti/b/deep/x.js',
	"import  ( '@ergopti/b' )": '@ergopti/b',
	"import('@ergopti/b')": '@ergopti/b',
	"import x from   '@ergopti/b'": '@ergopti/b',
	"import   '@ergopti/b'": '@ergopti/b',
	"export * from '../b/x.js'": '../b/x.js',
	[`require('./deep/${UP}/${UP}/b')`]: `./deep/${UP}/${UP}/b`,
	"require('@ergopti/bb')": null,
	"require('@other/b')": null,
	"require('m/b/x.js')": null,
	"require('../bb/x.js')": null,
	"require('./x.js')": null,
	[`require('x/${UP}/${UP}/b/x.js')`]: null,
	"require('@ergopti/a')": null,
	"xrequire('@ergopti/b')": null,
	'require(name)': null
};
for (const [source, spec] of Object.entries(IMPORTS))
	assert.deepEqual(
		edges(REGISTRY, { 'm/a/x.js': source }),
		spec ? [`a>b m/a/x.js ${spec}`] : [],
		source
	);
for (const extension of ['js', 'cjs', 'mjs', 'ts', 'svelte'])
	assert.equal(edges(REGISTRY, { [`m/a/x.${extension}`]: "require('@ergopti/b')" }).length, 1);
for (const name of ['x.json', 'x.js.txt', 'xjs'])
	assert.deepEqual(edges(REGISTRY, { [`m/a/${name}`]: "require('@ergopti/b')" }), []);
for (const field of ['dependencies', 'devDependencies', 'peerDependencies', 'optionalDependencies'])
	assert.deepEqual(
		edges(REGISTRY, {
			'm/a/package.json': JSON.stringify({ [field]: { '@ergopti/b': '*', left: '*' } }),
			'm/a/deep/package.json': JSON.stringify({ [field]: { '@ergopti/c': '*' } })
		}),
		['a>b m/a/package.json @ergopti/b'],
		field
	);
assert.deepEqual(
	edges(REGISTRY, {
		'm/c/x.js': "require('@ergopti/a')",
		'm/a/z.js': "require('@ergopti/b')",
		'm/a/b.js': "require('@ergopti/c');\nrequire('../b/one.js');\nrequire('@ergopti/b')",
		'far/x.js': "require('@ergopti/a')"
	}),
	['a>b m/a/b.js ../b/one.js', 'a>c m/a/b.js @ergopti/c', 'c>a m/c/x.js @ergopti/a'],
	'one edge per pair, from the first file in order'
);
const nested = [node('a'), node('a-catalog', 'm/a/catalog', 'catalog'), node('b')];
assert.deepEqual(edges(nested, { 'm/a/catalog/x.js': "require('../x.js')" }), [
	'a-catalog>a m/a/catalog/x.js ../x.js'
]);
assert.deepEqual(
	graphs.buildGraph(REGISTRY, [], () => '').nodes.map((module) => module.name),
	['a', 'b', 'c']
);
assert.equal(graphs.ownerOf(nested, 'm/b').name, 'b');
assert.equal(graphs.ownerOf(nested, 'm/bb/x'), null);

/** The cycles of a graph given as « ab bc ». */
const cycles = (names, pairs) =>
	graphs.findCycles({
		nodes: [...names].map((name) => ({ name })),
		edges: pairs
			.split(' ')
			.filter(Boolean)
			.map(([from, to]) => ({ from, to }))
	});
assert.deepEqual(cycles('abc', ''), []);
assert.deepEqual(cycles('abc', 'ab bc ac'), []);
assert.deepEqual(cycles('cba', 'cb ba ac'), [['a', 'b', 'c']]);
assert.deepEqual(cycles('dcba', 'dc cd ab ba db'), [
	['a', 'b'],
	['c', 'd']
]);
assert.deepEqual(cycles('abcd', 'ab bc cb cd'), [['b', 'c']]);
assert.deepEqual(cycles('abcd', 'ab bc bd cb da'), [['a', 'b', 'c', 'd']]);
assert.deepEqual(cycles('abc', 'ab ba ca'), [['a', 'b']]);
assert.deepEqual(cycles('bcde', 'bc cb de ed db'), [
	['b', 'c'],
	['d', 'e']
]);
assert.deepEqual(
	cycles('dcba', 'ab ba cd dc'),
	[
		['a', 'b'],
		['c', 'd']
	],
	'in the order of the names'
);
assert.deepEqual(cycles('abc', 'ab bc ca cb'), [['a', 'b', 'c']]);

const kinds = [node('app', 'm/app', 'app'), node('pkg'), node('cat', 'm/cat', 'catalog')];
const forbidden = (from, to) =>
	graphs.forbiddenEdges({ nodes: kinds, edges: [{ from, to }] }).map((refused) => refused.reason);
assert.match(forbidden('pkg', 'app')[0], /^a package never reads an app/);
for (const to of ['app', 'pkg', 'cat'])
	assert.match(forbidden('cat', to)[0], /^a catalog is data its engine reads/);
for (const [from, to] of ['app-pkg', 'app-cat', 'pkg-cat', 'pkg-pkg', 'app-app'].map((pair) =>
	pair.split('-')
))
	assert.deepEqual(forbidden(from, to), [], `${from} may read ${to}`);

// ==============================
// ======= 4/ READMEs =======
// ==============================

assert.equal(readmes.TEMPLATE_REL, repoPaths.rel('docs', 'templates/module-readme.md'));
assert.equal(
	readmes.readTemplate(),
	fs.readFileSync(path.join(repoPaths.REPO_ROOT, readmes.TEMPLATE_REL), 'utf8')
);
const MARKDOWN = text(
	'# Title',
	'##  One ',
	'```',
	'## no',
	'```',
	' ## no',
	'### no',
	'~~~md',
	'## no',
	'~~~',
	'text ```',
	'## Two'
);
assert.deepEqual(readmes.headings(MARKDOWN), ['One', 'Two']);
assert.deepEqual(readmes.requiredSections(MARKDOWN), ['One', 'Two']);
assert.deepEqual(readmes.requiredSections(), readmes.headings(readmes.readTemplate()));
assert.throws(() => readmes.requiredSections('# T'), {
	message: `${readmes.TEMPLATE_REL}: the template has no section`
});
const REQUIRED = ['One', 'Two'];
const READMES = [
	['## One\n## Two', []],
	['## Zero\n## One\n## Between\n## Two', []],
	['## Two\n## One', ['the sections must follow the template order: One, Two']],
	['## One\n## Two\n## One', ['the sections must follow the template order: One, Two']],
	['## Two', ['missing the « ## One » section']],
	['', ['missing the « ## One » section', 'missing the « ## Two » section']]
];
for (const [readme, expected] of READMES)
	assert.deepEqual(readmes.checkReadme(readme, REQUIRED), expected, readme);
const TEMPLATE = '<!-- here -->\n{{name}} and {{name}}, {{Kept}}\n<!-- there -->\n';
assert.equal(
	readmes.renderReadme('a/R.md', { name: 'x' }, TEMPLATE),
	'<!-- a/R.md -->\nx and x, {{Kept}}\n<!-- there -->\n'
);
assert.equal(readmes.renderReadme('a', {}, 'a\n<!-- b -->\n'), 'a\n<!-- b -->\n');
assert.throws(() => readmes.renderReadme('a', { other: 'x' }, TEMPLATE), {
	message: `${readmes.TEMPLATE_REL}: no value for {{name}}`
});

// ==============================
// ======= 5/ The folders =======
// ==============================

assert.deepEqual(structure.childrenOf(['a/b.js', 'a/c/d.js', 'a/c/e.js', 'ab/f.js', 'g'], 'a'), {
	dirs: new Set(['c']),
	files: new Set(['b.js'])
});
assert.deepEqual(structure.childrenOf(['a/b.js', 'g'], ''), {
	dirs: new Set(['a']),
	files: new Set(['g'])
});

const DIR = `${PACKAGES}/features/zz`;
const RESOLVED = {
	packages: PACKAGES,
	gone: 'gone/deep',
	app: 'apps/zz-app',
	old: `${PACKAGES}/old`
};
const BASE = [repoPaths.MANIFEST_REL, `${PACKAGES}/README.md`];
/** The refusals of a planted tree; its module files are given below its folder. */
function structural(own, { more = [], kind = 'package', ...input } = {}) {
	return structure.checkStructure({
		files: [...BASE, ...own.map((file) => `${DIR}/${file}`), ...more],
		modules: [{ dir: DIR, kind }],
		legacy: [],
		resolve: (id) => RESOLVED[id] ?? repoPaths.rel(id),
		...input
	});
}
const ROOT_DIRS = '_generated, catalog, docs, locales, schema, src, tests';
const ROOT_FILES = 'CHANGELOG.md, README.md, competitors.json, module.json, package.json';
const SIDES = 'common, windows, macos, linux, web';
const OWN = [
	['x/a', `x/: unknown folder (allowed: ${ROOT_DIRS})`],
	['x', `x: unknown file (allowed: ${ROOT_FILES})`],
	[`${SRC}/x/a`, `${SRC}/x/: unknown folder (allowed: ${SIDES})`],
	[`${SRC}/a`, `${SRC}/a: unknown file (allowed: none)`],
	['tests/x/a', `tests/x/: unknown folder (allowed: ${SIDES})`],
	['tests/web/x/a', 'tests/web/x/: unknown folder (allowed: unit, integration, e2e)'],
	['tests/web/a', 'tests/web/a: unknown file (allowed: none)'],
	['catalog/x/a', 'catalog/x/: unknown folder (allowed: common, languages, platforms)'],
	['catalog/a', 'catalog/a: unknown file (allowed: defaults.toml)'],
	[
		'catalog/platforms/x/a',
		'catalog/platforms/x/: unknown folder (allowed: windows, macos, linux, web)'
	],
	['catalog/platforms/a', 'catalog/platforms/a: unknown file (allowed: none)'],
	[`${SRC}/web/core/a`, `${SRC}/web/core/: a shared folder is named common, never core`],
	[`${SRC}/web/a/core/b/core/c`, `${SRC}/web/a/core/: a shared folder is named common, never core`],
	['readme.md', `readme.md: unknown file (allowed: ${ROOT_FILES})`],
	['competitors.fra.json', `competitors.fra.json: unknown file (allowed: ${ROOT_FILES})`],
	['my-README.fr.md', `my-README.fr.md: unknown file (allowed: ${ROOT_FILES})`],
	['README.fr.md.bak', `README.fr.md.bak: unknown file (allowed: ${ROOT_FILES})`],
	['competitors.f.json', `competitors.f.json: unknown file (allowed: ${ROOT_FILES})`],
	['old-tsconfig.json', `old-tsconfig.json: unknown file (allowed: ${ROOT_FILES})`],
	['vite.config.json', `vite.config.json: unknown file (allowed: ${ROOT_FILES})`]
];
for (const [file, message] of OWN)
	assert.deepEqual(structural([file]), [`${DIR}/${message}`], file);
assert.deepEqual(structural([`${SRC}/web/core/a`, `${SRC}/web/core/b`]).length, 1, 'a folder once');
for (const file of [
	...[`${SRC}/web/core`, `${SRC}/web/core.js`, 'vite.config.js', 'vite.config.cjs', 'README.fr.md'],
	'competitors.fr.json',
	...[
		'_generated/any/a',
		`${MODULE_DOCS}/any/a`,
		'locales/a',
		'schema/any/a',
		'catalog/common/any/a'
	],
	...['competitors.json', 'catalog/defaults.toml', 'tests/linux/unit/any/a']
])
	assert.deepEqual(structural([file]), [], file);
assert.deepEqual(
	structural(
		['common/a', 'languages/a', 'defaults.toml', 'locales/a', 'schema/a', '_generated/a'],
		{
			kind: 'catalog'
		}
	),
	[]
);
assert.deepEqual(
	structural([`${SRC}/web/a`, 'platforms/x/a', `${MODULE_DOCS}/a`], { kind: 'catalog' }),
	[
		`${DIR}/${SRC}/: unknown folder (allowed: _generated, common, languages, platforms, locales, schema)`,
		`${DIR}/docs/: unknown folder (allowed: _generated, common, languages, platforms, locales, schema)`,
		`${DIR}/platforms/x/: unknown folder (allowed: windows, macos, linux, web)`
	]
);
{
	const [outer, inner] = [
		{ dir: DIR, kind: 'package' },
		{ dir: `${DIR}/catalog`, kind: 'catalog' }
	];
	assert.deepEqual(
		structural(['catalog/module.json', 'catalog/schema/a', 'module.json'], {
			modules: [outer, inner]
		}),
		[],
		'a nested module answers to its own shape alone'
	);
	assert.deepEqual(
		structural(['catalog/module.json', 'catalog/zz/a'], { modules: [outer, inner] }).length,
		1
	);
}

const root = (more, input) => structural([], { more, ...input });
assert.deepEqual(root(['far/a']), [
	`far/: unknown folder at the repository root; new code goes under apps/ or ${PACKAGES}/<group>/`
]);
for (const folder of [
	...['apps', 'manifest', '.changeset', '.claude', '.husky', '.signpath', '.vscode', '.zed'],
	...['agents', 'docs', 'github', 'packages', 'tools'].map((id) => repoPaths.rel(id))
])
	assert.deepEqual(root([`${folder}/a`]), [], folder);
assert.deepEqual(root([`${PACKAGES}/far/a`]), [
	`${PACKAGES}/far/: unknown folder; a package lives in analysis, features, layout, services`
]);
assert.deepEqual(root(['apps/far/a']), [
	'apps/far/: every app folder is a module with a module.json'
]);
assert.deepEqual(root(['apps/a']), [], 'a file of apps/ is no app');

const GONE = 'no longer exists: remove it from the legacy list';
assert.deepEqual(root(['gone/deep/a'], { legacy: ['gone'] }), []);
assert.deepEqual(root(['gone/deep/a'], { legacy: ['gone/deep'] }), [], 'a path stands for itself');
assert.deepEqual(root([], { legacy: ['gone'] }), [`legacy « gone » (gone/deep) ${GONE}`]);
assert.deepEqual(root([`${PACKAGES}/old/a`], { legacy: ['old'] }), []);
assert.deepEqual(root([], { legacy: ['old'] }), [`legacy « old » (${PACKAGES}/old) ${GONE}`]);
assert.deepEqual(root(['apps/zz-app/x/a'], { legacy: ['app'] }), []);
assert.deepEqual(root([], { legacy: ['app'] }), [`legacy « app » (apps/zz-app) ${GONE}`]);
assert.deepEqual(root([`${PACKAGES}/features/a`], { legacy: [`${PACKAGES}/features`] }), [
	`legacy « ${PACKAGES}/features » (${PACKAGES}/features) is already in the module tree: remove it from the legacy list`
]);
assert.deepEqual(
	root([`${PACKAGES}/far/deep/a`], { legacy: [`${PACKAGES}/far/deep`] }),
	[
		`legacy « ${PACKAGES}/far/deep » (${PACKAGES}/far/deep) is already in the module tree: remove it from the legacy list`,
		`${PACKAGES}/far/: unknown folder; a package lives in analysis, features, layout, services`
	],
	'only a folder right below the packages is a legacy package'
);
assert.deepEqual(root(['gone/deep/a', `${PACKAGES}/old/a`], { legacy: ['old', 'gone'] }), [
	'the legacy list of the paths manifest is not sorted'
]);
const mirrors = ['old/area/registry', 'old/other', 'far/x'];
assert.deepEqual(root(['old/area/registry/a', 'old/other/a'], { mirrors }), []);
assert.deepEqual(root(['old/area/registry/a', 'old/area/registry2/a'], { mirrors }), [
	'old/: holds old/area/registry2/a outside its remote-contract mirrors (old/area/registry, old/other)'
]);
assert.deepEqual(
	structure.mirrorPaths({ remote_contracts: { a: { frozen: ['x', 'y'] }, b: { frozen: ['z'] } } }),
	['x', 'y', 'z']
);
assert.deepEqual(structure.mirrorPaths({}), []);
assert.deepEqual(structure.legacyIds({ legacy: ['b', 'a'] }), ['b', 'a']);
assert.throws(() => structure.legacyIds({}), {
	message: `${repoPaths.MANIFEST_REL}: missing the legacy list`
});

// ==============================
// ======= 6/ The template =======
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
		new Set(['m/_generated/a', 'm/c'])
	),
	[breach('_generated/b', 'no generator writes it'), breach('c', 'generated outside _generated/')]
);
assert.equal(template.ledgerKey({ name: 'n', dir: 'm' }, 'm/src/web/a'), 'n:web/a');
assert.equal(template.ledgerKey({ name: 'n', dir: 'm' }, 'm/srcs/a'), 'n:srcs/a');
const REASON = 'x'.repeat(20);
assert.deepEqual(
	template.judge(
		'rule',
		[
			{ key: 'a', detail: 'd' },
			{ key: 'b', detail: 'e' },
			{ key: 'toString', detail: 'f' }
		],
		{
			b: REASON,
			c: REASON,
			b2: `${'x'.repeat(19)}    `,
			b3: 3
		}
	),
	[
		'rule: a: d',
		'rule: toString: f',
		'rule: c: no longer breaks the rule; remove it from the ledger',
		'rule: b2: no longer breaks the rule; remove it from the ledger',
		'rule: b3: no longer breaks the rule; remove it from the ledger',
		'rule: b2: the ledger gives no written reason',
		'rule: b3: the ledger gives no written reason'
	]
);

console.log('module registry rules: ok');
