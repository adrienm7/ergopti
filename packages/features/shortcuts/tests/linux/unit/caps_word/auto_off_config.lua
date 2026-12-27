--- tests/unit/shortcuts/caps_word/auto_off_config.lua

--- ==============================================================================
--- MODULE: CapsWord Settings Over One Configuration File
--- DESCRIPTION:
--- Runs a fresh copy of the CapsWord settings
--- (shortcuts/engine/caps_word_auto_off.lua) over a private config.toml. The
--- file, the manifest and the shared policy are the real ones; the running
--- shortcuts manager is a double that records what it is told, and every log
--- line is kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("core.text.engine.toml_codec")
local Logger = require("core.logger.engine.shim")

local M = {}

M.MODULE = "shortcuts.engine.caps_word_auto_off"
M.MANAGER = "shortcuts.engine.manager"
M.LOG = M.MODULE

local LEVELS = { "warn", "error", "info" }
local REPLACED = { M.MODULE, M.MANAGER, "settings.engine.paths", "menu.engine.manifest_reader" }

--- Runs a case over a configuration.
--- @param options table|nil { source = string, manifest = table, manager = any }.
--- @param body function Receives { auto_off, manager, logs, path, … }.
function M.with(options, body)
	options = options or {}
	local restore = helpers.keep_loaded(REPLACED)
	local Outdated = require("settings.engine.migration.outdated")
	local logged = {}
	for _, level in ipairs(LEVELS) do logged[level] = Logger[level] end
	local ok, problem = pcall(function()
		require("tests.lua.settings.unused_keys_contract").sandbox.with_config(options.source, function(path)
			local case = { path = path, manager = options.manager or {} }
			for _, level in ipairs(LEVELS) do
				case[level] = {}
				Logger[level] = function(module, message, ...)
					table.insert(case[level], { module, string.format(message, ...) })
				end
			end
			Outdated.reset_for_tests()
			package.loaded["settings.engine.paths"] = { config = function(name)
				assert(name == "config.toml", "the settings live in config.toml, not in " .. tostring(name))
				return path
			end }
			if options.manifest then package.loaded["menu.engine.manifest_reader"] = options.manifest end
			package.loaded[M.MANAGER] = case.manager
			case.auto_off = helpers.load_module(M.MODULE)
			--- The bytes of the file, or nil.
			function case.text()
				local file = io.open(path, "rb")
				if not file then return nil end
				local text = file:read("*a")
				file:close()
				return text
			end
			--- Rewrites the file as a hand edit would.
			function case.rewrite(text)
				local file = assert(io.open(path, "wb"))
				assert(file:write(text))
				assert(file:close())
			end
			--- The stored [shortcuts.caps_word] table.
			function case.stored()
				return ((Codec.decode(case.text() or "") or {}).shortcuts or {}).caps_word or {}
			end
			--- What a new session reads from the file.
			function case.reread()
				case.auto_off.reset_for_tests()
				return case.auto_off.settings()
			end
			body(case)
		end)
	end)
	for _, level in ipairs(LEVELS) do Logger[level] = logged[level] end
	Outdated.reset_for_tests()
	restore()
	if not ok then error(problem, 0) end
end

--- The driver's manifest with some rows changed.
--- @param change function Receives a copy of one feature row and returns the row to keep, or nil.
--- @param added table|nil Rows to add.
function M.manifest(change, added)
	local TableUtil = require("core.text.engine.table_util")
	local Manifest = require("menu.engine.manifest_reader")
	local manifest, features = TableUtil.shallow_copy(Manifest), {}
	for _, entry in ipairs(Manifest.features()) do
		features[#features + 1] = change(TableUtil.shallow_copy(entry))
	end
	for _, entry in ipairs(added or {}) do features[#features + 1] = entry end
	manifest.features = function() return features end
	return manifest
end

return M
