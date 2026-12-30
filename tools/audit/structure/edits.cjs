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

const { expand } = require('../../lib/repo-paths.cjs');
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

// Pins of a value derived from a file rather than of its bytes. repin.cjs
// re-derives each one: the derivation must reproduce the pin from the
// pre-step bytes, or the step stops, so an entry cannot fall behind its test.
// `derive(source, holder, lib, sourcePath)` gets the source file and the pin
// holder as text, `lib(path)` loads a module of the tree being measured, and
// `sourcePath` is the source's absolute path in that tree.
const DERIVED_PINS = [
	{
		file: 'tools/test/fixtures/personal-section-owner-counterexamples.cjs',
		source: 'apps/ergoptia/src/macos/ui/menu/menu_hotstrings_custom.lua',
		why:
			'it pins the producer, read through the config-key source view, with its ' +
			'section row restored to ORIGINAL_SECTION_ROW',
		derive(raw, holder, lib) {
			const { expandConfigKeys } = lib('tools/lib/drivers/config-key-tokens.cjs');
			const source = expandConfigKeys(raw);
			const row = holder.match(/const ORIGINAL_SECTION_ROW = `([^`]*)`;/)[1];
			const start = '\n\t\t\t\tlocal ready = group_enabled';
			const end = '\n\t\t\t\ttarget[#target + 1] = row';
			const at = source.indexOf(start);
			const last = source.indexOf(end, at);
			if (at < 0 || last < 0) return null;
			const original = source.slice(0, at) + row + source.slice(last + end.length);
			return require('node:crypto').createHash('sha256').update(original).digest('hex');
		}
	},
	{
		// The Windows proxy relay manifest pins its sources: the Go pin, then
		// each source of the module by sorted relative path and SHA-256, as the
		// relay builder computes it. A step that rewrites only their comments,
		// the module path kept (apply-step.cjs GO_MODULE_PATH), builds the same
		// binary (checked with the pinned Go on S01), so the pin follows them.
		file: 'apps/ergoptia/src/windows/vendor/ergopti-proxy-relay.json',
		source: 'apps/ergoptia/src/_shared/go/native_http/go.mod',
		why: 'source_fingerprint is the identity of the relay sources the committed binary was built from',
		derive(_goMod, holder, _lib, goModPath) {
			const fs = require('node:fs');
			const path = require('node:path');
			const crypto = require('node:crypto');
			const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
			const module = path.dirname(goModPath);
			const sources = ['go.mod'];
			for (const directory of ['proxyrelay', 'cmd/ergopti-proxy-relay'])
				for (const name of fs.readdirSync(path.join(module, directory)))
					if (name.endsWith('.go') && !name.endsWith('_test.go'))
						sources.push(`${directory}/${name}`);
			let identity = `${JSON.parse(holder).go_version}\n`;
			for (const relative of sources.sort((a, b) => (a < b ? -1 : a > b ? 1 : 0)))
				identity += `${relative}\n${sha(fs.readFileSync(path.join(module, relative)))}\n`;
			return sha(Buffer.from(identity, 'utf8'));
		}
	},
	{
		// The navigation owner manifest pins its sources and recipe as the
		// builder's Get-SourceRecipeFingerprint computes them: each fingerprint
		// file by repository path and canonical-LF SHA-256, then the recipe. A
		// step moves the sources and rewrites only their comments and the
		// builder's paths; no __FILE__ and no debug record reach the /Brepro
		// DLL, and every Windows CI lane recompiles and tests the moved sources.
		file: 'apps/ergoptia/src/windows/vendor/ergopti_nav_owner.manifest.json',
		source: 'tools/build/build_windows_nav_owner.ps1',
		why: 'source_fingerprint_sha256 is the identity of the sources and recipe the tracked DLL was built from',
		derive(builder, holder, _lib, builderPath) {
			const fs = require('node:fs');
			const path = require('node:path');
			const crypto = require('node:crypto');
			const root = path.resolve(path.dirname(builderPath), '..', '..');
			const own = path.relative(root, builderPath).split(path.sep).join('/');
			const dir = builder.match(/^\$sourceDir = Join-Path \$repoRoot "([^"]+)"$/m);
			if (!dir) return null;
			const sourceDir = dir[1].split('\\').join('/');
			// Recursive, as the builder's Get-ChildItem -Recurse: a component folder
			// (tray_icon/) is a build input like the rest.
			const files = fs
				.readdirSync(path.join(root, sourceDir), { withFileTypes: true, recursive: true })
				.filter((d) => d.isFile() && (/\.(c|h|def)$/.test(d.name) || d.name === 'CMakeLists.txt'))
				.map((d) =>
					path.posix.join(
						sourceDir,
						path
							.relative(path.join(root, sourceDir), path.join(d.parentPath, d.name))
							.split(path.sep)
							.join('/')
					)
				)
				.concat(own)
				.sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
			const manifest = JSON.parse(holder);
			// The builder rejects a manifest whose list differs from the tree's.
			if (JSON.stringify(manifest.fingerprint_files) !== JSON.stringify(files)) return null;
			const lines = ['ergopti-nav-owner-source-recipe-v1'];
			files.forEach((f, i) => {
				const text = fs
					.readFileSync(path.join(root, f), 'utf8')
					.replace(/^\uFEFF/, '')
					.replace(/\r\n?/g, '\n');
				lines.push(`input[${i}].path=${f}`);
				lines.push(
					`input[${i}].sha256=${crypto.createHash('sha256').update(text, 'utf8').digest('hex').toUpperCase()}`
				);
			});
			lines.push(`recipe.executable=${manifest.build_recipe.executable}`);
			manifest.build_recipe.arguments.forEach((a, i) => lines.push(`recipe.argument[${i}]=${a}`));
			return crypto
				.createHash('sha256')
				.update(`${lines.join('\n')}\n`, 'utf8')
				.digest('hex')
				.toUpperCase();
		}
	}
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
