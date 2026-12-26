// tools/test/test-module-mounts.cjs

/**
 * ==============================================================================
 * MODULE: Module Mounts Test
 * DESCRIPTION:
 * A package's web code reaches the app's WebView hosts, the release and the
 * site through a generated mount in the app tree (restructure plan section
 * 9.12). This gate proves the mechanism and the mounts the manifest declares:
 * 1. the generator copies exact bytes and modes, merges several sources into
 *    one folder, removes a file no source names, and refuses two sources
 *    naming one file, a missing source, a source inside a mount and an
 *    unknown path id;
 * 2. every declared mount is complete and byte-identical to its sources, and
 *    every one of its files is tracked;
 * 3. every local script, stylesheet and worker a mounted page or the Lab
 *    window loads by relative path exists where the hosts resolve it, so the
 *    pages run the same in the WebView, the release and the site.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { mountList, mountFiles, writeMounts } = require('../build/mounts/build-module-mounts.cjs');

// A hook's GIT_DIR would point the scratch tree's git calls (the generator
// lists files through Git) at the real repository.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const ROOT = repoPaths.REPO_ROOT;

/**
 * Writes files into a scratch repository.
 * @param {string} root The scratch root.
 * @param {Record<string, string>} files Relative path to content.
 * @returns {void}
 */
function plant(root, files) {
	for (const [rel, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text);
	}
}

/** A paths manifest of one package and one app tree, for the scratch runs. */
const MANIFEST = {
	schema: 1,
	roots: { app: 'app', pkg: 'pkg' },
	anchors: { 'app.ui': '{app}/ui' },
	mounts: [
		{ to: '{app.ui}/tool', from: ['{pkg}/src/common', '{pkg}/src/web'] },
		{ to: '{app.ui}/tool/_generated', from: ['{pkg}/_generated'], generated: true }
	]
};

// 1. The generator: merge, exact bytes and modes, stale removal, refusals.
{
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'module-mounts-'));
	try {
		plant(root, {
			'pkg/src/common/engine.js': 'engine\r\n',
			'pkg/src/web/index.html': '<script src="engine.js"></script>',
			'pkg/src/web/board/view.js': 'view',
			'pkg/_generated/data.js': 'data',
			'app/ui/tool/stale.js': 'left by a deleted source',
			'app/ui/other/keep.js': 'not a mount'
		});
		fs.chmodSync(path.join(root, 'pkg/src/web/board/view.js'), 0o755);
		const mounts = mountList(MANIFEST);
		assert.deepEqual(mounts, [
			{ to: 'app/ui/tool', from: ['pkg/src/common', 'pkg/src/web'], generated: false },
			{ to: 'app/ui/tool/_generated', from: ['pkg/_generated'], generated: true }
		]);
		// The sources pass leaves the generated mount, nested in its folder, alone.
		plant(root, { 'app/ui/tool/_generated/data.js': 'left for the generated pass' });
		const sources = writeMounts(root, mounts, 'sources');
		assert.ok(!sources.written.includes('app/ui/tool/_generated/data.js'));
		assert.ok(!sources.removed.includes('app/ui/tool/_generated/data.js'));
		assert.deepEqual(writeMounts(root, mounts, 'generated').written, [
			'app/ui/tool/_generated/data.js'
		]);
		assert.throws(() => writeMounts(root, mounts, 'later'), /unknown pass "later"/);
		assert.throws(
			() =>
				mountList({ ...MANIFEST, mounts: [{ to: '{app}/x', from: ['{pkg}'], generated: 'yes' }] }),
			/"generated" must be true or false/
		);
		fs.rmSync(path.join(root, 'app/ui/tool'), { recursive: true });
		plant(root, { 'app/ui/tool/stale.js': 'left by a deleted source' });
		const first = writeMounts(root, mounts);
		assert.deepEqual(first.removed, ['app/ui/tool/stale.js']);
		assert.deepEqual(first.written.sort(), [
			'app/ui/tool/_generated/data.js',
			'app/ui/tool/board/view.js',
			'app/ui/tool/engine.js',
			'app/ui/tool/index.html'
		]);
		assert.equal(fs.readFileSync(path.join(root, 'app/ui/tool/engine.js'), 'utf8'), 'engine\r\n');
		assert.equal(fs.statSync(path.join(root, 'app/ui/tool/board/view.js')).mode & 0o777, 0o755);
		assert.ok(
			fs.existsSync(path.join(root, 'app/ui/other/keep.js')),
			'a folder outside every mount is left alone'
		);
		assert.deepEqual(
			writeMounts(root, mounts),
			{ written: [], removed: [] },
			'a second run changes nothing'
		);
		// A hand edit of a mount file is undone from its source.
		fs.writeFileSync(path.join(root, 'app/ui/tool/engine.js'), 'edited by hand');
		assert.deepEqual(writeMounts(root, mounts).written, ['app/ui/tool/engine.js']);

		plant(root, { 'pkg/src/common/index.html': 'twice' });
		assert.throws(
			() => mountFiles(mounts, root),
			/copied from both pkg\/src\/common\/index\.html and pkg\/src\/web\/index\.html/
		);
		fs.rmSync(path.join(root, 'pkg/src/common/index.html'));
		assert.throws(
			() => mountFiles([{ to: 'app/ui/tool', from: ['pkg/missing'] }], root),
			/source pkg\/missing does not exist/
		);
		// A file mount copies one file into a folder it does not own.
		const fileMount = [{ to: 'app/ui/other/i18n.js', from: ['pkg/src/web/board/view.js'] }];
		assert.deepEqual(writeMounts(root, fileMount), {
			written: ['app/ui/other/i18n.js'],
			removed: []
		});
		assert.equal(fs.readFileSync(path.join(root, 'app/ui/other/i18n.js'), 'utf8'), 'view');
		assert.ok(
			fs.existsSync(path.join(root, 'app/ui/other/keep.js')),
			'a file mount leaves its folder alone'
		);
		assert.throws(
			() =>
				mountFiles(
					[{ to: 'app/ui/x.js', from: ['pkg/src/web/index.html', 'pkg/_generated/data.js'] }],
					root
				),
			/takes exactly one source file/
		);
		assert.throws(
			() => mountFiles([{ to: 'app/ui', from: ['app/ui/tool'] }], root),
			/source app\/ui\/tool lies inside a mount/
		);
		assert.throws(
			() => mountList({ ...MANIFEST, mounts: [{ to: '{nowhere}/x', from: ['{pkg}'] }] }),
			/unknown path id "nowhere"/
		);
		assert.throws(
			() => mountList({ ...MANIFEST, mounts: [{ to: '{app}/x', from: [] }] }),
			/non-empty "from"/
		);

		// Inside a Git work tree, ignored files are neither copied nor removed:
		// a runtime cache beside a mounted file stays, a bytecode folder in a
		// package never reaches the mount.
		const git = (...args) => spawnSync('git', args, { cwd: root, encoding: 'utf8' });
		assert.equal(git('init', '-q').status, 0, 'git init in the scratch tree');
		plant(root, {
			'.gitignore': '*.tsv\n__pycache__/\n',
			'app/ui/tool/strings.tsv': 'runtime cache',
			'pkg/src/web/__pycache__/x.pyc': 'bytecode'
		});
		const ignored = writeMounts(root, mounts);
		assert.ok(
			fs.existsSync(path.join(root, 'app/ui/tool/strings.tsv')),
			'an ignored cache in a mount stays'
		);
		assert.ok(!ignored.removed.includes('app/ui/tool/strings.tsv'));
		assert.ok(
			!fs.existsSync(path.join(root, 'app/ui/tool/__pycache__')),
			'an ignored package file is not mounted'
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// 2. Every declared mount is complete, exact and tracked.
const tracked = new Set(gitPaths(ROOT, ['ls-files', '-z']));
const declared = mountList();
assert.ok(declared.length > 0, 'manifest/paths.json declares no mount');
const files = mountFiles();
for (const { source, mount } of files) {
	assert.ok(tracked.has(source), `${source} is mounted but not tracked`);
	assert.ok(tracked.has(mount), `${mount} (a mount of ${source}) is not tracked: run npm run gen`);
	assert.ok(
		fs.existsSync(path.join(ROOT, mount)),
		`${mount} (a mount of ${source}) is missing: run npm run gen`
	);
	assert.ok(
		fs.readFileSync(path.join(ROOT, mount)).equals(fs.readFileSync(path.join(ROOT, source))),
		`${mount} differs from ${source}: edit the package and run npm run gen`
	);
}
const mounted = new Set(files.map((f) => f.mount));
for (const { to } of declared)
	for (const file of tracked)
		if (file.startsWith(`${to}/`))
			assert.ok(mounted.has(file), `${file} sits in the mount ${to} but no source names it`);

// 3. Every page a mount serves, and the Lab window that embeds the analyzer,
// load only files that exist at the relative path the hosts resolve.
const LOCAL_REF = /<(?:script|link)\b[^>]*?\b(?:src|href)="([^"]+)"/g;
const WORKER_REF = /importScripts\(([^)]*)\)/g;
const pages = [...mounted].filter((f) => f.endsWith('.html'));
pages.push(repoPaths.rel('lab.ui', 'layout_editor_window', 'index.html'));
let checked = 0;
const resolves = (from, ref) => {
	const clean = ref.split(/[?#]/)[0];
	return fs.existsSync(path.join(ROOT, path.posix.dirname(from), clean));
};
for (const page of pages) {
	const html = fs.readFileSync(path.join(ROOT, page), 'utf8');
	for (const [, ref] of html.matchAll(LOCAL_REF)) {
		if (/^(?:[a-z]+:)?\/\//i.test(ref) || ref.startsWith('data:')) continue;
		assert.ok(resolves(page, ref), `${page} loads ${ref}, which does not exist there`);
		checked++;
	}
}
for (const worker of [...mounted].filter((f) => f.endsWith('_worker.js'))) {
	const text = fs.readFileSync(path.join(ROOT, worker), 'utf8');
	for (const [, args] of text.matchAll(WORKER_REF))
		for (const [, ref] of args.matchAll(/'([^']+)'/g)) {
			assert.ok(resolves(worker, ref), `${worker} imports ${ref}, which does not exist there`);
			checked++;
		}
}
assert.ok(checked > 0, 'no relative page reference was checked');

console.log(
	`module mounts: ok (${declared.length} mounts, ${files.length} files, ${checked} page references)`
);
