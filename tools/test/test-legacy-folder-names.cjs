// tools/test/test-legacy-folder-names.cjs

/**
 * ==============================================================================
 * MODULE: Legacy Folder Names Gate
 * DESCRIPTION:
 * Fails when anything but the one-time migration spells a data folder of an
 * earlier name of the application, or spells a root with another case or a
 * "Plus" form of the name: every app-owned folder takes the application's name
 * (maintainer decision, 2026-12-16), resolved from manifest/products.json
 * through common/core/fs/data/paths/app_dirs.toml.
 *
 * FEATURES & RATIONALE:
 * 1. Old Spellings: the old names are every former folder name of
 *    products.json app.former ({tools.lib}/product/products.cjs formerFolders), so the
 *    gate follows a rename with no list of its own.
 * 2. Owners Only: the TOML, its generated files, the migration modules, their
 *    tests and vectors, the TODO item and the TODO-tests checks
 *    may name the old folders; history ({docs.audits}) and the plans, which quote
 *    the sources of their day, are not rewritten. Every other tracked text file
 *    is read.
 * 3. Hand Spellings Follow the Root: the shell, Python and Go helpers that
 *    cannot read the generated files spell the macOS support root by hand;
 *    each must spell the current one.
 * 4. One Spelling per OS: a root followed by the name in another case, a
 *    former name or a "Plus" form (~/.local/state/Ergopti, ~/Library/Logs/ergopti,
 *    %LOCALAPPDATA%\ErgoptiPlus) is a divergent folder even when no build used
 *    it, so a doc or a fixture cannot drift from the declared name.
 * 6. Behind a Variable: an old folder written after a shell variable, a Lua
 *    concatenation or a Python path expression ($dir/<old>/control) is an
 *    old spelling too, unless its path goes through a layout-owned or
 *    repository folder (lib/, registry/, static/, ../, /ext/ packs).
 * 7. Cannot Pass Vacuously: a planted line of each old and divergent spelling
 *    must be caught before the tree is judged.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const { matching } = require('../lib/path_pattern.cjs');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { data } = require('./lib/app-dirs.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { up } = require('./lib/path_spellings.cjs');

const ROOT = repoPaths.REPO_ROOT;
const OWNERS = new Set([
	repoPaths.expand('{tools.test}/test-macos-config-folder.cjs'),
	repoPaths.expand('{ergoptia.shared}/core/fs/data/paths/app_dirs.toml'),
	repoPaths.expand('{ergoptia.shared}/core/fs/_generated/app_dirs.lua'),
	repoPaths.expand('{ergoptia.windows}/_generated/app_dirs.ahk'),
	repoPaths.expand(
		'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/AppDirs.generated.swift'
	),
	repoPaths.expand('{ergoptia.shared}/settings/engine/migration/legacy_folder_migration_core.lua'),
	repoPaths.expand('{ergoptia.shared}/tests/lua/settings/legacy_folder_migration_contract.lua'),
	repoPaths.expand('{ergoptia.shared}/tests/corpus/paths/legacy_folder_migration_vectors.json'),
	repoPaths.expand('{ergoptia.macos}/core/fs/adapters/legacy_folder_migration.lua'),
	repoPaths.expand('{ergoptia.macos}/tests/unit/core/fs/adapters/test_legacy_folder_migration.lua'),
	repoPaths.expand('{ergoptia.linux}/settings/engine/migration/legacy_folder_migration.lua'),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/settings/migration/test_legacy_folder_migration.lua'
	),
	repoPaths.expand('{ergoptia.windows}/settings/engine/migration/legacy_folder_migration.ahk'),
	repoPaths.expand(
		'{ergoptia.windows}/tests/unit/settings/engine/migration/test_legacy_folder_migration.ahk'
	),
	// The decision names the former owned runtime folder it retired (a dated
	// record, never rewritten).
	repoPaths.expand('{docs.memory}/maintainer-decisions.md'),
	'TODO.md',
	'TODO-tests-linux.md',
	'TODO-tests-macos.md',
	'TODO-tests-windows.md',
	repoPaths.expand('{tools.test}/test-legacy-folder-names.cjs')
]);
const HISTORY = matching`^{docs.audits}/`;
const PLANS = `${repoPaths.rel('docs.plans')}/`;
// A rename leaves the plans as written, so this gate cannot ask them for the new
// name: a list of 2026-12-26 that quoted a source kept the rename drill red.
assert(
	require('../lib/product/products.cjs').manifest.literal_holders.exclude.includes(`${PLANS}**`),
	'a rename rewrites the plans again: this gate must read it again too'
);
// The helpers that cannot read the generated files and spell the macOS
// support root themselves.
const HAND_SPELLED_SUPPORT =
	/(^|\/)(ensure-[^/]+\.sh|native_python_bootstrap\.sh|managed_ollama_runtime\.py|managed_ollama_hint\.py|network_bootstrap_posix\.go)$/;

const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const SEP = '[\\\\/]+';

// Every former folder name (products.json app.former, both spellings).
const FORMER = require('../lib/product/products.cjs')
	.formerFolders()
	.flatMap((entry) => [entry.file_stem, entry.folder]);

/** The regular expressions of every old data-folder spelling. */
function oldSpellings() {
	const windows = data.migration.windows;
	const rows = [];
	const add = (label, source) => rows.push({ label, pattern: new RegExp(source) });
	// The old managed Ollama folders, one pair per former name (the codegen's
	// legacy_ollama_folder_suffix and legacy_ollama_stem_suffix).
	for (const entry of require('../lib/product/products.cjs').formerFolders())
		for (const folder of [
			entry.folder + windows.legacy_ollama_folder_suffix,
			entry.file_stem + windows.legacy_ollama_stem_suffix
		])
			add(folder, `${escape(folder)}(?![\\w-])`);
	for (const name of [...new Set(FORMER)]) {
		add(
			`%${windows.legacy_paths_file_base}%\\${name}\\paths.toml`,
			`(?<!LOCAL)${escape(windows.legacy_paths_file_base)}%?${SEP}${escape(name)}${SEP}paths\\.toml`
		);
		add(`A_AppData ${name}`, `A_AppData\\s*\\.\\s*"\\\\${escape(name)}(?![\\w-])`);
	}
	return rows.concat(divergentSpellings(), variableSpellings());
}

// The XDG folder spellings of every former name (products.json app.former).
const FORMER_XDG = [
	...new Set(
		require('../lib/product/products.cjs')
			.formerFolders()
			.map((e) => e.folder)
	)
];

/**
 * The regular expressions of an old XDG folder written after a variable or an
 * expression that names an XDG base or an application data root (feature 6):
 * `$XDG_RUNTIME_DIR/<old>`, `"$config_home/<old>/hotstrings"`,
 * `data_home .. "/<old>/apps"`, `root / "config/<old>"`. A folder after any
 * other expression is not judged: the layout tree and the repository share
 * the old names (static/ and ergopti, {ergoptia}, ../ergopti, the XKB
 * extension root), so only a base that names application data is an old
 * application folder.
 */
function variableSpellings() {
	const names = [...FORMER_XDG]
		.sort((a, b) => b.length - a.length)
		.map(escape)
		.join('|');
	const end = '(?![\\w.-])';
	// The expression before the folder names an XDG base or a data root.
	// share/<old> is the installed program's data (/usr/share), not an XDG folder.
	const base = '(?:xdg|config|state|data|cache|runtime)';
	const forms = [
		[
			'shell variable',
			`\\$\\{?[A-Za-z_]*${base}[A-Za-z0-9_]*(?::-[^}]*)?\\}?${SEP}(?:${names})${end}`
		],
		[
			'Lua concatenation',
			`[A-Za-z_.()'"]*${base}[A-Za-z0-9_.()'"]*\\s*\\.\\.\\s*["']${SEP}(?:${names})${end}`
		],
		['XDG-relative string', `["'](?:config|state|cache|data|runtime)\\/(?:${names})${end}`]
	];
	return forms.map(([label, source]) => ({
		label: `old folder after a ${label}`,
		pattern: new RegExp(source, 'i')
	}));
}

/**
 * The regular expressions of an OS root followed by the application name in
 * another case, a former name, or a "Plus" form (feature 5). Each captures
 * the folder name as `name`; `allowed` keeps only the OS spelling of the
 * current name.
 */
function divergentSpellings() {
	const anyCase = (name) =>
		[...name]
			.map((char) =>
				/[a-z]/i.test(char) ? `[${char.toLowerCase()}${char.toUpperCase()}]` : escape(char)
			)
			.join('');
	const names = [
		...new Set([data.app.linux_folder_name, ...FORMER.map((name) => name.toLowerCase())])
	]
		.sort((a, b) => b.length - a.length)
		.map(anyCase)
		.join('|');
	const leaf = `(?<name>(?:${names})(?:[_-]?${anyCase('plus')})?)(?![\\w-])`;
	const linux = data.app.linux_folder_name;
	const app = data.app.folder_name;
	return [
		{
			label: `Linux root not named "${linux}"`,
			pattern: new RegExp(
				`(?:\\.local${SEP}(?:state|share)|\\.cache|\\.config|XDG_[A-Z]+_(?:HOME|DIR)\\}?(?::-[^}]*\\})?)${SEP}${leaf}`,
				'g'
			),
			allowed: (groups) => groups.name === linux
		},
		{
			label: `macOS root not named "${app}"`,
			pattern: new RegExp(
				`Library${SEP}(?:Logs|Caches|Preferences|Application Support)${SEP}${leaf}`,
				'g'
			),
			allowed: (groups) => groups.name === app
		},
		{
			label: `Windows root not named "${app}"`,
			pattern: new RegExp(
				`(?:LOCALAPPDATA|LocalAppData|AppData${SEP}(?:Local|Roaming)|(?<!LOCAL)APPDATA|A_AppData)%?["']?\\)?\\s*(?:\\.\\s*"|,\\s*['"]|${SEP})${SEP.replace('+', '*')}${leaf}`,
				'g'
			),
			allowed: (groups) => groups.name === app
		}
	];
}

// Every former and current name, from the manifest: a word typed here would miss
// the renamed application's own name (the product rename drill).
const NAMES = [...FORMER, data.app.linux_folder_name, data.app.folder_name];
const EVERY_NAME = new RegExp([...new Set(NAMES)].map(escape).join('|'), 'i');
/** Every line of a text that spells an old or a divergent folder. */
function findings(text, rows) {
	const out = [];
	text.split('\n').forEach((line, index) => {
		if (!EVERY_NAME.test(line)) return;
		for (const row of rows) {
			const hit = row.allowed
				? [...line.matchAll(row.pattern)].some((match) => !row.allowed(match.groups))
				: row.pattern.test(line);
			if (hit) out.push({ line: index + 1, label: row.label, text: line.trim() });
		}
	});
	return out;
}

const rows = oldSpellings();
// Every row looks for one of the names, so a line without any spells none.
assert.ok(
	rows.every((row) => EVERY_NAME.test(row.pattern.source.replace(/\[(\w)\w\]/g, '$1'))),
	'a row that looks for no known name would never be tried'
);

// 6. Cannot pass vacuously: every spelling is caught in a planted line, and
// the owned runtime and the new names are not.
for (const planted of [
	'~/.config/ergopti_plus/config.toml',
	'~/Library/Logs/ergopti_plus/launcher.log',
	'~/Library/Caches/ergopti_plus/metrics',
	'~/Library/Application Support/ergopti_plus/control',
	'~/Library/Application Support/ErgoptiPlus/paths.toml',
	'%LOCALAPPDATA%\\ergopti_plus_ollama',
	'%LOCALAPPDATA%\\Ergopti-ollama\\versions',
	'%APPDATA%\\Ergopti\\paths.toml',
	'EnvGet("LOCALAPPDATA") . "\\ergopti_plus\\cache"',
	'path.join(process.env.LOCALAPPDATA, "ergopti_plus", "logs")',
	'A_AppData . "\\Ergopti\\paths.toml"',
	'~/.local/state/ergopti_plus/logs',
	'${XDG_STATE_HOME}/ergopti_plus/logs',
	'~/.local/state/Ergopti/logs',
	'${XDG_CONFIG_HOME:-$HOME/.config}/ErgoptiPlus/config.toml',
	'~/Library/Logs/ergopti/launcher.log',
	'$HOME/Library/Caches/ergopti/dev/db.sqlite',
	'~/Library/Application Support/ErgoptiPlus/paths.toml',
	'~/Library/Application Support/Ergopti/config/hotstrings',
	'$HOME/Library/Application Support/Ergopti/config',
	'~/.config/Ergopti/hammerspoon',
	'%LOCALAPPDATA%\\ErgoptiPlus\\logs',
	'EnvGet("LOCALAPPDATA") . "\\ergopti\\logs"',
	'C:\\Users\\me\\AppData\\Roaming\\ErgoptiPlus\\logs',
	'%APPDATA%\\ErgoptiPlus\\config.ini',
	'~/Library/Preferences/ErgoptiPlus/state',
	'~/Library/Application Support/ErgoptiPlus/LeaseGuardian',
	// Since the runtime 16.3.0-ergopti.8 names the Ergopti root, its former
	// system tree and per-user home are old spellings too.
	'/Library/Application Support/ErgoptiPlus/Runtime',
	'~/Library/Application Support/ErgoptiPlus/karabiner/karabiner.json',
	// The single-name folders of the builds up to 1.2.0 (maintainer decision,
	// 2026-12-16: every folder takes the application's name).
	'~/Library/Application Support/Ergopti/paths.toml',
	'~/Library/Application Support/Ergopti/karabiner/karabiner.json',
	'~/Library/Logs/Ergopti/launcher.log',
	'$HOME/Library/Caches/Ergopti/dev',
	'~/.config/ergopti/hammerspoon/config.toml',
	'%LOCALAPPDATA%\\Ergopti\\logs',
	'EnvGet("LOCALAPPDATA") . "\\Ergopti\\cache"',
	'~/.local/state/ergopti/logs',
	'~/.local/share/ergopti/ollama',
	'${XDG_CONFIG_HOME}/ergopti/config.toml',
	// An old folder after a variable or an expression (feature 6).
	'folder="$XDG_RUNTIME_DIR/ergopti/control"',
	'CONFIG_DIR="${CONFIG_ROOT}/ergopti/hotstrings"',
	'local path = data_home .. "/ergopti/apps/x.sh"',
	'(self.case / "config/ergopti").mkdir(parents=True)',
	'local dir = assert(os.getenv("XDG_CONFIG_HOME")) .. "/ergopti"',
	'mkdir -p "$XDG_RUNTIME_DIR/ergopti_plus"'
])
	assert(findings(planted, rows).length > 0, `the gate must catch: ${planted}`);
for (const allowed of [
	`/Library/Application Support/${data.app.folder_name}/Runtime`,
	`~/Library/Application Support/${data.app.folder_name}/karabiner/karabiner.json`,
	`~/.config/${data.app.linux_folder_name}`,
	`~/.config/${data.app.linux_folder_name}/hammerspoon/config.toml`,
	`~/Library/Application Support/${data.app.folder_name}/paths.toml`,
	`~/Library/Logs/${data.app.folder_name}/launcher.log`,
	`%LOCALAPPDATA%\\${data.app.folder_name}\\logs`,
	`%LOCALAPPDATA%\\${data.app.folder_name}\\ollama`,
	`~/.local/state/${data.app.linux_folder_name}/logs`,
	'${XDG_RUNTIME_DIR}/ergopti-proof',
	'~/.cache/ergopti_updater_etag_main.txt',
	repoPaths.expand('{ergoptia.shared}'),
	'layout = "ergopti_plus"',
	// Layout-owned and repository paths keep the layout's name.
	'LIB_DIR="${PREFIX}/lib/ergopti"',
	'local pack = "/ext/ergopti/hotstrings/rolls.toml"',
	'cp -r "${SRC}/x" "${E2E_HOME}/ergopti/"',
	`"${up(2)}ergopti/linux/xkb_generation/data"`,
	'FORMER_LAUNCHER=/usr/bin/ergopti',
	'lock = dir .. "/ergopti.lock"',
	'"$dir/ergopti-boot-ready"',
	'STATIC_DIR / "ergopti_plus" / "common"',
	'PACKAGE_DIR="$EXTENSIONS_ROOT/ergopti"',
	'BUILD_IDENTITY_FILE = "share/ergopti/native-build-ids.json"'
])
	assert.deepEqual(findings(allowed, rows), [], `the gate must allow: ${allowed}`);

const tracked = execFileSync('git', ['ls-files', '-z'], { cwd: ROOT, maxBuffer: 1 << 28 })
	.toString()
	.split('\0')
	.filter(Boolean)
	.filter((file) => !OWNERS.has(file) && !HISTORY.test(file) && !file.startsWith(PLANS))
	.filter(
		(file) =>
			!/\.(png|jpe?g|gif|ico|icns|webp|woff2?|ttf|otf|zip|gz|exe|dll|bin|mp4|webm|keylayout|pdf)$/i.test(
				file
			)
	);

const failures = [];
const support = `Application Support/${data.app.folder_name}`;
let handSpelled = 0;
for (const file of tracked) {
	let text;
	try {
		text = fs.readFileSync(path.join(ROOT, file), 'utf8');
	} catch {
		continue;
	}
	for (const found of findings(text, rows))
		failures.push(`${file}:${found.line}: ${found.label}: ${found.text}`);
	if (HAND_SPELLED_SUPPORT.test(file) && /Application Support\//.test(text)) {
		handSpelled++;
		for (const match of text.matchAll(/Application Support\/([A-Za-z_]+)/g))
			if (match[1] !== data.app.folder_name)
				failures.push(
					`${file}: spells "Application Support/${match[1]}", not the support root "${support}"`
				);
	}
}

if (failures.length) {
	console.error(`[ERROR] ${failures.length} old data-folder spelling(s) outside the migration:`);
	for (const failure of failures) console.error('  ' + failure);
	process.exit(1);
}
console.log(
	`[OK] no old data-folder name outside the migration (${tracked.length} files, ${rows.length} spellings, ${handSpelled} hand-spelled support roots).`
);
