--- tests/support/settings/scope/script_scope_fixture.lua

--- ==============================================================================
--- MODULE: Script Scope Fixture
--- DESCRIPTION:
--- The real script rows' owner over a private configuration home: the real
--- config.toml, storage.json, transaction and six native field owners. Only
--- the clock that names backups is fixed.
---
--- FEATURES & RATIONALE:
--- 1. Real Owners: a scenario refuses one native step (`refuse`) instead of
---    replacing an owner, so what follows is the transaction's own compensation.
--- 2. Named Files: `files` lists what an edit left in the folder, which is
---    where a forgotten rollback copy shows.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local FOLDER = require("core.fs._generated.app_dirs").linux.folder_name

--- The instant every backup name of a scenario carries.
M.STAMP = "20260102-030405"
--- The native owner module of each row.
M.NATIVE = {
	["script.locale"] = "core.i18n.engine.i18n",
	["script.log_level"] = "settings.engine.scope.script_settings",
	["script.show_error_dialog"] = "diagnostics.ui.error_dialog",
	["script.reading_font"] = "core.ui.engine.webview.reading_font",
	["script.reading_spacing"] = "core.ui.engine.webview.reading_spacing",
	["script.confirm_quit"] = "core.lifecycle.engine.shutdown.quit_confirmation",
}

--- Runs one shell command that must succeed.
--- @param command string
local function shell(command)
	local result = os.execute(command)
	assert(result == true or result == 0, command)
end

--- Runs body over a fresh configuration home.
--- @param options table config and storage bytes (nil leaves the file absent),
---   no_folder leaves even the default folder missing.
--- @param body function Receives the scenario table.
function M.run(options, body)
	local root = os.tmpname()
	os.remove(root)
	local quote = require("core.text.engine.utils_core").shell_quote
	local folder = root .. "/" .. FOLDER
	shell("mkdir -p -- " .. quote(options.no_folder and root or folder))
	local fixture = { root = root, folder = folder, config = folder .. "/config.toml", store = folder .. "/storage.json", logs = {} }
	function fixture.read(path)
		local handle = io.open(path or fixture.config, "rb")
		if not handle then return nil end
		local content = handle:read("*a")
		handle:close()
		return content
	end
	function fixture.write(path, content)
		local handle = assert(io.open(path, "wb"))
		assert(handle:write(content))
		assert(handle:close())
	end
	function fixture.document() return require("core.text.engine.toml_codec").decode(fixture.read()) end
	--- Every file of the folder but the store itself, sorted.
	function fixture.files()
		local names, listing = {}, assert(io.popen("ls -1A -- " .. quote(folder)))
		for name in listing:lines() do if name ~= "storage.json" then names[#names + 1] = name end end
		listing:close()
		return names
	end
	if options.config then fixture.write(fixture.config, options.config) end
	if options.storage then fixture.write(fixture.store, options.storage) end
	local logger = require("core.logger.engine.shim")
	local level, warn, report, date = logger.get_level(), logger.warn, logger.error, os.date
	local fresh = { ["core.fs.adapters.storage"] = false, ["settings.engine.paths"] = false, ["core.i18n.engine.locale"] = false,
		["settings.engine.scope.registry"] = false, ["settings.engine.scope.script_scope"] = false }
	for _, module in pairs(M.NATIVE) do fresh[module] = false end
	local ok, failure = pcall(Doubles.with, fresh, function()
		Doubles.environment({ HOME = root, XDG_CONFIG_HOME = root, LANG = "de_DE.UTF-8" })
		for name, original in pairs({ warn = warn, error = report }) do
			logger[name] = function(tag, message, ...)
				if tag == "settings.engine.scope.script_scope" then
					fixture.logs[#fixture.logs + 1] = name .. ": " .. string.format(message, ...)
				end
				return original(tag, message, ...)
			end
		end
		os.date = function(format, ...)
			if format == "%Y%m%d-%H%M%S" then return M.STAMP end
			return date(format, ...)
		end
		fixture.scope = require("settings.engine.scope.script_scope")
		fixture.storage = require("core.fs.adapters.storage")
		fixture.native = {}
		for key, module in pairs(M.NATIVE) do fixture.native[key] = require(module) end
		fixture.native["script.locale"].init()
		--- Refuses one native step of a row until the returned call lifts it.
		function fixture.refuse(key, step)
			local native, refusing = fixture.native[key], true
			local original = native[step]
			native[step] = function(...)
				if refusing then return false end
				return original(...)
			end
			return function() refusing = false end
		end
		body(fixture)
	end)
	os.date, logger.warn, logger.error = date, warn, report
	logger.set_level(level)
	shell("rm -rf -- " .. quote(root))
	if not ok then error(failure, 0) end
end

--- Asserts one row in the three places that must agree.
--- @param fixture table Scenario.
--- @param key string Canonical row.
--- @param configured any Value config.toml must hold, nil for an absent row.
--- @param stored any Value the native alias must hold.
function M.assert_row(fixture, key, configured, stored)
	local field = key:match("^script%.(.+)$")
	local script = (fixture.document() or {}).script or {}
	helpers.assert_eq({ configured = script[field] }, { configured = configured }, key .. " in config.toml")
	helpers.assert_eq({ stored = fixture.storage.get(fixture.scope.alias_names()[key].alias) }, { stored = stored }, key .. " in the store")
end

return M
