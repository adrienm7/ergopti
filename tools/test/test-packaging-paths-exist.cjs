// tools/test/test-packaging-paths-exist.cjs

/**
 * ==============================================================================
 * MODULE: Packaging Source-Path Guard
 * DESCRIPTION:
 * Every source path a packaging script copies must exist in the tree. The deb,
 * rpm, Linux bundle and macOS .app builders name paths as shell strings, and a
 * shell string is not checked by any compiler, linter or suite.
 *
 * ROOT CAUSE ENCODED:
 * The build scripts `cp` from `linux/updater/engine/...` and install to `/usr/lib/ergopti`
 * and `~/.local/lib/ergopti` — a source path that must track a directory rename
 * sitting on lines next to install paths that must NOT. Most of these copies are
 * written `cp -r … 2>/dev/null || true`, so a path that stops existing produces
 * no error and no non-zero exit: the package simply ships without that
 * directory, and every unit suite stays green because none of them runs a build.
 *
 * This guard is the missing half of the `lib/` → `infra/` rename. Without it,
 * getting one replacement wrong ships a broken package with a fully green
 * repository — the exact failure this backlog exists to eliminate.
 *
 * WHAT IT DELIBERATELY DOES NOT CHECK:
 * Install destinations (`/usr/lib/ergopti`, `$HOME/.local/lib/ergopti`,
 * `/usr/lib/systemd/user`) are paths on the TARGET machine, not in this tree.
 * They are collected separately and asserted to be absent from the repo, which
 * is what makes them recognisable as destinations rather than sources.
 * ==============================================================================
 */

'use strict';

const pathsManifest = require('../lib/repo-paths.cjs');
const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const {
	generatedNativeRecipe,
	classifyGeneratedNativeArtifacts,
	isGeneratedLinuxAsset,
	DEFAULT_OUTPUT,
	OUTPUT,
	DRIVER,
	BUILDER,
	RELAY_OUTPUT,
	RELAY_GENERATE,
	RELAY_BUILDER
} = require('./generated-linux-native-artifacts.cjs');
const { PACKAGE_TREES } = require('../lib/paths.cjs');

const ROOT = pathsManifest.REPO_ROOT;
const BUILD_DIR = pathsManifest.abs('tools.build');

// Floors: five build scripts today, naming dozens of source paths between them.
const MIN_SCRIPTS = 4;
const MIN_PATHS = 40;

// A repo-relative source path: one of the four top-level trees, then a path.
const SOURCE_PATH =
	/(?:^|[\s"'/$}])((?:windows|macos|linux|common)\/[A-Za-z0-9_.@-]+(?:\/[A-Za-z0-9_.@-]+)*)/g;

// Install destinations on the target machine. These must NOT be looked up here,
// and must not accidentally become source paths.
const DESTINATION =
	/(?:\/usr\/lib|\$\{?HOME\}?\/\.local\/lib|\/usr\/share|\/etc\/|\$DEB_ROOT|\$INSTALL_ROOT)/;

// Paths built at runtime from a variable, or globs — not statically checkable.
const NOT_STATIC = /[*?$]|\{|\}/;

// A build script's private staging directory ("$STAGE/linux/runtime") is an
// output it fills, never a source to look up: the bundle archive stages the
// private runtime there before packing it.
const STAGED_OUTPUT = /\$\{?STAGE\}?\/$/;

/**
 * Tells whether the path match starting at `start` writes into the staging
 * directory rather than naming a source file.
 * @param {string} line The script line holding the match.
 * @param {number} start Index of the repository-relative path in the line.
 * @returns {boolean} True for a staging destination.
 */
function isStagedOutput(line, start) {
	return STAGED_OUTPUT.test(line.slice(0, start));
}

// A path a line deletes, or hands to a builder as its output directory, is a
// build-tree destination, never a source: linux/bin is the gitignored native
// output folder since its launcher moved to linux/install (87d019e69b), so the
// tree no longer holds it by accident.
const WRITE_TARGET = /--output-directory\s+"?\$\{?[A-Z_]+\}?\/$/;

/**
 * Tells whether the path match starting at `start` is deleted or written by its
 * line rather than read from the source tree.
 * @param {string} line The script line holding the match.
 * @param {number} start Index of the repository-relative path in the line.
 * @returns {boolean} True for a removal or output-directory target.
 */
function isWriteTarget(line, start) {
	return /^\s*rm\s/.test(line) || WRITE_TARGET.test(line.slice(0, start));
}
assert.equal(
	isWriteTarget('\trm -f "$BUILD_ROOT/linux/bin/$backend"', 20),
	true,
	'a removal is no source'
);
assert.equal(
	isWriteTarget('bash x.sh --output-directory "${BUILD_DIR}/linux/bin"', 43),
	true,
	'an output directory is no source'
);
assert.equal(
	isWriteTarget('cp -a "$BUILD_DIR/linux/bin/missing.so" "$OUT/"', 18),
	false,
	'a copy out of the same folder is still looked up'
);

/**
 * Lists the source paths one script line names, staging destinations excluded.
 * @param {string} line The script line.
 * @returns {string[]} Repository-relative source paths in line order.
 */
function sourcePathsOf(line) {
	return [...line.matchAll(SOURCE_PATH)]
		.filter((m) => !isStagedOutput(line, m.index + m[0].length - m[1].length))
		.map((m) => m[1]);
}
assert.deepEqual(
	sourcePathsOf('install -m 644 "$BUILD_DIR/AppDir/env.sh" "$STAGE/linux/network-runtime-env.sh"'),
	[],
	'a staging destination is an output, not a source'
);
assert.deepEqual(
	sourcePathsOf('cp -a "$BUILD_DIR/linux/missing.lua" "${STAGE}/linux/missing.lua"'),
	['linux/missing.lua'],
	'a source copied into the staging directory is still looked up'
);

// Package folders the Linux build fills from the layout's folders rather than
// from the driver tree (install/xkb_helpers.sh): the .keylayout converter data
// and the user XKB installer land as linux/xkb_generation/ and
// linux/xkb_installation/, the system installer and the version folders below
// linux/xkb_system/. A path under one of them must exist at its source folder,
// named by the paths manifest.
const { appPath } = require('../lib/paths.cjs');
const FROM_LAYOUT_FOLDERS = [
	['linux/xkb_generation/', pathsManifest.abs('ergopti.linux.xkb_generation')],
	['linux/xkb_installation/', pathsManifest.abs('ergopti.linux.xkb_installation')],
	['linux/xkb_system/xkb_installation/', pathsManifest.abs('ergopti.linux.xkb_installation')],
	['linux/xkb_system/', pathsManifest.abs('ergopti.linux')]
];

/**
 * The source of a packaged path the Linux build copies from a layout folder.
 * @param {string} rel Packaged path below the driver root's parent.
 * @returns {string | null} Its absolute source, or null outside those folders.
 */
function layoutSource(rel) {
	const pair = FROM_LAYOUT_FOLDERS.find(([prefix]) => `${rel}/`.startsWith(prefix));
	return pair ? path.join(pair[1], rel.slice(pair[0].length)) : null;
}

// The layout registry ships below the driver at its repository path
// (linux/<layouts.registry>): a path there exists at that path of the
// repository.
const FROM_REPOSITORY_STATIC = `linux/${require('../lib/repo-paths.cjs').rel('layouts.registry')}`;

const errors = [];

// A generated catalogue is an output only at the complete owning invocation.
// No copied reference to the same absent pathname can borrow this admission.
const MANAGED_BUILDER = 'macos/build_macos_app.sh';
const MANAGED_OUTPUT = 'common/ai/data/managed_ollama_release.json';
const MANAGED_OWNER = pathsManifest.expand(
	'{tools.build}/macos/managed-ollama/stage-macos-managed-ollama-inputs.py'
);
const CATALOGUE_OWNER = pathsManifest.expand(
	'{tools.build}/macos/managed-ollama/stage-macos-managed-ollama-catalogue.py'
);
function managedCatalogueOutputLine(source) {
	const lines = source.split(/\r?\n/);
	const command = 'python3 "$REPO_ROOT/' + MANAGED_OWNER + '" \\';
	const starts = lines.flatMap((line, index) => (line.trim() === command ? [index] : []));
	assert.equal(starts.length, 1, 'generated catalogue requires exactly one actual owner call');
	const start = starts[0];
	const expected = [
		command,
		'--repository "$REPO_ROOT" --inputs "$ERGOPTI_MANAGED_OLLAMA_INPUTS" \\',
		'--source "${ERGOPTI_OLLAMA_SOURCE:?native source inputs are required}" \\',
		'--official-archive "${ERGOPTI_OLLAMA_OFFICIAL_ARCHIVE:?official archive is required}" \\',
		'--go "${ERGOPTI_MANAGED_OLLAMA_GO:?absolute pinned Go is required}" \\',
		'--release "${ERGOPTI_RELEASE:-false}" --release-tag "${ERGOPTI_RELEASE_TAG:-}" \\',
		'--release-version "${ERGOPTI_RELEASE_VERSION:-}" --release-channel "$ERGOPTI_CHANNEL" \\',
		'--reused-arm64-commit "${ERGOPTI_OLLAMA_REUSED_ARM64_COMMIT:-}" \\',
		'--output "$app_root/' + MANAGED_OUTPUT + '"'
	];
	assert.deepEqual(
		lines.slice(start, start + expected.length).map((line) => line.trim()),
		expected,
		'generated catalogue requires the complete source-qualified output invocation'
	);
	return start + expected.length - 1;
}
const managedBuilderSource = readSpelled(path.join(BUILD_DIR, MANAGED_BUILDER));
const managedOutputLine = managedCatalogueOutputLine(managedBuilderSource);
for (const owner of [MANAGED_OWNER, CATALOGUE_OWNER]) {
	assert.ok(
		fs.statSync(path.join(ROOT, owner)).isFile(),
		'the actual generated-output owner exists'
	);
}
for (const [before, after] of [
	[MANAGED_OWNER, pathsManifest.expand('{tools.build}/foreign-catalogue-owner.py')],
	['--inputs "$ERGOPTI_MANAGED_OLLAMA_INPUTS"', '--inputs "$FOREIGN_INPUTS"'],
	['--source "${ERGOPTI_OLLAMA_SOURCE:', '--source "${FOREIGN_SOURCE:'],
	[
		'--official-archive "${ERGOPTI_OLLAMA_OFFICIAL_ARCHIVE:',
		'--official-archive "${FOREIGN_ARCHIVE:'
	],
	['--go "${ERGOPTI_MANAGED_OLLAMA_GO:', '--go "${FOREIGN_GO:'],
	['--release-tag "${ERGOPTI_RELEASE_TAG:-}"', '--release-tag "invented-tag"'],
	[MANAGED_OUTPUT, 'common/ai/data/foreign_catalogue.json']
]) {
	assert.ok(managedBuilderSource.includes(before), 'mutation hits the actual catalogue recipe');
	assert.throws(() => managedCatalogueOutputLine(managedBuilderSource.replace(before, after)));
}
assert.throws(() => managedCatalogueOutputLine(managedBuilderSource + '\n' + managedBuilderSource));
const copiedCatalogue =
	managedBuilderSource +
	pathsManifest.expand('\ncp "$REPO_ROOT/{ergoptia}/src/') +
	MANAGED_OUTPUT +
	'" "$destination"\n';
assert.equal(
	managedCatalogueOutputLine(copiedCatalogue),
	managedOutputLine,
	'the actual generated-output line is unchanged by a foreign copy'
);
assert.notEqual(
	copiedCatalogue.split('\n').length - 2,
	managedOutputLine,
	'an arbitrary copy cannot borrow the admitted output line'
);

// Generated native files are admitted separately from tracked copied assets.
// Every negative modifies one real recipe input and must fail source admission.
const generated = generatedNativeRecipe(ROOT);
assert.ok(
	generated.artifacts.has(OUTPUT),
	'the current bundle must admit its complete native recipe'
);
assert.equal(
	isGeneratedLinuxAsset(
		`${PACKAGE_TREES}/linux/bin/libergopti_archive_publication.so`,
		generated.artifacts
	),
	true,
	'actual resolved Linux asset matches its bundle-relative generated key'
);
for (const target of [
	`${PACKAGE_TREES}/macos/bin/libergopti_archive_publication.so`,
	`${PACKAGE_TREES}/linux/bin/foreign.so`,
	`${PACKAGE_TREES}/linux/cache/libergopti_archive_publication.so`
])
	assert.equal(
		isGeneratedLinuxAsset(target, generated.artifacts),
		false,
		'foreign or user-data path cannot borrow generated asset admission'
	);

for (const [file, before, after] of [
	[DRIVER, 'bash "${SCRIPT_DIR}/build-linux-native-output.sh"', 'true'],
	[
		DRIVER,
		'--output-directory "${BUILD_DIR}/linux/bin"',
		'--output-directory "${REPO_ROOT}/elsewhere"'
	],
	[DRIVER, '"' + OUTPUT + '"', '"linux/bin/missing-native.so"'],
	[DRIVER, 'if [ ! -f "${BUILD_DIR}/${f}" ]; then', 'if false; then'],
	[BUILDER, DEFAULT_OUTPUT, 'OUTPUT_DIR="${REPO_ROOT}/build/linux/bin"'],
	[BUILDER, 'archive_publication.c"', 'missing_source.c"'],
	[BUILDER, 'ln -T --', 'cp --'],
	[BUILDER, '-Wl,-soname,libergopti_archive_publication.so', '-Wl,-soname,foreign.so']
]) {
	assert.ok(
		generated.sources[file].includes(before),
		'mutation must hit an actual native recipe input'
	);
	const sources = { ...generated.sources, [file]: generated.sources[file].replace(before, after) };
	assert.throws(() => classifyGeneratedNativeArtifacts(sources), /source recipe refused/);
}
assert.ok(
	generated.artifacts.has(RELAY_OUTPUT),
	'the current bundle must admit the proxy relay recipe'
);
for (const [file, before, after] of [
	[DRIVER, RELAY_GENERATE, 'true'],
	[DRIVER, '"' + RELAY_OUTPUT + '"', '"linux/bin/missing-relay"'],
	[RELAY_BUILDER, 'mv -- "$STAGE" "$OUTPUT"', 'cp -- "$STAGE" "$OUTPUT"'],
	[RELAY_BUILDER, 'CGO_ENABLED=1', 'CGO_ENABLED=0']
]) {
	assert.ok(
		generated.sources[file].includes(before),
		'mutation must hit an actual relay recipe input'
	);
	const sources = { ...generated.sources, [file]: generated.sources[file].replace(before, after) };
	assert.throws(() => classifyGeneratedNativeArtifacts(sources), /source recipe refused/);
}
for (const input of [
	pathsManifest.expand('{ergoptia.linux}/updater/native/archive_publication.c'),
	pathsManifest.expand('{ergoptia.linux}/updater/native/archive_publication.h')
]) {
	const sources = { ...generated.sources, [input]: null };
	assert.throws(() => classifyGeneratedNativeArtifacts(sources), /source recipe refused/);
}
// A presence-only final check could approve a bundle that exits successfully
// despite missing required bytes. Remove only its actual captured fatal exit.
const fatalNative = /if \[ \$MISSING -gt 0 \]; then\n([\s\S]*?)\nfi/.exec(
	generated.sources[DRIVER]
);
assert.ok(
	fatalNative && fatalNative[1].includes('\n\texit 1'),
	'mutation binds the actual mandatory fatal branch'
);
const nonfatal = generated.sources[DRIVER].replace(
	fatalNative[0],
	fatalNative[0].replace('\n\texit 1', '\n\ttrue')
);
assert.notEqual(
	nonfatal,
	generated.sources[DRIVER],
	'fatal-exit removal must alter its real branch'
);
assert.throws(
	() => classifyGeneratedNativeArtifacts({ ...generated.sources, [DRIVER]: nonfatal }),
	/source recipe refused/
);
const requiredNative = /REQUIRED_FILES=\(([\s\S]*?)\n\)/.exec(generated.sources[DRIVER]);
assert.ok(requiredNative, 'mandatory native output must be inside the bundle requirement array');

if (!fs.existsSync(BUILD_DIR)) {
	console.error(pathsManifest.expand('\x1b[31m[ERROR] {tools.build} does not exist.\x1b[0m'));
	process.exit(1);
}

const scripts = fs
	.readdirSync(BUILD_DIR, { recursive: true })
	.map((file) => file.split(path.sep).join('/'))
	.filter((f) => f.endsWith('.sh'));
if (scripts.length < MIN_SCRIPTS) {
	errors.push(
		`found only ${scripts.length} build script(s) (floor ${MIN_SCRIPTS}) — the scan is broken`
	);
}

let checked = 0;
let generatedChecked = 0;
const seen = new Set();

for (const name of scripts) {
	const abs = path.join(BUILD_DIR, name);
	const lines = readSpelled(abs).split(/\r?\n/);

	lines.forEach((line, i) => {
		const t = line.trimStart();
		if (t.startsWith('#')) return; // Prose may cite an old path

		for (const m of line.matchAll(SOURCE_PATH)) {
			const rel = m[1];
			if (NOT_STATIC.test(rel)) continue;
			// The folders of the build tools carry the names of the trees: a tool is no source.
			if (/\btools[/]build[/]$/.test(line.slice(0, m.index + m[0].length - rel.length))) continue;
			if (isStagedOutput(line, m.index + m[0].length - rel.length)) continue;
			if (isWriteTarget(line, m.index + m[0].length - rel.length)) continue;

			// A source path that is really part of an install destination — e.g.
			// the "linux" in "$DEB_ROOT/usr/lib/ergopti/linux" — is not ours to
			// resolve. Recognised by the destination markers on the same line.
			if (DESTINATION.test(line) && !/\bcp\b|\brsync\b|\binstall\b|"\$\{?BUILD_DIR\}?"/.test(line))
				continue;

			// Generated requirements never enter source deduplication: a later copy
			// from the same absent binary must still reach the original source check.
			// The default is a build destination: bundle build/linux plus linux/bin.
			// Only this complete, independently admitted builder assignment qualifies.
			if (BUILDER.endsWith(`/${name}`) && line.trim() === DEFAULT_OUTPUT) {
				generatedChecked++;
				continue;
			}
			// Required generated bytes are not source-copy inputs. An arbitrary copy
			// from a missing .so still fails; only the mandatory array entry qualifies.
			if (
				DRIVER.endsWith(`/${name}`) &&
				rel === OUTPUT &&
				generated.artifacts.has(rel) &&
				line.trim() === '"' + OUTPUT + '"' &&
				i >= generated.sources[DRIVER].slice(0, requiredNative.index).split('\n').length - 1 &&
				i <=
					generated.sources[DRIVER].slice(0, requiredNative.index + requiredNative[0].length).split(
						'\n'
					).length -
						1
			) {
				generatedChecked++;
				continue;
			}
			// The proxy sign-in relay is generated too: its one build line and its
			// mandatory array entry, both admitted with the complete Go recipe.
			if (
				DRIVER.endsWith(`/${name}`) &&
				rel === RELAY_OUTPUT &&
				generated.artifacts.has(rel) &&
				(line.trim() === RELAY_GENERATE || line.trim() === '"' + RELAY_OUTPUT + '"')
			) {
				generatedChecked++;
				continue;
			}
			if (name === MANAGED_BUILDER && rel === MANAGED_OUTPUT && i === managedOutputLine) {
				generatedChecked++;
				continue;
			}
			const key = `${name}:${rel}`;
			if (seen.has(key)) continue;
			seen.add(key);
			checked++;

			const repositoryStatic =
				rel === FROM_REPOSITORY_STATIC || rel.startsWith(`${FROM_REPOSITORY_STATIC}/`);
			const fromLayout = layoutSource(rel);
			const full = repositoryStatic
				? path.join(ROOT, rel.slice('linux/'.length))
				: (fromLayout ?? appPath(rel));
			if (!fs.existsSync(full)) {
				errors.push(
					`${pathsManifest.expand('{tools.build}')}/${name}:${i + 1}: copies "${rel}", which does not exist at ` +
						`${path.relative(ROOT, full).split(path.sep).join('/')}. Most of these copies are written "|| true", so the package ` +
						'ships without it and no suite notices — every test here runs against the source ' +
						'tree, not a build.'
				);
			}
		}
	});
}

// ---------------------------------------------------------------------------
// Literal holders read before any manifest is available
// ---------------------------------------------------------------------------
// GitHub reads a workflow's hashFiles() and uses: before any step runs, and
// the Swift launcher tests run without the repository manifest, so these files
// spell repository paths and are declared literal holders that the mover
// rewrites (maintainer policy, 2026-12-19). A path they name in the shared
// folder must exist: a move that missed one would otherwise leave it stale.
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

/**
 * The one anchor id ending with a role suffix, found by role so no product
 * name is typed here.
 * @param {string} suffix The role, such as .shared or .macos.
 * @returns {string} The anchor id.
 */
function anchorByRole(suffix) {
	const found = Object.keys(repoPaths.manifest.anchors).filter((id) => id.endsWith(suffix));
	assert.equal(found.length, 1, `exactly one ${suffix} anchor`);
	return found[0];
}
const SHARED_ID = anchorByRole('.shared');

const RUNTIME_HOLDERS = Object.freeze([
	'{github.workflows}/*.yml',
	'{github}/actions/*/action.yml',
	`{${anchorByRole('.macos')}}/launcher/Tests/**/*.swift`
]);
const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * Turns a literal-holder glob into a matcher of repository-relative paths.
 * @param {string} glob A POSIX glob with * and ** segments.
 * @returns {RegExp}
 */
function holderMatcher(glob) {
	const body = glob
		.split('**/')
		.map((part) => part.split('*').map(escapeRegExp).join('[^/]*'))
		.join('(?:.*/)?');
	return new RegExp(`^${body}$`);
}

/**
 * Lists the shared-folder paths a holder's text names that no tracked file
 * or folder carries (a * segment must match at least one tracked file).
 * @param {string} text The holder's text.
 * @param {{files: Set<string>, dirs: Set<string>, list: string[]}} tree Tracked paths.
 * @returns {string[]} The missing paths, in order.
 */
function missingSharedPaths(text, tree) {
	const shared = escapeRegExp(repoPaths.rel(SHARED_ID));
	const named = new RegExp(`(?<![\\w./-])${shared}(?:/[\\w.*@{}+-]+)*`, 'g');
	const missing = [];
	for (const match of text.matchAll(named)) {
		const spelled = match[0].replace(/\.+$/, '');
		const found = spelled.includes('*')
			? tree.list.some((f) =>
					new RegExp(`^${spelled.split('*').map(escapeRegExp).join('[^/]*')}(?:/.*)?$`).test(f)
				)
			: tree.files.has(spelled) || tree.dirs.has(spelled);
		if (!found) missing.push(spelled);
	}
	return missing;
}

const trackedList = gitPaths(ROOT, ['ls-files', '-z']);
const tracked = { files: new Set(trackedList), dirs: new Set(), list: trackedList };
for (const file of trackedList)
	for (let dir = path.posix.dirname(file); dir !== '.'; dir = path.posix.dirname(dir))
		tracked.dirs.add(dir);

// The check itself refuses a planted stale path and admits a real one.
const sharedRel = repoPaths.rel(SHARED_ID);
assert.deepEqual(
	missingSharedPaths(`run: cat ${sharedRel}/zz_moved_away/data.json`, tracked),
	[`${sharedRel}/zz_moved_away/data.json`],
	'a holder naming a shared path that no longer exists is refused'
);
assert.deepEqual(
	missingSharedPaths(`hashFiles('${repoPaths.rel('i18n', 'data/locales')}/*.json')`, tracked),
	[],
	'a holder naming an existing shared folder by glob is admitted'
);

let holderPaths = 0;
for (const glob of RUNTIME_HOLDERS) {
	if (!repoPaths.manifest.literal_holders.includes(glob))
		errors.push(
			`${glob} must be a literal holder of manifest/paths.json, so the mover rewrites it`
		);
	const matcher = holderMatcher(repoPaths.expand(glob));
	for (const holder of trackedList.filter((f) => matcher.test(f))) {
		const text = readSpelled(path.join(ROOT, holder));
		holderPaths += (text.match(new RegExp(escapeRegExp(sharedRel), 'g')) || []).length;
		for (const missing of missingSharedPaths(text, tracked))
			errors.push(
				`${holder} names ${missing}, which no longer exists: rewrite it to the moved path`
			);
	}
}
if (holderPaths === 0)
	errors.push('the literal holders named no shared path: the holder extraction stopped matching');

if (checked < MIN_PATHS) {
	errors.push(
		`resolved only ${checked} source path(s) (floor ${MIN_PATHS}) — the extraction stopped matching, ` +
			'and this guard would then approve packaging it never inspected'
	);
}

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] packaging source paths:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] ${checked} source path(s) exist and ${generatedChecked} native output reference(s) have admitted generation recipes in ${scripts.length} packaging script(s); ${holderPaths} shared path(s) named by the workflow and Swift literal holders exist.\x1b[0m`
);
