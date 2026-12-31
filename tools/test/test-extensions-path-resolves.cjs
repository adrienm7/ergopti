// tools/test/test-extensions-path-resolves.cjs

/**
 * ==============================================================================
 * MODULE: Extension-Pack Path Resolution Gate
 * DESCRIPTION:
 * Every site that resolves the bundled extension-pack tree must land on a
 * directory that really contains a pack. This gate resolves each expression
 * against the working tree and asserts the target exists — it never settles for
 * "the string looks plausible".
 *
 * ROOT CAUSE ENCODED:
 * static/extensions/ ceased to exist when static/ was reorganised into
 * apps/ergoptia/. Six consumers were not updated, and every one of them
 * failed silently:
 *   - the AHK `#Include *i` suppressed the missing-file error, so
 *     BuildExtMenu_ergopti_demo() was never defined;
 *   - three AHK read sites guarded with DirExist() and became no-ops;
 *   - two macOS sites guarded with hs.fs.attributes and became no-ops;
 *   - build_static_bundle.py warned-and-continued, so the shipped .exe carried
 *     zero extension packs while CI stayed green.
 * The extensions submenu therefore never rendered on Windows or macOS, and
 * nothing anywhere went red.
 *
 * FEATURES & RATIONALE:
 * 1. Resolution, not spelling: each path is computed and probed with existsSync,
 *    which is the only check that could have caught the original break.
 * 2. Anchor file: the probe looks for the bundled pack's manifest, so an empty
 *    directory cannot satisfy it.
 * 3. Single-resolver rule: the AHK driver must reach the tree through the one
 *    _ExtensionsDir global. Three independent derivations is what let the sites
 *    drift apart in the first place.
 * 4. An example, not a feature: the demo pack documents how to write an
 *    extension, so no package of the three systems may carry it.
 * 5. Ratchet: the pre-reorg literal may not reappear anywhere in the driver or
 *    the build tooling.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { stripComments, scriptTokens } = require('../lib/drivers/script-source.cjs');

const repoPaths = require('../lib/repo-paths.cjs');
const { appPath } = require('../lib/paths.cjs');

const ROOT = repoPaths.REPO_ROOT;

// The anchor: a directory only counts as the extensions tree if it holds a pack.
const ANCHOR_REL = path.join('ergopti-demo', 'manifest.toml');

const errors = [];
const notes = [];

/** Reads a repo-relative file, or null when absent. */
function read(rel) {
	const full = path.join(ROOT, rel);
	return fs.existsSync(full) ? fs.readFileSync(full, 'utf8') : null;
}

/** Asserts that `dir` is the extensions tree (exists and contains the anchor). */
function assertIsExtensionsTree(label, dir) {
	if (!fs.existsSync(dir)) {
		errors.push(`${label}: resolves to "${dir}", which does not exist.`);
		return false;
	}
	if (!fs.existsSync(path.join(dir, ANCHOR_REL))) {
		errors.push(
			`${label}: resolves to "${dir}", which exists but does not contain ` +
				`${ANCHOR_REL} — an empty directory must not satisfy this check.`
		);
		return false;
	}
	notes.push(`${label} → ${path.relative(ROOT, dir).replace(/\\/g, '/')}`);
	return true;
}

// ─── 0. The tree itself ───────────────────────────────────────────────────────

const CANONICAL = appPath('extensions');
assertIsExtensionsTree('canonical tree', CANONICAL);

// ─── 1. Windows: the single resolver ─────────────────────────────────────────

const entry = read('apps/ergoptia/src/windows/Ergoptia.ahk');
if (!entry) {
	errors.push('windows/Ergoptia.ahk is unreadable.');
} else {
	// _AppDir is the app folder (of the clone or of the bundle); the global
	// must append extensions.
	const m = entry.match(/global\s+_ExtensionsDir\s*:=\s*_AppDir\s*\.\s*"([^"]+)"/);
	if (!m) {
		errors.push(
			'windows/Ergoptia.ahk: no `global _ExtensionsDir := _AppDir . "…"` found. ' +
				'The AHK driver must resolve the extensions root exactly once.'
		);
	} else {
		const suffix = m[1].replace(/\\/g, path.sep).replace(/^[\\/]+/, '');
		assertIsExtensionsTree('windows _ExtensionsDir', appPath(suffix));
	}

	// The bundled pack's shortcut menu is pulled in by a relative #Include, which
	// resolves against the including file's own directory.
	const inc = entry.match(/#Include\s+\*i\s+([^\r\n]+extensions[^\r\n]+)/);
	if (!inc) {
		errors.push('windows/Ergoptia.ahk: no `#Include *i …extensions…` line found.');
	} else {
		const relInclude = inc[1].trim().replace(/\\/g, path.sep);
		const resolved = path.resolve(appPath('windows'), relInclude);
		if (!fs.existsSync(resolved)) {
			errors.push(
				`windows/Ergoptia.ahk: "#Include *i ${inc[1].trim()}" resolves to ` +
					`"${resolved}", which does not exist. *i suppresses the error, so this ` +
					'is silent at runtime — BuildExtMenu_* is simply never defined.'
			);
		} else {
			notes.push('windows extension #Include resolves');
		}
	}
}

// ─── 2. Windows: no second derivation ────────────────────────────────────────

const AHK_READ_SITES = [
	'apps/ergoptia/src/windows/shortcuts/ui/menu/shortcuts.ahk',
	'apps/ergoptia/src/windows/hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk'
];

for (const rel of AHK_READ_SITES) {
	const src = read(rel);
	if (src === null) {
		errors.push(`${rel}: expected read site is missing — update the list or restore the file.`);
		continue;
	}
	if (
		!scriptTokens(src, '.ahk').some(
			(token) => token.kind === 'identifier' && token.value === '_ExtensionsDir'
		)
	) {
		errors.push(
			`${rel}: reads the extensions tree without going through _ExtensionsDir. ` +
				'One resolver only — three independent derivations is the original defect.'
		);
	}
}

/** Keeps executable identifiers/punctuation; literal diagnostic prose proves no route. */
function ahkCode(source) {
	const clean = stripComments(source, '.ahk');
	let out = '',
		previous = 0;
	for (const token of scriptTokens(clean, '.ahk')) {
		if (token.kind !== 'string') continue;
		out +=
			clean.slice(previous, token.start) +
			clean.slice(token.start, token.end).replace(/[^\n]/g, ' ');
		previous = token.end;
	}
	return out + clean.slice(previous);
}

/** Reads one actual AHK function body with balanced code braces, not string braces. */
function ahkFunction(source, name) {
	const tokens = scriptTokens(source, '.ahk');
	for (let i = 0; i < tokens.length; i += 1) {
		if (tokens[i].kind !== 'identifier' || tokens[i].value !== name || tokens[i + 1]?.value !== '(')
			continue;
		const line = source.slice(source.lastIndexOf('\n', tokens[i].start - 1) + 1, tokens[i].start);
		if (line.trim() !== '') continue;
		let j = i + 1,
			depth = 0;
		for (; j < tokens.length; j += 1) {
			if (tokens[j].kind !== 'symbol') continue;
			if (tokens[j].value === '(') depth += 1;
			if (tokens[j].value === ')' && --depth === 0) break;
		}
		if (tokens[j + 1]?.value !== '{') continue;
		const start = tokens[++j].end;
		depth = 1;
		for (j += 1; j < tokens.length; j += 1) {
			if (tokens[j].kind !== 'symbol') continue;
			if (tokens[j].value === '{') depth += 1;
			if (tokens[j].value === '}' && --depth === 0) {
				return ahkCode(source.slice(start, tokens[j].start));
			}
		}
	}
	return '';
}

/** Checks the boot-owned catalogue route replacing the old menu directory scan. */
function catalogueRouteErrors(input) {
	const failures = [];
	const check = (valid, message) => {
		if (!valid) failures.push(message);
	};
	const boot = ahkCode(input.entry);
	check(
		/_HotstringExtensionPacks\s*:=\s*HotstringExtensions_Prepare\(Features,\s*HotstringExtensions_Roots\(_ConfigDir,\s*_ExtensionsDir\)\)/.test(
			boot
		),
		'boot catalogue must derive its bundled root from _ExtensionsDir'
	);
	const roots = ahkFunction(input.owner, 'HotstringExtensions_Roots');
	check(
		/Roots\s*:=\s*\[BundledRoot\]/.test(roots) && /return Roots\b/.test(roots),
		'discovery roots must retain the supplied bundled root'
	);
	const prepare = ahkFunction(input.owner, 'HotstringExtensions_Prepare');
	check(
		/Packs\s*:=\s*HotstringExtensions_Scan\(Roots,\s*_HotstringExtensions_LeftOut\)/.test(
			prepare
		) && /return Packs\b/.test(prepare),
		'catalogue preparation must publish the packs scanned from its roots and report those left out'
	);
	check(
		prepare.length > 0 &&
			/_HotstringBoundSources\s*:=\s*HotstringExtensions_RouteBound\(Packs\)/.test(prepare) &&
			!/bound files are not loaded/i.test(stripComments(input.owner, '.ahk')),
		'committed bound-source routes must not be reported as unsupported'
	);
	const scan = ahkFunction(input.owner, 'HotstringExtensions_Scan');
	check(
		/for Root in Roots\b/.test(scan) && /FSListDirectoryStrict\(Root,\s*true\)/.test(scan),
		'pack scanner must read the supplied discovery roots'
	);
	const cache = ahkFunction(input.menu, '_HS_PreScanExtensions');
	check(
		/_HS_ExtensionsCache\s*:=\s*_HotstringExtensionPacks\b/.test(cache),
		'hotstrings menu must consume the boot-owned catalogue'
	);
	check(
		!/\b(?:DirExist|FSListDirectoryStrict|HotstringExtensions_Scan)\s*\(|\bLoop\s+Files\b/.test(
			cache
		),
		'hotstrings menu must not add an independent directory scan'
	);
	const rows = ahkFunction(input.menu, '_HS_ExtensionRows');
	check(
		/_HS_PreScanExtensions\(\)/.test(rows) && /for _, Ext in _HS_ExtensionsCache\b/.test(rows),
		'extension rows must use the populated catalogue cache'
	);
	return failures;
}

const catalogue = {
	entry: entry || '',
	owner: read('apps/ergoptia/src/windows/hotstrings/engine/catalogue/extension_packs.ahk') || '',
	menu: read('apps/ergoptia/src/windows/hotstrings/ui/menu/hotstrings.ahk') || ''
};
for (const failure of catalogueRouteErrors(catalogue))
	errors.push(`Windows catalogue: ${failure}.`);
const catalogueMutations = [
	[
		'entry',
		'HotstringExtensions_Roots(_ConfigDir, _ExtensionsDir)',
		'HotstringExtensions_Roots(_ConfigDir, OtherRoot)'
	],
	['owner', 'Roots := [BundledRoot]', 'Roots := []'],
	[
		'owner',
		'HotstringExtensions_Scan(Roots, _HotstringExtensions_LeftOut)',
		'HotstringExtensions_Scan([], _HotstringExtensions_LeftOut)'
	],
	[
		'owner',
		'_HotstringBoundSources := HotstringExtensions_RouteBound(Packs)',
		'_HotstringBoundSources := HotstringExtensions_RouteBound(Packs)\n' +
			'LoggerWarn("HotstringExtensions", "bound files are not loaded")'
	],
	['owner', 'FSListDirectoryStrict(Root, true)', 'FSListDirectoryStrict(OtherRoot, true)'],
	['menu', '_HS_ExtensionsCache := _HotstringExtensionPacks', '_HS_ExtensionsCache := []'],
	[
		'menu',
		'_HS_ExtensionsCache := _HotstringExtensionPacks',
		'Description := "_HS_ExtensionsCache := _HotstringExtensionPacks"'
	],
	[
		'menu',
		'_HS_ExtensionsCache := _HotstringExtensionPacks',
		'_HS_ExtensionsCache := _HotstringExtensionPacks\nDirExist("other")'
	],
	['menu', '_HS_PreScanExtensions()\n', '_HS_PreScanExtensions_Disconnected()\n']
];
for (const [field, needle, replacement] of catalogueMutations) {
	const copy = { ...catalogue };
	if (!copy[field].includes(needle)) {
		errors.push(`Windows catalogue mutation selector missing: ${needle}`);
		continue;
	}
	copy[field] = copy[field].replace(needle, replacement);
	if (catalogueRouteErrors(copy).length === 0)
		errors.push(`Windows catalogue mutation escaped: ${needle}`);
}
if (catalogueRouteErrors(catalogue).length === 0)
	notes.push('Windows boot catalogue reaches hotstrings menu without a second resolver');

// ─── 3. macOS: base_dir is the driver root, so exactly one ".." ──────────────

// hotstring_counter.lua and menu_shortcuts.lua left this list when they
// stopped walking the tree: both read the packs the boot catalogue discovered
// (section 3b), so the bundled tree has one resolver there too.
const MAC_SITES = ['apps/ergoptia/src/macos/init.lua'];

const MAC_DRIVER_ROOT = appPath('macos');
let macSitesSeen = 0;

for (const rel of MAC_SITES) {
	const src = read(rel);
	if (src === null) {
		errors.push(`${rel}: expected read site is missing — update the list or restore the file.`);
		continue;
	}
	// Capture every "…extensions…" relative expression appended to a base_dir.
	const matches = [...src.matchAll(/base_dir\s*\.\.\s*"([^"]*extensions[^"]*)"/g)];
	if (matches.length === 0) {
		errors.push(
			`${rel}: no base_dir-relative extensions path found — did the expression change shape?`
		);
		continue;
	}
	for (const m of matches) {
		macSitesSeen++;
		const resolved = path.resolve(MAC_DRIVER_ROOT, m[1]);
		assertIsExtensionsTree(`${path.basename(rel)} ("${m[1]}")`, resolved);
	}
}

if (macSitesSeen === 0) {
	errors.push('no macOS extensions expression was checked — the selector is stale, not the tree.');
}

// ─── 3b. Lua discovery owners: the bundled root beside common ───────────────

// Both Lua drivers discover packs from the shared root's sibling, the one anchor
// their path owners already probe. Resolved from the real common directory.
const LUA_DISCOVERY_OWNERS = [
	'apps/ergoptia/src/macos/hotstrings/engine/catalogue/extension_packs.lua',
	'apps/ergoptia/src/linux/core/fs/engine/paths.lua'
];
for (const rel of LUA_DISCOVERY_OWNERS) {
	const src = read(rel);
	if (src === null) {
		errors.push(
			`${rel}: expected discovery owner is missing — update the list or restore the file.`
		);
		continue;
	}
	const code = stripComments(src, '.lua');
	const matches = [...code.matchAll(/shared\s*\.\.\s*"([^"]*extensions[^"]*)"/g)];
	if (matches.length !== 1) {
		errors.push(
			`${rel}: expected exactly one shared-relative extensions root, found ${matches.length}.`
		);
		continue;
	}
	assertIsExtensionsTree(`${rel} ("${matches[0][1]}")`, appPath('common', matches[0][1]));
}

// ─── 4. The demo pack is an example: no application ships it ─────────────────

// The documentation shows it (maintainer, 2026-12-31). Each package is built from
// a list of repository trees; none of them may hold the pack or lie inside it.
const EXAMPLE_REL = repoPaths.rel('ergoptia.extensions', path.dirname(ANCHOR_REL));

/** The trees that would put the example into a package. */
function shipsExample(trees) {
	const within = (inner, outer) => `${inner}/`.startsWith(`${outer.replace(/\/+$/, '')}/`);
	return trees.filter((tree) => within(EXAMPLE_REL, tree) || within(tree, EXAMPLE_REL));
}

/** What Ahk2Exe compiles: the source without the blocks it is told to leave out. */
const compiledSource = (source) =>
	source.replace(/^;@Ahk2Exe-IgnoreBegin$[\s\S]*?^;@Ahk2Exe-IgnoreEnd$/gm, '');

/** Every tree the Linux builder copies, its variables resolved. */
function linuxTrees(script) {
	const roots = { LINUX_SRC: 'ergoptia.linux', SHARED_SRC: 'ergoptia.shared' };
	return [...script.matchAll(/^\s*copy_tree "\$\{(\w+)\}\/([^"]*)"/gm)].map(([, name, rest]) =>
		name === 'REPO_ROOT' ? rest : `${repoPaths.rel(roots[name])}/${rest}`
	);
}

const packages = {
	Windows: JSON.parse(read('tools/build/windows_bundle_manifest.json')).include.map(({ source }) =>
		repoPaths.expand(source)
	),
	macOS: JSON.parse(read('tools/build/macos-bundle-manifest.json')).trees.map(
		({ source }) => source
	),
	Linux: linuxTrees(read('tools/build/build-linux-driver.sh'))
};
for (const [system, trees] of Object.entries(packages)) {
	if (
		!trees.some((tree) => `${tree.replace(/\/+$/, '')}/` === `${repoPaths.rel('ergoptia.shared')}/`)
	)
		errors.push(
			`${system}: the package no longer lists the shared tree; this check reads the wrong list.`
		);
	for (const tree of shipsExample(trees))
		errors.push(`${system}: the package ships ${tree}, which holds the example extension.`);
	if (shipsExample([...trees, 'apps/ergoptia/src']).length === shipsExample(trees).length)
		errors.push(`${system}: a tree that holds the example extension is not seen.`);
}
if (/#Include[^\r\n]*extensions[\\/]/.test(compiledSource(entry || '')))
	errors.push('windows/Ergoptia.ahk: the compiled application includes an extension menu.');
notes.push('no application ships the example extension');

// The bundler must not silently skip a declared tree: that is what kept CI green.
const bundler = read('tools/build/build_static_bundle.py') || '';
if (/WARN: missing/.test(bundler) || !/include source '.*' does not exist/.test(bundler)) {
	errors.push(
		'build_static_bundle.py must refuse a missing include source instead of ' +
			'warning and continuing. A declared tree is a runtime dependency of the ' +
			'compiled driver, so a missing one must fail the build.'
	);
}

// ─── 5. Ratchet: the pre-reorg literal must not come back ────────────────────

const RATCHET_TREES = [
	'apps/ergoptia/src/windows',
	'apps/ergoptia/src/macos',
	'apps/ergoptia/src/linux',
	'tools'
];
const RATCHET_EXTS = new Set(['.ahk', '.lua', '.py', '.js', '.cjs', '.mjs', '.sh']);
const SKIP_DIRS = new Set(['node_modules', 'vendor', '_generated', 'build', 'tests', '.git']);

/** Recursively collects source files under a repo-relative directory. */
function collect(relDir, out = []) {
	const full = path.join(ROOT, relDir);
	if (!fs.existsSync(full)) return out;
	for (const e of fs.readdirSync(full, { withFileTypes: true })) {
		if (e.isDirectory()) {
			if (SKIP_DIRS.has(e.name)) continue;
			collect(path.join(relDir, e.name), out);
		} else if (RATCHET_EXTS.has(path.extname(e.name))) {
			out.push(path.join(relDir, e.name));
		}
	}
	return out;
}

// Matches the dead prefix in either slash style, but not the live
// apps/ergoptia/src/extensions.
const DEAD_RE = /static[\\/]extensions/;

// Comment markers per language. The ratchet must look at CODE only: this file
// and several drivers legitimately name the dead path in prose while explaining
// the bug, and a ratchet that counts comments is a documented foot-gun in this
// repo (the hs.* purity counter has exactly that defect).
const COMMENT_MARKERS = {
	'.ahk': [';'],
	'.lua': ['--'],
	'.py': ['#'],
	'.sh': ['#'],
	'.js': ['//'],
	'.cjs': ['//'],
	'.mjs': ['//']
};

/** Returns the code part of a line, with any trailing comment removed. */
function codeOnly(line, ext) {
	let out = line;
	for (const marker of COMMENT_MARKERS[ext] || []) {
		const at = out.indexOf(marker);
		if (at !== -1) out = out.slice(0, at);
	}
	return out;
}

// This gate names the dead path in its own docstring and error messages.
const SELF_REL = path.relative(ROOT, __filename);

let ratchetFilesScanned = 0;

for (const tree of RATCHET_TREES) {
	for (const rel of collect(tree)) {
		if (path.normalize(rel) === path.normalize(SELF_REL)) continue;
		ratchetFilesScanned++;
		const ext = path.extname(rel);
		const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
		for (const [i, line] of src.split('\n').entries()) {
			if (DEAD_RE.test(codeOnly(line, ext))) {
				errors.push(
					`${rel.replace(/\\/g, '/')}:${i + 1}: references the pre-reorg ` +
						'"static/extensions" path in CODE, which has not existed since the static/ reorg.'
				);
			}
		}
	}
}

if (ratchetFilesScanned === 0) {
	errors.push('the ratchet scanned zero files — the selector is wrong, not the tree.');
}

// ─── Report ──────────────────────────────────────────────────────────────────

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] Extension-pack paths do not resolve:\x1b[0m');
	for (const e of errors) console.error('  - ' + e);
	process.exit(1);
}

for (const n of notes) console.log('  pass  ' + n);
console.log(
	`\x1b[32m[OK] Every extension-pack path resolves to a real pack ` +
		`(${notes.length} site(s); ratchet clean over ${ratchetFilesScanned} files).\x1b[0m`
);
