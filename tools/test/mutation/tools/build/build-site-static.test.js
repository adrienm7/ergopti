// tools/test/mutation/tools/build/build-site-static.test.js

/**
 * ==============================================================================
 * MODULE: Site Public Tree Tests
 * DESCRIPTION:
 * The public map on synthetic manifests (which files a URL gets, in what order,
 * and every refusal), the page-script compaction, and the whole assembly over
 * an in-memory tree.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { fakeConsole, fakeProcess, load } = require('./lib/load-source.cjs');
const { fakeFs } = require('./lib/fake-tree.cjs');

const NAME = 'site/build-site-static.cjs';
const IDS = { web: 'site/web', ui: 'lab/ui', odd: 'a+b (c)/d.e' };

/**
 * Loads the module over a fake repository.
 * @param {object} [over] manifest fields, fs, tracked, importer, made, steps.
 * @param {object} [options] Loader options.
 */
function site(over = {}, options = {}) {
	const manifest = {
		public_tree: '.out',
		public: [{ from: 'web' }],
		ids: IDS,
		...over.manifest
	};
	const repoPaths = {
		REPO_ROOT: '/repo',
		manifest,
		resolveIds: (given) => given.ids,
		rel: (id) => ({ 'lab.ui': 'lab/ui' })[id]
	};
	const calls = [];
	const loaded = load(NAME, {
		...options,
		modules: {
			'node:fs': over.fs || fakeFs(),
			'../../lib/repo-paths.cjs': repoPaths,
			'../../lib/host/git-paths.cjs': {
				gitPaths: (...args) => {
					calls.push(args);
					return over.tracked || [];
				}
			},
			'./site-locale-packs.cjs': {
				LAB_PAGES: ['p'],
				localePacks: () => new Map(over.made || [])
			},
			'./site-layout-library.cjs': { layoutLibrary: over.library || (() => []) },
			'./site-library-ranking.cjs': { libraryRanking: over.ranking || (() => []) },
			'./site-page-bundles.cjs': { pageBundles: over.bundles || (() => []) },
			'./site-registry-index.cjs': {
				registryIndex: () => ({ source: 'site/web/registry/index.json', text: 'TEXTS' })
			}
		},
		importer: over.importer
	});
	return { ...loaded, api: loaded.exports, calls, manifest };
}

const published = (tracked, entries, ids = IDS) =>
	site().api.publicFiles(tracked, { public: entries, ids });

test('the public tree must be a hidden folder', () => {
	for (const public_tree of [undefined, 5, 'out', 'out.'])
		assert.throws(() => site({ manifest: { public_tree } }), {
			message: 'manifest/paths.json public_tree must name a hidden, ignored folder.'
		});
	assert.equal(site().api.OUTPUT_REL, '.out');
});

test('only the shared pages own scripts are compacted', () => {
	const { isPageScript } = site().api;
	assert.equal(isPageScript('lab/ui/a/b.js'), true);
	assert.equal(isPageScript('lab/ui/vendored.js'), true);
	assert.equal(isPageScript('lab/ui/vendor/x.js'), false);
	assert.equal(isPageScript('lab/uix/a.js'), false);
	assert.equal(isPageScript('x/lab/ui/a.js'), false);
	assert.equal(isPageScript('lab/ui/a.json'), false);
	assert.equal(isPageScript('lab/ui/a.js.map'), false);
});

test('an entry publishes what lies below its folder, less its excluded globs', () => {
	const { entryFiles } = site().api;
	const all = entryFiles({ from: 'web' }, IDS);
	assert.equal(all.folder, 'site/web');
	assert.equal(all.inner('site/web/a/b.txt'), 'a/b.txt');
	for (const file of ['site/web', 'site/web/', 'x/site/web/a', 'site/webx/a'])
		assert.equal(all.inner(file), null, file);
	const narrowed = entryFiles({ from: 'web', path: '*/orig', exclude: ['**/*.md', 'no.txt'] }, IDS);
	assert.equal(narrowed.folder, 'site/web/*/orig');
	assert.equal(narrowed.inner('site/web/fr/orig/a.txt'), 'a.txt');
	assert.equal(narrowed.inner('site/web/fr/en/orig/a.txt'), null);
	assert.equal(narrowed.inner('site/web/orig/a.txt'), null);
	assert.equal(narrowed.inner('site/web/fr/orig/sub/r.md'), null);
	assert.equal(narrowed.inner('site/web/fr/orig/no.txt'), null);
	assert.equal(narrowed.inner('site/web/fr/orig/yes.txt'), 'yes.txt');
});

test('the folder is matched literally, whatever characters it holds', () => {
	const { entryFiles } = site().api;
	const odd = entryFiles({ from: 'odd', path: 'f.g' }, IDS);
	assert.equal(odd.inner('a+b (c)/d.e/f.g/x'), 'x');
	for (const file of [
		'aab (c)/d.e/f.g/x',
		'a+b c/d.e/f.g/x',
		'a+b (c)/dxe/f.g/x',
		'a+b (c)/d.e/fxg/x'
	])
		assert.equal(odd.inner(file), null, file);
});

test('every pattern character of a folder is literal', () => {
	const { entryFiles } = site().api;
	for (const folder of [
		'a*b',
		'a?b',
		'a+b',
		'a.b',
		'a^b',
		'a$b',
		'a{2}',
		'a(b)',
		'a|b',
		'a[b]',
		'a\\d'
	]) {
		const { inner } = entryFiles({ from: 'x' }, { x: folder });
		assert.equal(inner(`${folder}/f`), 'f', folder);
	}
});

test('unknown ids and unsafe paths are refused', () => {
	const { entryFiles } = site().api;
	assert.throws(() => entryFiles({ from: 'toString' }, IDS), {
		message: 'public: unknown path id "toString".'
	});
	for (const path of ['', 'a/', '/a', '..', '.hidden', 'a b', 'a*', '*a', '**', 'a/../b', 5, ['a']])
		assert.throws(
			() => entryFiles({ from: 'web', path }, IDS),
			{ message: `public: "web" has an invalid path "${path}".` },
			JSON.stringify(path)
		);
	for (const path of ['a', 'a.b', '_a-1', '-a', '*', 'ab/*/cd'])
		assert.equal(entryFiles({ from: 'web', path }, IDS).folder, `site/web/${path}`);
});

test('public files are prefixed, sorted and unique', () => {
	const tracked = ['site/web/z', 'site/web/b', 'lab/ui/c', 'lab/ui/a', 'other/x'];
	const entries = [
		{ from: 'web' },
		{ from: 'ui', url: 'u' },
		{ from: 'ui', url: 'u/' },
		{ from: 'web', url: '' }
	];
	assert.deepEqual(published(tracked, entries), [
		{ url: 'b', source: 'site/web/b' },
		{ url: 'u/a', source: 'lab/ui/a' },
		{ url: 'u/c', source: 'lab/ui/c' },
		{ url: 'z', source: 'site/web/z' }
	]);
});

test('two sources for one URL and empty entries are refused', () => {
	assert.throws(() => published(['site/web/a', 'lab/ui/a'], [{ from: 'web' }, { from: 'ui' }]), {
		message: 'public: a is published by both site/web/a and lab/ui/a.'
	});
	assert.throws(() => published(['site/web/a'], [{ from: 'web' }, { from: 'ui' }]), {
		message: 'public: "lab/ui" publishes no file.'
	});
	assert.throws(() => published([], [{ from: 'web', generated: ['v.json'] }]), {
		message: 'public: "site/web" publishes no file.'
	});
	for (const entries of [undefined, [], { length: 1 }])
		assert.throws(() => published(['site/web/a'], entries), {
			message: 'manifest/paths.json declares no public map.'
		});
});

test('generated files are added from the entry folder', () => {
	const entry = { from: 'web', path: 'p', url: 'u', generated: ['v.json'] };
	assert.deepEqual(published(['site/web/p/a'], [entry]), [
		{ url: 'u/a', source: 'site/web/p/a' },
		{ url: 'u/v.json', source: 'site/web/p/v.json' }
	]);
	assert.throws(() => published(['site/web/p/v.json'], [entry]), {
		message: 'public: u/v.json is both tracked and generated.'
	});
	assert.throws(() => published(['site/web/fr/a'], [{ from: 'web', path: '*', generated: [] }]), {
		message: 'public: site/web/* cannot hold generated files.'
	});
	assert.deepEqual(published(['site/web/fr/a'], [{ from: 'web', path: '*' }]), [
		{ url: 'a', source: 'site/web/fr/a' }
	]);
});

test('publicFiles and publicUrl default to the committed manifest', () => {
	const { api } = site();
	assert.deepEqual(api.publicFiles(['site/web/a']), [{ url: 'a', source: 'site/web/a' }]);
	assert.equal(api.publicUrl('site/web/a'), 'a');
});

test('publicUrl gives the URL of the first entry that publishes a file', () => {
	const { publicUrl } = site().api;
	const manifest = {
		ids: IDS,
		public: [{ from: 'ui', url: 'u' }, { from: 'web', url: 'w/' }, { from: 'web' }]
	};
	assert.equal(publicUrl('site/web/a', manifest), 'w/a');
	assert.equal(publicUrl('lab/ui/b', manifest), 'u/b');
	assert.throws(() => publicUrl('no/file', manifest), {
		message: 'public: no/file is not published by the public map.'
	});
});

test('a script is minified as a classic script, spacing only', async () => {
	const calls = [];
	const ids = [];
	const { api } = site({
		importer: async (id) => {
			ids.push(id);
			return {
				minify: async (...args) => {
					calls.push(args);
					return { code: 'small', errors: [] };
				}
			};
		}
	});
	assert.equal(await api.compactScript('n.js', 'text'), 'small');
	assert.deepEqual(ids, ['vite']);
	assert.deepEqual(calls, [
		[
			'n.js',
			'text',
			{ module: false, compress: false, mangle: false, codegen: { removeWhitespace: true } }
		]
	]);
});

test('a script that does not parse is refused with the first error', async () => {
	const { api } = site({
		importer: async () => ({
			minify: async () => ({ code: '', errors: [{ message: 'first' }, { message: 'second' }] })
		})
	});
	await assert.rejects(api.compactScript('n.js', '('), {
		message: 'build-site-static: n.js does not parse: first'
	});
});

/** The in-memory repository the assembly reads. */
function assembly(over = {}) {
	// Two bytes a character: the saving is counted in characters.
	const long = 'é'.repeat(1001);
	const files = {
		'/repo/lab/ui/i18n.js': long,
		'/repo/lab/ui/p/page.js': 'é'.repeat(601),
		'/repo/lab/ui/vendor/v.js': '// licence',
		'/repo/site/web/index.html': '<p>',
		'/repo/.out/stale': 'old',
		...over.files
	};
	const fs = fakeFs(files);
	const seen = [];
	return {
		fs,
		seen,
		tracked: Object.keys(files)
			.filter((file) => !file.startsWith('/repo/.out/'))
			.map((file) => file.slice('/repo/'.length)),
		manifest: { public: [{ from: 'web' }, { from: 'ui', url: 'lab/shared' }] },
		made: [['ui/p/index.html', 'PAGE']],
		library: (read) => {
			seen.push(['library', read('p')]);
			return [['ui/lib.json', 'L']];
		},
		ranking: (read) => {
			seen.push(['ranking', read('p'), read('q')]);
			return new Map([['ui/p/index.html', 'RANKED']]);
		},
		bundles: (pages, read) => {
			seen.push(['bundles', pages, read('ui/p/index.html'), read('ui/lib.json')]);
			return [
				['ui/p/index.html', 'JOINED'],
				['ui/p/_bundles/p_1.js', 'BOTH']
			];
		},
		importer: async () => ({
			minify: async () => ({ code: 'c'.repeat(500), errors: [] })
		})
	};
}

/** Runs the command line and waits for it to settle. */
async function run(over) {
	const log = fakeConsole();
	const process = fakeProcess();
	const loaded = site(over, { main: true, console: log, process });
	for (let i = 0; i < 20; i++) await new Promise(setImmediate);
	return { ...loaded, log, process };
}

test('the assembly copies, compacts and adds the made files', async () => {
	const over = assembly();
	const { log, process, calls } = await run(over);
	assert.deepEqual(log.errors, []);
	assert.equal(process.exitCode, undefined);
	assert.deepEqual(calls, [['/repo', ['ls-files', '-z']]]);
	assert.deepEqual(over.fs.ops[0], ['rm', '/repo/.out', { recursive: true, force: true }]);
	const out = Object.fromEntries(
		[...over.fs.files].filter(([file]) => file.startsWith('/repo/.out/'))
	);
	assert.deepEqual(out, {
		'/repo/.out/index.html': '<p>',
		'/repo/.out/lab/shared/i18n.js': 'c'.repeat(500),
		'/repo/.out/lab/shared/p/page.js': 'c'.repeat(500),
		'/repo/.out/lab/shared/vendor/v.js': '// licence',
		'/repo/.out/lab/ui/p/_bundles/p_1.js': 'BOTH',
		'/repo/.out/lab/ui/p/index.html': 'JOINED',
		'/repo/.out/lab/ui/lib.json': 'L',
		'/repo/.out/registry/index.json': 'TEXTS'
	});
	assert.deepEqual(over.seen, [
		['library', 'PAGE'],
		['ranking', 'PAGE', undefined],
		// A bundle is made of what the other steps published.
		['bundles', ['p'], 'RANKED', 'L']
	]);
	for (const [operation, target] of over.fs.ops)
		if (operation === 'mkdir') assert.ok(target.startsWith('/repo/.out'), target);
	assert.ok(
		over.fs.ops.some(([o, t, opts]) => o === 'mkdir' && t === '/repo/.out' && opts.recursive)
	);
	assert.ok(
		over.fs.ops.some(
			([o, t, opts]) => o === 'mkdir' && t === '/repo/.out/lab/ui/p' && opts.recursive
		)
	);
	assert.deepEqual(log.logs, [
		'build-site-static: 4 files in .out/, 1 KB of comments and spacing left out'
	]);
});

test('a missing source stops the assembly and sets the exit code', async () => {
	const over = assembly();
	over.manifest.public[0].generated = ['version.json'];
	const { log, process } = await run(over);
	assert.equal(process.exitCode, 1);
	assert.equal(log.errors.length, 1);
	assert.equal(
		log.errors[0].message,
		'build-site-static: site/web/version.json is missing; run its build step first.'
	);
	assert.deepEqual(log.logs, []);
});

test('loading the module assembles nothing', () => {
	const fs = fakeFs();
	const { calls } = site({ fs });
	assert.deepEqual(fs.ops, []);
	assert.deepEqual(calls, []);
});
