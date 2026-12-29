--- tests/support/shortcuts/keyboard_slots_fixture.lua

--- ==============================================================================
--- MODULE: Fixture of the keyboard slot editing and configuration tests
--- DESCRIPTION:
--- A fresh keyboard_shortcuts module over a throwaway config.toml, a small
--- action catalogue and chosen manifest defaults, restored after each body.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Assignment = require("shortcuts.engine.assignment")
local Outdated = require("settings.engine.migration.outdated")

local M = {}

local KNOWN = { none = true, select_line = true, script_reload = true }

--- The bytes of a [shortcuts.keyboard] table.
--- @param rows table slot -> action.
--- @return string
function M.toml(rows)
	local lines = { "[shortcuts.keyboard]" }
	for slot, action in pairs(rows) do lines[#lines + 1] = string.format("%s = %q", slot, action) end
	return table.concat(lines, "\n") .. "\n"
end

--- Runs a body over a fresh module and a throwaway config.toml.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param defaults table|nil Manifest default bindings, replacing the shipped ones.
--- @param body function Receives (Shortcuts, seen).
function M.with_module(content, defaults, body)
	local path = os.tmpname()
	if content then Sandbox.write_bytes(path, content) else os.remove(path) end
	local restore = helpers.keep_loaded({ "shortcuts.engine.keyboard_shortcuts", "settings.engine.paths",
		"gestures.engine.manager" })
	local seen = { path = path, route = path, reads = 0 }
	seen.routes = { config = function(name) return name == "config.toml" and seen.route or path .. ".other" end }
	package.loaded["settings.engine.paths"] = seen.routes
	seen.catalogue = { is_assignable = function(id) return KNOWN[id] == true end, execute_action = function() end }
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local read, shipped = Writer.read_classified, Assignment.manifest_defaults
	Writer.read_classified = function(asked, ...)
		if asked == path then seen.reads = seen.reads + 1 end
		return read(asked, ...)
	end
	if defaults then Assignment.manifest_defaults = function() return defaults end end
	Outdated.reset_for_tests()
	local ok, err = pcall(function() body(require("shortcuts.engine.keyboard_shortcuts"), seen) end)
	Writer.read_classified, Assignment.manifest_defaults = read, shipped
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- Runs a body while the action catalogue cannot be loaded.
function M.without_catalogue(seen, body)
	package.loaded["gestures.engine.manager"] = nil
	local preload = package.preload["gestures.engine.manager"]
	package.preload["gestures.engine.manager"] = function() error("not built yet") end
	local ok, err = pcall(body)
	package.preload["gestures.engine.manager"] = preload
	package.loaded["gestures.engine.manager"] = seen.catalogue
	if not ok then error(err, 0) end
end

--- Whether one line of a level holds a text.
--- @return boolean
function M.has(lines, level, text)
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(text, 1, true) then return true end
	end
	return false
end

return M
