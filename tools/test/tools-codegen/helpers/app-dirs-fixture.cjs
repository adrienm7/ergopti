// tools/test/tools-codegen/helpers/app-dirs-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Application Folders Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-app-dirs.cjs on a fixture declaration and product
 * manifest, then reads the three generated files back the way their consumers
 * do (LuaJIT loads the Lua table; the AHK functions and Swift constants are
 * decoded with their own escaping rules). Every refusal is driven by one
 * planted fault in an otherwise valid declaration.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { withSandbox } = require('./script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-app-dirs.cjs`;

const TOML_PATH = `${repoPath('{ergoptia.shared}')}/core/fs/data/paths/app_dirs.toml`;

const LUA = `${repoPath('{ergoptia.shared}')}/core/fs/_generated/app_dirs.lua`;

const AHK = `${repoPath('{ergoptia.windows}')}/_generated/app_dirs.ahk`;

const SWIFT = `${repoPath('{ergoptia.macos}')}/launcher/Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/AppDirs.generated.swift`;

const COPY = [
	SCRIPT,
	`${repoPath('{tools.lib}')}/paths.cjs`,
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	`${repoPath('{tools.lib}')}/product/products.cjs`,
	'manifest/paths.json'
];

// ==========================================
// ==========================================
// ======= 1/ Fixtures ======================
// ==========================================
// ==========================================

/** A product manifest whose app has two former names, oldest first. */
function products({ current, former } = {}) {
	return JSON.stringify({
		schema: 1,
		products: {
			app: {
				current: {
					display: 'Acme',
					slug: 'acme',
					file_stem: 'Acme',
					folder: 'acme',
					...current
				},
				former: former || [
					{ file_stem: 'FirstName', folder: 'first_name' },
					{ file_stem: 'SecondName', folder: 'second_name' }
				]
			}
		}
	});
}

// Every value differs from the others, so a swapped field shows.
const TOML = `
[app]
folder_name_field = "file_stem"
xdg_folder_name_field = "folder"
[logs]
override_key = "K_logs"
linux_storage_key = "K_linux"
crash_reports_dir = "crashes"
[logs.files]
unified_prefix = "Acme_"
errors_prefix = "Acme_err_"
extension = ".log"
retired_prefixes = ["Old_err_", "Old_"]
bootstrap_log = "boot.log"
retired_topical_logs = ["Old_menu.log", "Acme_tray2.log"]
[logs.macos]
base = "HOME"
segments = ["Library", "Logs", "{app}"]
launcher_log = "launcher.log"
boot_journal = "journal.log"
fatal_report = "fatal.txt"
reload_breadcrumb = "crumb.txt"
[logs.windows]
base = "WINBASE"
segments = ["{app}", "logs"]
[logs.linux]
base = "XDG_STATE_HOME"
base_fallback = [".local", "state"]
segments = ["{app}", "logs"]
[support.macos]
base = "HOME"
segments = ["Library", "Support", "{app}"]
[support.windows]
base = "WINSUPPORT"
segments = ["{app}"]
[cache.macos]
base = "HOME"
segments = ["Library", "Caches", "{app}"]
[cache.windows]
base = "WINCACHE"
segments = ["{app}", "cache"]
[xdg.linux]
config_base = "CFG"
config_fallback = [".config"]
data_base = "DATA"
data_fallback = [".local", "share"]
cache_base = "CACHE"
cache_fallback = [".cache", "x"]
runtime_base = "RUN"
[config]
override_key = "K_config"
hotstrings_dir = "hs"
personal_hotstrings_file = "mine.toml"
[config.macos]
base = "HOME"
segments = [".config", "{xdg_app}"]
paths_file = ["Library", "Support", "{app}", "paths.toml"]
[config.windows]
base = "WINCONFIG"
segments = ["{app}", "config"]
paths_file = ["{app}", "paths.toml"]
[runtime.windows]
managed_ollama_folder_name = "ollama"
[owned_runtime.macos]
user_config_folder = "remapper"
[migration]
backup_suffix = ".bak"
backup_folder = "old-things_1.0"
[migration.macos]
config_moved_marker = "moved.txt"
previous_config_entry = "config_entry"
[migration.windows]
legacy_paths_file_base = "ROAMING"
legacy_config_base = "PROFILE"
legacy_config_parent = ".cfg"
legacy_ollama_folder_suffix = "_ollama"
legacy_ollama_stem_suffix = "-ollama"
`;

/**
 * Plants edits in the fixture. Each edit is [search, replacement]; a search that
 * matches nothing would make the case vacuous, so it throws.
 */
function toml(edits = []) {
	let text = TOML;
	for (const [from, to] of edits) {
		assert.ok(text.includes(from), `fixture has no ${from}`);
		text = text.replace(from, to);
	}
	return text;
}

/** Runs the generator on the fixtures and hands the finished tree to `body`. */
function generate({ edits, manifest } = {}, body) {
	return withSandbox(
		{
			copy: COPY,
			files: { [TOML_PATH]: toml(edits), 'manifest/products.json': manifest || products() }
		},
		(box) => body(box.run(SCRIPT), box)
	);
}

// ==========================================
// ==========================================
// ======= 2/ Readers =======================
// ==========================================
// ==========================================

/** Loads the generated Lua with LuaJIT and returns the table as a JS value. */
function loadLua(file) {
	const dump = `
local function enc(v)
	if type(v) == "string" then
		return '"' .. v:gsub('[%c"\\\\]', function(c) return string.format("\\\\u%04x", c:byte()) end) .. '"'
	end
	if v[1] ~= nil or next(v) == nil then
		local out = {}
		for i = 1, #v do out[i] = enc(v[i]) end
		return "[" .. table.concat(out, ",") .. "]"
	end
	local out = {}
	for k, x in pairs(v) do out[#out + 1] = enc(k) .. ":" .. enc(x) end
	return "{" .. table.concat(out, ",") .. "}"
end
io.write(enc(dofile(arg[1])))`;
	const script = file.replace(/app_dirs\.lua$/, 'dump.lua');
	require('node:fs').writeFileSync(script, dump);
	const result = spawnSync('luajit', [script, file], { encoding: 'utf8' });
	assert.equal(result.status, 0, result.stderr);
	return JSON.parse(result.stdout);
}

/** Decodes the AHK functions: name -> string or list of strings. */
function readAhk(text) {
	const literal = /"(?:`.|""|[^"`])*"/g;
	const decode = (lit) => lit.slice(1, -1).replace(/`(.)/g, '$1');
	const out = {};
	for (const match of text.matchAll(/^(\w+)\(\) \{\n\treturn (.*)\n\}$/gm)) {
		const [, name, value] = match;
		if (value.startsWith('[')) out[name] = (value.match(literal) || []).map(decode);
		else {
			assert.match(value, /^"(?:`.|[^"`])*"$/, `${name} is one literal`);
			out[name] = decode(value);
		}
	}
	return out;
}

/** Decodes the Swift constants: name -> string or list of strings. */
function readSwift(text) {
	const out = {};
	const strings = (value) => (value.match(/"(?:\\.|[^"\\])*"/g) || []).map((s) => JSON.parse(s));
	for (const match of text.matchAll(
		/^let (\w+)(?:: [^=]+)? = (\[[\s\S]*?\]|"(?:\\.|[^"\\])*")$/gm
	)) {
		const [, name, value] = match;
		out[name] = value.startsWith('[') ? strings(value) : strings(value)[0];
	}
	return out;
}

// ==========================================
// ==========================================
// ======= 3/ Refusals ======================
// ==========================================
// ==========================================

/** Asserts a refusal: exit 1, the reason named, and nothing written. */
function refuses(label, options, reason) {
	generate(options, (result, box) => {
		assert.equal(result.status, 1, `${label}: ${result.stdout}${result.stderr}`);
		assert.ok(
			result.stderr.includes(`[ERROR] app_dirs.toml: ${reason}`),
			`${label}: ${result.stderr}`
		);
		for (const file of [LUA, AHK, SWIFT]) assert.ok(!box.exists(file), `${label}: wrote ${file}`);
	});
}

/** One table row per planted fault: [label, search, replacement, reason]. */
function refusesAll(rows) {
	for (const [label, from, to, reason] of rows) refuses(label, { edits: [[from, to]] }, reason);
}

module.exports = {
	LUA,
	AHK,
	SWIFT,
	products,
	generate,
	loadLua,
	readAhk,
	readSwift,
	refuses,
	refusesAll
};
