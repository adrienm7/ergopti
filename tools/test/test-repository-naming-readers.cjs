// tools/test/test-repository-naming-readers.cjs

/**
 * ==============================================================================
 * MODULE: Readers Of The Path And Product Manifests
 * DESCRIPTION:
 * How a path id and a product name resolve, on planted manifests: templates and
 * their cycles, paths recorded before a move, former names and folders, and the
 * placeholders of user texts. Nearly every tool reads its paths here, so an
 * answer that is only right for today's manifest would break at the next move.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const paths = require('../lib/paths.cjs');
const products = require('../lib/product/products.cjs');

const { MANIFEST_REL, REPO_ROOT } = repoPaths;

// The application is the one with a shared anchor, wherever its anchors stand.
{
	const [owner, reader] = ['repo-paths', 'paths'].map((name) =>
		require.resolve(`../lib/${name}.cjs`)
	);
	const { exports: real } = require.cache[owner];
	const anchors = { 'zz.first': 'zz', ...real.manifest.anchors };
	delete require.cache[reader];
	require.cache[owner].exports = { ...real, manifest: { ...real.manifest, anchors } };
	try {
		assert.equal(require(reader).APP_REL, paths.APP_REL);
	} finally {
		require.cache[owner].exports = real;
		delete require.cache[reader];
	}
}

// ==============================
// ======= 1/ The root =======
// ==============================

{
	const temporary = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-root-')));
	try {
		const deep = path.join(temporary, 'repo', 'a', 'b');
		fs.mkdirSync(deep, { recursive: true });
		assert.throws(() => repoPaths.findRepoRoot(deep), {
			message: `No ${MANIFEST_REL} above ${deep}.`
		});
		const manifest = path.join(temporary, 'repo', ...MANIFEST_REL.split('/'));
		fs.mkdirSync(path.dirname(manifest), { recursive: true });
		fs.writeFileSync(manifest, '{}');
		const root = path.join(temporary, 'repo');
		for (const start of [root, path.join(root, 'a'), deep])
			assert.equal(repoPaths.findRepoRoot(start), root);
	} finally {
		fs.rmSync(temporary, { recursive: true, force: true });
	}
}
assert.equal(path.join(REPO_ROOT, repoPaths.rel('tools.test')), __dirname);

// The application is found by its shared anchor, not by the place of that anchor.
{
	const script = require.resolve('../lib/repo-paths.cjs');
	const { [script]: loaded } = require.cache;
	const { manifest } = repoPaths;
	const anchors = { 'zz.first': 'zz', ...manifest.anchors };
	const real = fs.readFileSync;
	fs.readFileSync = (file, ...rest) =>
		file === path.join(REPO_ROOT, MANIFEST_REL)
			? JSON.stringify({ ...manifest, anchors })
			: real(file, ...rest);
	delete require.cache[script];
	try {
		assert.equal(require(script).APP_ID, repoPaths.APP_ID);
		assert.equal(require(script).rel('zz.first'), 'zz', 'the planted manifest was read');
	} finally {
		fs.readFileSync = real;
		require.cache[script] = loaded;
	}
}

// ==============================
// ======= 2/ Path ids =======
// ==============================

const manifest = (anchors, roots = { root: 'a/b' }, schema = 1) => ({ schema, roots, anchors });
assert.deepEqual(
	repoPaths.resolveIds(
		manifest({ last: '{mid.x}/{root}', 'mid.x': '{root}/c', plain: 'd {not an id}' })
	),
	{ root: 'a/b', 'mid.x': 'a/b/c', last: 'a/b/c/a/b', plain: 'd {not an id}' }
);
const REFUSED = [
	[manifest({}, {}, 2), 'unsupported schema 2.'],
	[manifest({ root: 'c' }), '"root" is both a root and an anchor.'],
	[manifest({ a: '{gone}/b' }), 'unknown path id "gone".'],
	[manifest({ a: '{b}', b: '{c}', c: '{a}' }), 'template cycle a -> b -> c -> a.'],
	...['', 'a/', 'a\\b', 3, null].map((value) => [
		manifest({ a: value }),
		'"a" must be a non-empty POSIX path without a trailing slash.'
	])
];
for (const [refused, message] of REFUSED)
	assert.throws(() => repoPaths.resolveIds(refused), { message: `${MANIFEST_REL}: ${message}` });

const id = 'ergoptia.shared';
const place = repoPaths.ids[id];
assert.equal(repoPaths.rel(id), place);
assert.equal(repoPaths.rel(id, 'a', 'b.js'), `${place}/a/b.js`);
assert.equal(repoPaths.abs(id), path.join(REPO_ROOT, place));
assert.equal(repoPaths.abs(id, 'a', 'b.js'), path.join(REPO_ROOT, place, 'a', 'b.js'));
assert.equal(
	repoPaths.expand(`{${id}}/a and {${id}}, {not an id}`),
	`${place}/a and ${place}, {not an id}`
);
for (const ask of [() => repoPaths.rel('gone'), () => repoPaths.expand('{gone}')])
	assert.throws(ask, { message: `${MANIFEST_REL}: unknown path id "gone".` });

// ==============================
// ======= 3/ Moved paths =======
// ==============================

const formers = repoPaths.formerPaths(
	{ former: { one: 'old', two: ['old/deeper', 'x'] } },
	{ one: 'new/one', two: 'new/two' }
);
assert.deepEqual(formers, [
	{ old: 'old/deeper', now: 'new/two' },
	{ old: 'old', now: 'new/one' },
	{ old: 'x', now: 'new/two' }
]);
assert.deepEqual(repoPaths.formerPaths({}, {}), []);
const MOVED = {
	old: 'new/one',
	'old/a.js': 'new/one/a.js',
	'old/deeper/a.js': 'new/two/a.js',
	older: 'older',
	'a/old': 'a/old',
	'new/one/a.js': 'new/one/a.js'
};
for (const [file, now] of Object.entries(MOVED))
	assert.equal(repoPaths.currentPath(file, formers), now, file);
const twice = [
	{ old: 'a', now: 'b' },
	{ old: 'b', now: 'c/d' }
];
assert.equal(repoPaths.currentPath('a/x', twice), 'c/d/x', 'a place that moved again is followed');
const swapped = [
	{ old: 'a', now: 'b' },
	{ old: 'b', now: 'a' }
];
assert.equal(repoPaths.currentPath('a/x', swapped), 'a/x', 'two folders that swapped names end');
const retired = repoPaths.formerPaths(
	{ former: { live: 'old', gone: 'old/gone' } },
	{ live: 'new' }
);
assert.equal(repoPaths.currentPath('old/a', retired), 'new/a');
for (const file of ['old/gone', 'old/gone/a'])
	assert.equal(repoPaths.currentPath(file, retired), file, 'no place replaced it');
for (const { old, now } of repoPaths.formerPaths(repoPaths.manifest, repoPaths.ids)) {
	const at = repoPaths.currentPath(`${old}/a`);
	if (now === undefined) assert.equal(at, `${old}/a`);
	else assert.equal(at, repoPaths.currentPath(`${now}/a`), `${old}: a committed move`);
}

// ==============================
// ======= 4/ The application =======
// ==============================

const joined = (...segments) => path.join(REPO_ROOT, ...segments);
assert.equal(paths.SHARED_REL, place);
assert.equal(paths.SHARED_DIR, joined(place));
assert.equal(paths.shared('a', 'b.js'), joined(place, 'a', 'b.js'));
assert.equal(paths.sharedRel('a', 'b.js'), `${place}/a/b.js`);
assert.equal(paths.sharedRel(), place);
assert.equal(paths.APP_REL, repoPaths.rel(id.split('.')[0]));
assert.deepEqual([...paths.TREE_NAMES], ['_shared', 'windows', 'macos', 'extensions', 'linux']);
for (const [name, tree] of [
	['_shared', 'ergoptia.shared'],
	['windows', 'ergoptia.windows'],
	['macos', 'ergoptia.macos'],
	['extensions', 'ergoptia.extensions'],
	['linux', 'ergoptia.linux']
]) {
	assert.equal(paths.appPath(name), repoPaths.abs(tree));
	assert.equal(paths.appPath(name, 'a', 'b.js'), repoPaths.abs(tree, 'a', 'b.js'));
	assert.equal(paths.appPath(`${name}/a\\b.js`), repoPaths.abs(tree, 'a', 'b.js'));
}
assert.equal(paths.appPath('docs', 'a.md'), joined(paths.APP_REL, 'docs', 'a.md'));
assert.equal(paths.appPath('a/windows'), joined(paths.APP_REL, 'a', 'windows'));
assert.equal(paths.appPath(), joined(paths.APP_REL));
assert.equal(`${paths.TREES_REL}/${path.posix.basename(place)}`, place);
assert.equal(
	`${path.posix.dirname(paths.APP_REL)}/${paths.PACKAGE_TREES}`,
	paths.TREES_REL,
	'a package names the trees from the folder of the applications'
);
for (const rel of [paths.MENU_SOURCE_REL, paths.FEATURES_MANIFEST_REL])
	assert.ok(fs.statSync(paths.shared(rel)).isFile(), rel);

// ==============================
// ======= 5/ Product names =======
// ==============================

assert.equal(products.name('app', 'display'), products.manifest.products.app.current.display);
assert.throws(() => products.name('nope', 'display'), {
	message: `${products.MANIFEST_REL}: unknown product "nope".`
});
for (const field of ['nope', 'toString'])
	assert.throws(() => products.name('app', field), {
		message: `${products.MANIFEST_REL}: products.app has no "${field}".`
	});

{
	// The application's names, then those the project shares, the longest first.
	const { app, layout } = products.manifest.products;
	products.manifest.products.app = {
		current: { display: 'New+', file_stem: 'New+Win' },
		former: [{ display: 'Old' }, { display: 'Old', file_stem: 'Older' }]
	};
	products.manifest.products.layout = { current: { display: 'Layo.t', slug: 'none' } };
	try {
		assert.equal(products.brandSource(), '(?:New\\+Win|Layo\\.t|Older|New\\+|Old)');
	} finally {
		Object.assign(products.manifest.products, { app, layout });
	}
}
assert.ok(
	repoPaths.manifest.anchors[`${repoPaths.APP_ID}.shared`],
	'the anchor of the application'
);

const names = (values) => ({ current: values, former: [] });
const planted = {
	reverse_dns: { current: 'fr.x', former: ['com.x'] },
	products: {
		app: {
			current: {
				display: 'New',
				slug: 'new',
				file_stem: 'New',
				tarball_stem: 'new-app',
				folder: 'new',
				env_prefix: 'NEW'
			},
			former: [
				{ folder_only: true, file_stem: 'Kept', folder: 'kept' },
				{ display: 'Old+', slug: 'old', file_stem: 'OldPlus', folder: 'old' },
				{ display: 'Mid', folder: 'mid_app', env_prefix: 'MID' }
			]
		},
		lab: { current: { display: 'Lab' }, former: [{ display: 'Old Lab' }] },
		trainer: { current: { display: 'Trainer' }, former: [{ display: 'Old Trainer' }] }
	}
};
assert.deepEqual(
	products.spellings(planted).map(({ kind, literal, caseSensitive }) => {
		assert.equal(caseSensitive, true);
		return `${kind} ${literal}`;
	}),
	[
		'app.display New',
		'app.slug new',
		'app.tarball_stem new-app',
		'app.env_prefix NEW',
		'app.display Old+',
		'app.file_stem OldPlus',
		'app.slug old',
		'app.display Mid',
		'app.folder mid_app',
		'app.env_prefix MID',
		'reverse_dns fr.x',
		'reverse_dns com.x',
		'lab.display Lab',
		'lab.display Old Lab',
		'trainer.display Trainer',
		'trainer.display Old Trainer'
	]
);
assert.ok(products.spellings().length > 0);

/** The former folders of an application, as « file stem/folder ». */
const folders = (current, ...former) =>
	products
		.formerFolders({ products: { app: { current, former } } })
		.map((entry) => `${entry.file_stem}/${entry.folder}`);
const NOW = { file_stem: 'New', folder: 'new' };
assert.deepEqual(folders(NOW), []);
assert.deepEqual(
	folders(NOW, { file_stem: 'Kept', folder: 'kept' }, { folder: 'old' }, { file_stem: 'Mid' }),
	['Mid/new', 'Mid/old', 'Kept/kept'],
	'newest first, a missing field keeping the value of the entry after it'
);
assert.deepEqual(folders(NOW, { file_stem: 'Old' }, { display: 'x' }, { folder: 'x' }), [
	'New/x',
	'Old/x'
]);
assert.deepEqual(folders(NOW, { folder: 'x' }, { file_stem: 'Old' }, { folder: 'x' }), [
	'New/x',
	'Old/x'
]);
assert.deepEqual(folders(NOW, { file_stem: 'NEW', folder: 'New' }), [], 'one folder on Windows');
assert.deepEqual(folders(NOW, { file_stem: 'NEW', folder: 'x' }), ['NEW/x']);
for (const current of [{ folder: 'new' }, { file_stem: 'New' }])
	assert.throws(() => folders(current, { display: 'x' }), {
		message: `${products.MANIFEST_REL}: a former app entry has no folder name.`
	});
assert.ok(products.formerFolders().length > 0);

// ==============================
// ======= 6/ Placeholders =======
// ==============================

const placeholders = (table) =>
	products.textPlaceholders({
		products: { app: names({ display: 'New', empty: '', number: 3 }), bare: {} },
		text_placeholders: table
	});
assert.deepEqual(placeholders({ _comment: 'no.such', app_1: 'app.display' }), { app_1: 'New' });
for (const table of [undefined, null, 'app'])
	assert.throws(() => placeholders(table), {
		message: `${products.MANIFEST_REL}: text_placeholders is missing.`
	});
for (const name of ['App', '1app', '_app', 'my-app', 'app!', '!app'])
	assert.throws(() => placeholders({ [name]: 'app.display' }), {
		message: `${products.MANIFEST_REL}: text placeholder "${name}" is not snake_case.`
	});
for (const ref of ['app.gone', 'gone.display', 'bare.display', 'app', 'app.empty', 'app.number', 3])
	assert.throws(() => placeholders({ app: ref }), {
		message: `${products.MANIFEST_REL}: text placeholder "app" names no current ${ref}.`
	});

const VALUES = { app: 'New', app_2: 'Two' };
assert.equal(
	products.fillText('{@app}, {@app_2} and {@app}: {app} {@App} { @app}', VALUES),
	'New, Two and New: {app} {@App} { @app}'
);
for (const name of ['gone', 'constructor'])
	assert.throws(() => products.fillText(`a {@${name}}`, VALUES), {
		message: `Unknown product placeholder {@${name}}.`
	});
{
	const [[name, value]] = Object.entries(products.textPlaceholders());
	assert.equal(products.fillText(`{@${name}}!`), `${value}!`);
	assert.deepEqual(products.fillCatalogue({ a: `x {@${name}}`, b: 3, c: null, d: ['{@no}'] }), {
		a: `x ${value}`,
		b: 3,
		c: null,
		d: ['{@no}']
	});
}

// ==============================
// ======= 7/ A broken manifest =======
// ==============================

/** Loads the product reader on a planted manifest. */
function loadWith(source) {
	const { readFileSync } = fs;
	const manifestFile = path.join(REPO_ROOT, products.MANIFEST_REL);
	const reader = require.resolve('../lib/product/products.cjs');
	const loaded = require.cache[reader];
	delete require.cache[reader];
	fs.readFileSync = (file, ...rest) =>
		file === manifestFile ? JSON.stringify(source) : readFileSync(file, ...rest);
	try {
		return require('../lib/product/products.cjs');
	} finally {
		fs.readFileSync = readFileSync;
		require.cache[reader] = loaded;
	}
}
const product = (changes) => ({
	schema: 1,
	products: { x: { current: { display: 'X', slug: 'x' }, target: {}, former: [], ...changes } }
});
assert.equal(loadWith(product({})).name('x', 'slug'), 'x');
const BROKEN = [
	[{ schema: 2, products: {} }, 'unsupported schema 2.'],
	...[undefined, { slug: 'x' }, { display: 'X' }].map((current) => [
		product({ current }),
		'products.x.current needs a display name and a slug.'
	]),
	[
		product({ current: { display: 'X', slug: 'x', route: 3 } }),
		'products.x.route is not a non-empty string.'
	],
	[
		product({ current: { display: '', slug: 'x' } }),
		'products.x.display is not a non-empty string.'
	],
	[product({ target: { folder: '' } }), 'products.x.folder is not a non-empty string.'],
	[product({ former: undefined }), 'products.x.former is not a list.']
];
for (const [source, message] of BROKEN)
	assert.throws(() => loadWith(source), { message: `${products.MANIFEST_REL}: ${message}` });

console.log('path and product readers: ok');
