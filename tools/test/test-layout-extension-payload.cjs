// tools/test/test-layout-extension-payload.cjs

/**
 * ==============================================================================
 * MODULE: Layout Extension Payload Check
 * DESCRIPTION:
 * The macOS and Linux builds copy the keyboard-layout registry whole, and the
 * drivers refuse a layout extension whose manifest binds a hotstring file the
 * pack lacks, so a package without the Ergopti suffixes or magic-key
 * replacement file would boot with those sections gone (TODO 37). The Linux
 * required list also never named distancesreduction.toml. Both builds now run
 * tools/build/release/check_layout_extension_payload.py, which derives the bound files
 * from the source manifests. This test runs that checker on the real registry
 * and on packaged copies that lose, alter, alias or empty a bound file, and
 * proves both build scripts call it on the registry they package. The Windows
 * packaging runs it on the static bundle ZIP the exe embeds
 * (`<archive.zip>::<folder in it>`), proved the same way. The same checker
 * refuses a package holding the files of a layout the apps only download
 * (Optimot, whose licence refuses commercial use), and every builder leaves
 * those out. The arrangements the Lab compares, credited, are not such files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { rel } = require('#paths');
const pipeline = require('./ci-pipeline.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const BUILD = path.join(ROOT, 'tools', 'build');
const CHECKER = path.join(BUILD, 'release/check_layout_extension_payload.py');
const REGISTRY = path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common');
const PYTHON = pythonExecutable();

let failures = 0;
function check(name, fn) {
	try {
		fn();
		console.log(`  ok   ${name}`);
	} catch (error) {
		failures += 1;
		console.error(`  FAIL ${name}\n       ${error.message}`);
	}
}

// The layouts no package holds, as the registry index marks them.
const DOWNLOAD_ONLY = JSON.parse(fs.readFileSync(path.join(REGISTRY, 'index.json'), 'utf8'))
	.layouts.filter((entry) => entry.distribution === 'download')
	.map((entry) => entry.id);

/** Copies the registry as a package holds it: without the download-only layouts. */
function packageRegistry(packaged) {
	fs.cpSync(REGISTRY, packaged, { recursive: true });
	for (const id of DOWNLOAD_ONLY) fs.rmSync(path.join(packaged, id), { recursive: true });
}

/** Run the checker on a packaged copy of the real registry altered by `mutate`. */
function runPackaged(mutate) {
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-extension-payload-'));
	try {
		const packaged = path.join(fixture, 'registry');
		packageRegistry(packaged);
		mutate(packaged);
		return spawnSync(PYTHON, ['-I', CHECKER, REGISTRY, packaged], { encoding: 'utf8' });
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
}

const hotstrings = (packaged, name) => path.join(packaged, 'ergopti', 'hotstrings', name);

check('the real registry passes and names the suffixes and repeat-correction files', () => {
	const result = runPackaged(() => {});
	assert.equal(result.status, 0, result.stderr);
	assert.match(result.stdout, /ergopti\/hotstrings\/suffixes_a\.toml sha256=[0-9a-f]{64} /);
	assert.match(
		result.stdout,
		/ergopti\/hotstrings\/repeatcorrections\.toml sha256=[0-9a-f]{64} sections=repeat_corrections/
	);
	// The file the Linux required list never named is bound and therefore required.
	assert.match(result.stdout, /ergopti\/hotstrings\/distancesreduction\.toml /);
	assert.match(result.stdout, /PASS bound=\d+/);
});

check('a package without the repeat-correction file is refused', () => {
	const result = runPackaged((packaged) =>
		fs.rmSync(hotstrings(packaged, 'repeatcorrections.toml'))
	);
	assert.equal(result.status, 1);
	assert.match(result.stderr, /lacks the bound file ergopti\/hotstrings\/repeatcorrections\.toml/);
});

check('a package whose suffix file differs from its source is refused', () => {
	const result = runPackaged((packaged) =>
		fs.appendFileSync(hotstrings(packaged, 'suffixes_a.toml'), '\n# changed\n')
	);
	assert.equal(result.status, 1);
	assert.match(result.stderr, /suffixes_a\.toml differs from its source/);
});

check('a bound file shipped as a symlink is refused', () => {
	const result = runPackaged((packaged) => {
		const target = hotstrings(packaged, 'suffixes_a.toml');
		const moved = path.join(packaged, 'suffixes_a.toml');
		fs.renameSync(target, moved);
		fs.symlinkSync(moved, target);
	});
	assert.equal(result.status, 1);
	assert.match(result.stderr, /suffixes_a\.toml is not a regular file/);
});

check('a bound section the file does not declare is refused', () => {
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-extension-sections-'));
	try {
		for (const side of ['source', 'packaged']) {
			const dir = path.join(fixture, side, 'demo', 'hotstrings');
			fs.mkdirSync(dir, { recursive: true });
			fs.writeFileSync(
				path.join(fixture, side, 'demo', 'manifest.toml'),
				'[extension.hotstring_bindings.pack]\ncategory = "pack"\n' +
					'feature_section = "hotstrings.pack"\nsections = ["kept", "dropped"]\nsource = "common"\n'
			);
			fs.writeFileSync(path.join(dir, 'pack.toml'), '[_meta]\nsections_order = ["kept"]\n');
			fs.writeFileSync(path.join(fixture, side, 'index.json'), '{ "layouts": [] }\n');
		}
		const result = spawnSync(
			PYTHON,
			['-I', CHECKER, path.join(fixture, 'source'), path.join(fixture, 'packaged')],
			{ encoding: 'utf8' }
		);
		assert.equal(result.status, 1);
		assert.match(result.stderr, /lacks sections \['dropped'\]/);
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
});

check('a source registry that binds no hotstring file is refused', () => {
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-extension-empty-'));
	try {
		fs.writeFileSync(path.join(fixture, 'index.json'), '{ "layouts": [] }');
		const result = spawnSync(PYTHON, ['-I', CHECKER, fixture, fixture], { encoding: 'utf8' });
		assert.equal(result.status, 1);
		assert.match(result.stderr, /binds no hotstring file/);
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
});

check('the macOS build verifies the registry it packages, right after copying it', () => {
	const script = readSpelled(path.join(ROOT, 'tools', 'build', 'macos/build_macos_app.sh'));
	const fn = /^verify_layout_extension_payload\(\) \{\n[\s\S]*?\n\}\n/m.exec(script);
	assert.ok(fn, 'build_macos_app.sh defines no verify_layout_extension_payload()');
	assert.match(fn[0], /check_layout_extension_payload\.py"/);
	assert.match(fn[0], /"\$static_root\/\.\.\/\$P_LAYOUTS_REGISTRY"/);
	const assemble = /^assemble_app\(\) \{\n[\s\S]*?\n\}\n/m.exec(script);
	assert.ok(assemble, 'build_macos_app.sh defines no assemble_app()');
	assert.match(
		assemble[0],
		/^\tbundle_layout_registry "\$static_root"\n\tverify_layout_extension_payload "\$static_root"$/m
	);
});

check('the Linux build verifies its packaged registry before the missing-file verdict', () => {
	const script = readSpelled(path.join(ROOT, 'tools', 'build', 'linux/build-linux-driver.sh'));
	const call = script.indexOf(
		'if ! python3 "${SCRIPT_DIR}/../release/check_layout_extension_payload.py"'
	);
	const verdict = script.indexOf('if [ $MISSING -gt 0 ]; then');
	assert.ok(call > 0 && verdict > call, 'the check must run before the MISSING verdict');
	assert.ok(
		script.includes('"${BUILD_DIR}/linux/packages/layout/layouts/catalog/common"'),
		'the check must read the packaged Linux registry'
	);
});

// The Windows static bundle is a ZIP: the registry is a folder inside it.
const ARCHIVE_FOLDER = 'packages/layout/layouts/catalog/common';

/**
 * Run the checker on a ZIP holding a copy of the real registry under
 * ARCHIVE_FOLDER, as build_static_bundle.py writes it; `edit` names the
 * members to drop (`drop`) or to write as symlinks (`links`); `whole` keeps the
 * download-only layouts in.
 */
function runArchive(edit) {
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-extension-archive-'));
	try {
		const archive = path.join(fixture, 'static_bundle.zip');
		const writer = [
			'import os, stat, sys, zipfile',
			'root, archive, folder, drop, links = sys.argv[1:6]',
			'drop, links = set(filter(None, drop.split(","))), set(filter(None, links.split(",")))',
			'with zipfile.ZipFile(archive, "w") as zf:',
			'    for base, _, files in os.walk(root):',
			'        for name in sorted(files):',
			'            full = os.path.join(base, name)',
			'            rel = os.path.relpath(full, root).replace(os.sep, "/")',
			'            if rel in drop: continue',
			'            arc = folder + "/" + rel',
			'            if rel in links:',
			'                info = zipfile.ZipInfo(arc)',
			'                info.external_attr = (stat.S_IFLNK | 0o777) << 16',
			'                zf.writestr(info, "elsewhere")',
			'            else:',
			'                zf.write(full, arc)'
		].join('\n');
		const packaged = path.join(fixture, 'registry');
		if (edit.whole) fs.cpSync(REGISTRY, packaged, { recursive: true });
		else packageRegistry(packaged);
		const made = spawnSync(
			PYTHON,
			[
				'-I',
				'-c',
				writer,
				packaged,
				archive,
				ARCHIVE_FOLDER,
				(edit.drop || []).join(','),
				(edit.links || []).join(',')
			],
			{ encoding: 'utf8' }
		);
		assert.equal(made.status, 0, made.stderr);
		return spawnSync(PYTHON, ['-I', CHECKER, REGISTRY, `${archive}::${ARCHIVE_FOLDER}`], {
			encoding: 'utf8'
		});
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
}

check('the Windows bundle archive passes with every bound file inside it', () => {
	const result = runArchive({});
	assert.equal(result.status, 0, result.stderr);
	assert.match(
		result.stdout,
		/ergopti\/hotstrings\/repeatcorrections\.toml sha256=[0-9a-f]{64} sections=repeat_corrections/
	);
	assert.match(result.stdout, /PASS bound=\d+/);
});

check('a Windows bundle archive without a bound file is refused', () => {
	const result = runArchive({ drop: ['ergopti/hotstrings/suffixes_a.toml'] });
	assert.equal(result.status, 1);
	assert.match(result.stderr, /lacks the bound file ergopti\/hotstrings\/suffixes_a\.toml/);
});

check('a bound file stored as a symlink in the Windows bundle archive is refused', () => {
	const result = runArchive({ links: ['ergopti/hotstrings/rolls.toml'] });
	assert.equal(result.status, 1);
	assert.match(result.stderr, /rolls\.toml is not a regular file/);
});

check(
	'the Windows packaging verifies the bundle archive the exe embeds, right after building it',
	() => {
		// The package job builds through the build-windows composite action, so
		// read the pipeline's view, which inlines its steps into the job.
		const workflow = pipeline.file(rel('github.workflows', 'ci-windows.yml'));
		const build = workflow.indexOf('run: python tools/build/release/build_static_bundle.py\n');
		const verify = workflow.indexOf(
			'run: python tools/build/release/check_layout_extension_payload.py packages/layout/layouts/catalog/common ' +
				'"apps/ergoptia/src/windows/build/static_bundle.zip::packages/layout/layouts/catalog/common"'
		);
		assert.ok(build > 0, 'ci-windows.yml builds no static bundle');
		assert.ok(verify > build, 'the payload check must run on the built bundle archive');
		const between = workflow.slice(build, verify);
		assert.equal(
			(between.match(/\n {6}- name: /g) || []).length,
			1,
			'no step may run between them'
		);
	}
);

check('a package holding a layout the apps only download is refused', () => {
	assert.ok(DOWNLOAD_ONLY.includes('optimot'), 'Optimot refuses commercial use');
	const refused = /the package holds the files of download-only layouts: optimot/;
	const folder = runPackaged((packaged) =>
		fs.cpSync(path.join(REGISTRY, 'optimot'), path.join(packaged, 'optimot'), { recursive: true })
	);
	assert.equal(folder.status, 1);
	assert.match(folder.stderr, refused);
	const archive = runArchive({ whole: true });
	assert.equal(archive.status, 1);
	assert.match(archive.stderr, refused);
});

check('every builder leaves the download-only layouts out', () => {
	const listed = spawnSync(PYTHON, ['-I', CHECKER, '--download-only', REGISTRY], {
		encoding: 'utf8'
	});
	assert.deepEqual(listed.stdout.trim().split(/\s+/), DOWNLOAD_ONLY);
	const builder = (name) => readSpelled(path.join(BUILD, name));
	// The macOS app and the Linux tree every Linux package is made from read the list.
	for (const name of ['macos/build_macos_app.sh', 'linux/build-linux-driver.sh']) {
		const script = builder(name);
		const copy = script.search(
			/^\t?(cp -R "\$src_dir"|copy_tree "\$\{REPO_ROOT\}\/packages\/layout)/m
		);
		const list = script.indexOf('check_layout_extension_payload.py" --download-only');
		const remove = script.search(/^\t\t?rm -r "\$\{(dest_dir|BUILD_DIR):\?\}.*\$\{?layout\}?"/m);
		assert.ok(copy > 0 && list > copy && remove > list, `${name} must drop them after the copy`);
	}
	// The Windows bundle and the Nix package name each one.
	const { exclude } = JSON.parse(builder('windows/windows_bundle_manifest.json'));
	const globs = exclude.find((group) => group.name === 'download-only-layouts').globs;
	const registry = path.relative(ROOT, REGISTRY).split(path.sep).join('/');
	assert.deepEqual(
		globs,
		DOWNLOAD_ONLY.map((id) => `${registry}/${id}/**`)
	);
	const flake = builder(path.join('nix', 'flake.nix'));
	for (const id of DOWNLOAD_ONLY)
		assert.ok(flake.includes(`rm -r $out/lib/ergopti/${registry}/${id}\n`), `flake.nix: ${id}`);
});

if (failures > 0) process.exit(1);
console.log('All layout extension payload checks passed.');
