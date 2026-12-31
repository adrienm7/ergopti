// tools/audit/structure/edits.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Explicit Edits
 * DESCRIPTION:
 * The few sites whose new text is a decision rather than a rewrite: a scan
 * over a folder the plan scatters, whose new scope (what it must now include
 * or skip) no path rule can know. Each edit names the file as it stands when
 * the edit runs, the folder whose emptying triggers it (tree-relative), or
 * with `moves` the file whose move does, and its exact text before and after.
 * A `from` the file no longer holds refuses the step instead of passing
 * silently.
 *
 * The tables are the migration's edits.json (migration.cjs), which no step
 * rewrites (plan.cjs NEVER_REWRITTEN): its texts are what the files hold before
 * their step. Only the derived pins stay here: each is computed by a function.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { expand, findRepoRoot } = require('../../lib/repo-paths.cjs');
const { readTables } = require('./migration.cjs');

/** The entries of a table, with the {anchor} a file may start with spelled out. */
const located = (entries) =>
	entries.map((entry) => (entry.file ? { ...entry, file: expand(entry.file) } : entry));
const Tables = readTables('edits');

const FOLDER_EDITS = located(Tables.folderEdits);

/**
 * Files whose path literals are synthetic coordinates, not references to the
 * tree: a fake source root (@C:/repo/shared/config_migrate.lua) that a
 * lexical owner normalizes, compares or derives siblings from. Rewriting some
 * of them to the new layout breaks the arithmetic between the others, and
 * none of them names a file of the repository.
 */
const SYNTHETIC_PATHS = located(Tables.syntheticPaths);

/**
 * The README markers a step writes (Convention P: every driver ships every
 * platform/ sub-folder; one with nothing to put there explains the mechanism
 * it uses instead). A step that moves `moves` into a platform domain writes
 * each listed marker of the drivers without that domain, from its authored
 * source under tools/audit/structure/markers/.
 * @type {{moves: string, file: string}[]}
 */
const PLATFORM_MARKERS = located(Tables.platformMarkers);

/**
 * Text that describes something already published or already run: a
 * released package's payload, a receipt of a past proof. Its paths name the
 * layout of that artifact, not of the tree, so no step rewrites them (v1.0.9
 * still extracts _shared/core/config_schema/migrations.toml; S01 respelled it
 * and Windows Install and launch failed). An entry names a whole file, every
 * file under a prefix, or the regions of a file a pattern matches.
 */
const PUBLISHED_RECORDS = located(Tables.publishedRecords);

/**
 * Tools that name Lua modules in their own tables, compared against the
 * require sites they parse (a menu delegation map keyed by module name):
 * every quoted name of a moved module in them is a module name.
 */
const MODULE_NAME_FILES = located(Tables.moduleNameFiles);

// Tools that name a shared module's method by the record name the menu
// delegation builds, '<module>.<method>': the module part follows the module.
const MODULE_MEMBER_FILES = located(Tables.moduleMemberFiles);

const sha256 = (content) => crypto.createHash('sha256').update(content).digest('hex');

/** The menu producer as its counterexamples pin it: with its former section row. */
function menuProducerPin(raw, holder, lib) {
	const source = lib('tools/lib/drivers/config-key-tokens.cjs').expandConfigKeys(raw);
	const row = holder.match(/const ORIGINAL_SECTION_ROW = `([^`]*)`;/)[1];
	const start = source.indexOf('\n\t\t\t\tlocal ready = group_enabled');
	const end = '\n\t\t\t\ttarget[#target + 1] = row';
	const last = source.indexOf(end, start);
	if ([start, last].includes(-1)) return null;
	return sha256(source.slice(0, start) + row + source.slice(last + end.length));
}

/**
 * The identity of the relay sources, as the relay builder computes it: the Go
 * version, then each source of the module by sorted relative path and SHA-256.
 */
function relaySourcesPin(_goMod, holder, _lib, goModPath) {
	const folder = path.dirname(goModPath);
	const sources = ['proxyrelay', 'cmd/ergopti-proxy-relay'].flatMap((directory) =>
		fs
			.readdirSync(path.join(folder, directory))
			.filter((name) => name.endsWith('.go') && !name.endsWith('_test.go'))
			.map((name) => `${directory}/${name}`)
	);
	const lines = ['go.mod', ...sources]
		.sort()
		.map((source) => `${source}\n${sha256(fs.readFileSync(path.join(folder, source)))}\n`);
	return sha256(`${JSON.parse(holder).go_version}\n${lines.join('')}`);
}

/**
 * The navigation owner's manifest with its sources in the order the builder lists
 * them: by path, so a folder that moves can change it.
 */
const orderedSources = (holder) =>
	holder.replace(/(?<="fingerprint_files":)\[[^\]]*\]/, (list) =>
		JSON.stringify(JSON.parse(list).sort())
	);

/**
 * The identity of the navigation owner's sources and recipe, as the builder's
 * Get-SourceRecipeFingerprint computes it: each fingerprint file by repository
 * path and canonical-LF SHA-256, then the recipe.
 */
function navigationOwnerPin(builder, holder, _lib, builderPath) {
	const root = findRepoRoot(path.dirname(builderPath));
	const posix = (file) => path.relative(root, file).split(path.sep).join('/');
	const folder = builder.match(/^\$sourceDir = Join-Path \$repoRoot "([^"]+)"$/m);
	if (!folder) return null;
	// Recursive, as the builder's Get-ChildItem -Recurse: a component folder
	// (tray_icon/) is a build input like the rest.
	const files = fs
		.readdirSync(path.join(root, folder[1].replaceAll('\\', '/')), {
			withFileTypes: true,
			recursive: true
		})
		.filter((d) => d.isFile() && (/\.(c|h|def)$/.test(d.name) || d.name === 'CMakeLists.txt'))
		.map((d) => posix(path.join(d.parentPath, d.name)))
		.concat(posix(builderPath))
		.sort();
	const { fingerprint_files: listed, build_recipe: recipe } = JSON.parse(holder);
	// The builder rejects a manifest whose list differs from the tree's.
	if (JSON.stringify(listed) !== JSON.stringify(files)) return null;
	const inputs = files.flatMap((file, i) => {
		const text = fs
			.readFileSync(path.join(root, file), 'utf8')
			.replace(/^\uFEFF/, '')
			.replace(/\r\n?/g, '\n');
		return [`input[${i}].path=${file}`, `input[${i}].sha256=${sha256(text).toUpperCase()}`];
	});
	const lines = [
		'ergopti-nav-owner-source-recipe-v1',
		...inputs,
		`recipe.executable=${recipe.executable}`,
		...recipe.arguments.map((argument, i) => `recipe.argument[${i}]=${argument}`)
	];
	return sha256(`${lines.join('\n')}\n`).toUpperCase();
}

// Pins of a value derived from a file rather than of its bytes. repin.cjs
// re-derives each one: the derivation must reproduce the pin from the
// pre-step bytes, or the step stops, so an entry cannot fall behind its test.
// `derive(source, holder, lib, sourcePath)` gets the source file and the pin
// holder as text, `lib(path)` loads a module of the tree being measured, and
// `sourcePath` is the source's absolute path in that tree. `settle(holder)` gives
// a holder whose files moved the form its builder writes, before the derivation.
const DERIVED_PINS = [
	{
		file: 'tools/test/fixtures/personal-section-owner-counterexamples.cjs',
		source: 'apps/ergoptia/src/macos/hotstrings/ui/menu/custom.lua',
		// It pins the producer, read through the config-key source view, with its
		// section row restored to ORIGINAL_SECTION_ROW.
		derive: menuProducerPin
	},
	{
		// source_fingerprint is the identity of the relay sources the committed
		// binary was built from. A step that rewrites only their comments, the
		// module path kept (apply-step.cjs GO_MODULE_PATH), builds the same binary
		// (checked with the pinned Go on S01), so the pin follows them.
		file: 'apps/ergoptia/src/windows/vendor/ergopti-proxy-relay.json',
		source: 'apps/ergoptia/src/common/core/network/native/go/native_http/go.mod',
		derive: relaySourcesPin
	},
	{
		// source_fingerprint_sha256 is the identity of the sources and recipe the
		// tracked DLL was built from. A step moves the sources and rewrites only
		// their comments and the builder's paths; no __FILE__ and no debug record
		// reach the /Brepro DLL, and every Windows CI lane recompiles and tests the
		// moved sources.
		file: 'apps/ergoptia/src/windows/vendor/ergopti_nav_owner.manifest.json',
		source: 'tools/build/build_windows_nav_owner.ps1',
		settle: orderedSources,
		derive: navigationOwnerPin
	},
	...require('./derived-pins.cjs').BUILT_SOURCE_PINS
];

// Receipts designed to be immutable: the Windows cohort input frames and the
// pins of those frames. A step re-pins them only as an explicit
// requalification: repin.cjs reports every old→new pin with the file it
// follows, the runner writes them into the step's commit body, and a pin in
// them that no file of the step accounts for stops the step. The cohorts are
// then requalified on the real Windows PC.
const REQUALIFIED_PINS = located(Tables.requalifiedPins);

// Files whose [detection.<driver>.…] sections key paths relative to that
// driver ("modules/llm/" = macos/modules/llm under [detection.macos.ollama]),
// never to the shared tree the file lives in.
const DRIVER_SECTION_FILES = located(Tables.driverSectionFiles);

module.exports = {
	PLATFORM_MARKERS,
	DRIVER_SECTION_FILES,
	REQUALIFIED_PINS,
	FOLDER_EDITS,
	SYNTHETIC_PATHS,
	MODULE_NAME_FILES,
	PUBLISHED_RECORDS,
	MODULE_MEMBER_FILES,
	DERIVED_PINS
};
