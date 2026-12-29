--- tests/support/shortcuts/tap_keys_fixture.lua

--- ==============================================================================
--- MODULE: Fixture of the tap-key custody tests
--- DESCRIPTION:
--- A fresh tap_keys module over a throwaway config.toml, with recorded work,
--- switchable admission and counted reads, restored after each body.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Paths = require("core.fs.engine.paths")
local Outdated = require("settings.engine.migration.outdated")

local M = {}

M.CAPTURE_LEFT = '[shortcuts.tap_keys]\nnumber_row_left = "screen_capture"\n'

--- Runs a body over a fresh module and a throwaway config.toml.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param body function Receives (TapKeys, seen).
function M.with_keys(content, body)
	local path = os.tmpname()
	if content then Sandbox.write_bytes(path, content) else os.remove(path) end
	local restore = helpers.keep_loaded({ "shortcuts.engine.tap_keys", "settings.engine.paths",
		"gestures.engine.manager" })
	local seen = { path = path, route = path, queue = {}, fired = {}, blocked = {}, accept = true,
		active = true, asked = 0, reads = 0 }
	seen.routes = { config = function(name) return name == "config.toml" and seen.route or path .. ".other" end }
	package.loaded["settings.engine.paths"] = seen.routes
	seen.catalogue = {
		is_assignable = function(id) return id == "screen_capture" or id == "send_text" end,
		execute_action = function(action, binding) seen.fired[#seen.fired + 1] = action .. "@" .. binding end,
	}
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.tap_keys"] = nil
	seen.ports = {
		is_active = function(action)
			seen.asked = seen.asked + 1
			if not action and seen.idle then return false end
			if action and seen.blocked[action] then return false end
			return seen.active
		end,
		defer = function(fn) seen.queue[#seen.queue + 1] = fn return seen.accept end,
	}
	local read, shared = Writer.read_classified, Paths.shared
	Writer.read_classified = function(asked, ...)
		if asked == path then seen.reads = seen.reads + 1 end
		return read(asked, ...)
	end
	Outdated.reset_for_tests()
	local ok, err = pcall(function() body(require("shortcuts.engine.tap_keys"), seen) end)
	Writer.read_classified, Paths.shared = read, shared
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- The lines of one level.
--- @return table lines
function M.of_level(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line end
	end
	return out
end

--- Whether one line of a level holds a text.
--- @return boolean
function M.has(lines, level, text)
	for _, line in ipairs(M.of_level(lines, level)) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

--- Every key mapped to "none", with the given overrides.
--- @param overrides table|nil Key id -> action.
--- @return table state
function M.full_state(TapKeys, overrides)
	local assignments = {}
	for _, key in ipairs(TapKeys.keys()) do assignments[key.id] = "none" end
	for id, action in pairs(overrides or {}) do assignments[id] = action end
	return { assignments = assignments }
end

return M
