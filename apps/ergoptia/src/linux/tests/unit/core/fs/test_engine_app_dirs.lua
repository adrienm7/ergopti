--- tests/unit/core/fs/test_engine_app_dirs.lua

--- ==============================================================================
--- MODULE: Generated Application Folders Match Their Sources
--- DESCRIPTION:
--- core/fs/engine/app_dirs is generated from app_dirs.toml and the products
--- manifest. This rebuilds the Lua drivers' table from those two sources and
--- compares the whole table, so a hand edit, a stale generation or a generator
--- slip in any field fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local Toml = require("core.text.engine.toml_codec.codec")
local Paths = require("core.fs.engine.paths")
local RepoPaths = require("core.text._generated.repo_paths")
local RepoRoot = require("core.text.engine.repo_root")

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = assert(file:read("*a"))
	file:close()
	return text
end

-- The products manifest sits beside the paths manifest the generator names.
local PRODUCTS = assert(RepoPaths.manifest_rel:match("^(.*/)")) .. "products.json"

local source = assert(Toml.decode(read(Paths.shared("core/fs/data/paths/app_dirs.toml"))))
local product = assert(json.decode(read(helpers.driver_root() .. "/" .. RepoRoot.from_tree(PRODUCTS)))).products.app
local FILE_STEM, FOLDER = assert(product.current.file_stem), assert(product.current.folder)

--- Joins segments, naming the application folder of one OS.
local function join(segments, app)
	local out = {}
	for index, segment in ipairs(segments) do
		out[index] = segment == "{app}" and app or segment == "{xdg_app}" and FOLDER or segment
	end
	return table.concat(out, "/")
end

--- Every former folder name, newest first, without repeats. The manifest lists
--- former names oldest first.
local function former(fields)
	local names, seen = {}, {}
	for position = #product.former, 1, -1 do
		local entry = product.former[position]
		for _, field in ipairs(fields) do
			local name = assert(entry[field])
			if not seen[name] then names[#names + 1], seen[name] = name, true end
		end
	end
	return names
end

local logs, config, linux, xdg = source.logs, source.config, source.logs.linux, source.xdg.linux
local macos = logs.macos

local EXPECTED = {
	override_key = logs.override_key,
	linux_storage_key = logs.linux_storage_key,
	crash_reports_dir = logs.crash_reports_dir,
	files = {
		unified_prefix = logs.files.unified_prefix,
		errors_prefix = logs.files.errors_prefix,
		extension = logs.files.extension,
		bootstrap_log = logs.files.bootstrap_log,
		retired_topical_logs = logs.files.retired_topical_logs,
		retired_prefixes = logs.files.retired_prefixes,
	},
	macos = {
		folder_name = FILE_STEM,
		base_env = macos.base,
		relative = join(macos.segments, FILE_STEM),
		support_relative = join(source.support.macos.segments, FILE_STEM),
		cache_relative = join(source.cache.macos.segments, FILE_STEM),
		launcher_log = macos.launcher_log,
		boot_journal = macos.boot_journal,
		fatal_report = macos.fatal_report,
		reload_breadcrumb = macos.reload_breadcrumb,
	},
	linux = {
		folder_name = FOLDER,
		base_env = linux.base,
		base_fallback = table.concat(linux.base_fallback, "/"),
		relative = join(linux.segments, FOLDER),
		config_env = xdg.config_base,
		config_fallback = table.concat(xdg.config_fallback, "/"),
		data_env = xdg.data_base,
		data_fallback = table.concat(xdg.data_fallback, "/"),
		cache_env = xdg.cache_base,
		cache_fallback = table.concat(xdg.cache_fallback, "/"),
		runtime_env = xdg.runtime_base,
	},
	config = {
		override_key = config.override_key,
		hotstrings_dir = config.hotstrings_dir,
		personal_hotstrings_file = config.personal_hotstrings_file,
		macos_base_env = config.macos.base,
		macos_relative = join(config.macos.segments, FILE_STEM),
		macos_paths_file = join(config.macos.paths_file, FILE_STEM),
	},
	owned_runtime = {
		macos_folder_name = FILE_STEM,
		macos_user_config_folder = source.owned_runtime.macos.user_config_folder,
		macos_system_folder_name = FILE_STEM,
		macos_former_system_folder_names = former({ "file_stem" }),
	},
	migration = {
		backup_suffix = source.migration.backup_suffix,
		backup_folder = source.migration.backup_folder,
		former_macos = former({ "file_stem", "folder" }),
		former_linux = former({ "folder" }),
		macos_config_moved_marker = source.migration.macos.config_moved_marker,
		macos_previous_config_entry = source.migration.macos.previous_config_entry,
	},
}

helpers.describe("generated application folders (engine-app-dirs)", function()
	local generated = require("core.fs._generated.app_dirs")

	for _, section in ipairs({ "files", "macos", "linux", "config", "owned_runtime", "migration" }) do
		helpers.it("holds exactly the declared " .. section .. " values", function()
			helpers.assert_eq(generated[section], EXPECTED[section])
		end)
	end

	helpers.it("holds exactly the declared top-level values and no other", function()
		helpers.assert_eq(generated, EXPECTED)
		-- The sources themselves are read, not an empty document.
		helpers.assert_true(#EXPECTED.files.retired_topical_logs > 0 and #EXPECTED.migration.former_linux > 0)
	end)
end)
