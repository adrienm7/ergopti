// tools/test/test-module-tree-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of The Module Tree
 * DESCRIPTION:
 * Which module may read another, the sections of a module README, and the
 * folders a module and the repository root may hold, on planted modules and
 * trees: each allowed form beside the forms it must refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const graphs = require('../lib/modules/module-graph.cjs');
const readmes = require('../lib/modules/module-readme.cjs');
const structure = require('../lib/modules/module-structure.cjs');

const PACKAGES = repoPaths.rel('packages');
// The template's folders and a hop between modules; spelled once, as the
// repository root has folders of these names too.
const SRC = 'src';
const MODULE_DOCS = 'docs';
const UP = '..';
const text = (...lines) => lines.join('\n');

// ==============================
// ======= 1/ The graph =======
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
for (const names of ['abcz', 'zcba', 'bcaz'])
	assert.deepEqual(
		cycles(names, 'az za bc cb'),
		[
			['a', 'z'],
			['b', 'c']
		],
		`cycles go by their first module, from ${names}`
	);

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
// ======= 2/ READMEs =======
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
// ======= 3/ The folders =======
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
const ROOT_FILES = structure.ROOT_FILES.join(', ');
const TEST_SIDES = 'common, windows, macos, linux, web, android, ios';
const SIDES = `${TEST_SIDES}, node`;
const OWN = [
	['x/a', `x/: unknown folder (allowed: ${ROOT_DIRS})`],
	['x', `x: unknown file (allowed: ${ROOT_FILES})`],
	[`${SRC}/x/a`, `${SRC}/x/: unknown folder (allowed: ${SIDES})`],
	[`${SRC}/a`, `${SRC}/a: unknown file (allowed: none)`],
	['tests/x/a', `tests/x/: unknown folder (allowed: ${TEST_SIDES})`],
	['tests/web/x/a', 'tests/web/x/: unknown folder (allowed: unit, integration, e2e)'],
	['tests/web/a', 'tests/web/a: unknown file (allowed: none)'],
	['catalog/x/a', 'catalog/x/: unknown folder (allowed: common, languages, platforms)'],
	['catalog/a', 'catalog/a: unknown file (allowed: defaults.toml)'],
	[
		'catalog/platforms/x/a',
		'catalog/platforms/x/: unknown folder (allowed: windows, macos, linux, web, android, ios)'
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
		`${DIR}/platforms/x/: unknown folder (allowed: windows, macos, linux, web, android, ios)`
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
	assert.deepEqual(
		structural(['catalog/module.json', 'catalog/zz/a']),
		[],
		'a catalogue with its own module.json is not judged by the outer module'
	);
	assert.deepEqual(
		structural(['extra/module.json', `extra/${SRC}/web/a`], {
			modules: [outer, { dir: `${DIR}/extra`, kind: 'package' }]
		}),
		[],
		'the outer module does not answer for the files of an inner one'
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
	`${PACKAGES}/far/: unknown folder; a package lives in analysis, core, features, layout, services`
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
		`${PACKAGES}/far/: unknown folder; a package lives in analysis, core, features, layout, services`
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

console.log('module tree rules: ok');
