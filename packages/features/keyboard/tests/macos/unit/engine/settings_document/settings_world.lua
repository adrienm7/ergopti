--- tests/unit/keyboard/engine/settings_document/settings_world.lua

--- ==============================================================================
--- MODULE: Remap Settings World
--- DESCRIPTION:
--- The remap settings owner (keyboard/engine/runtime/config.lua) over an
--- in-memory tap_hold.toml and config.toml: what the user has in both files goes
--- in, what a load answers, what a save publishes and every line of the log come
--- out. The codec, the shared translation and the line editor are the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TAP_HOLD = "/settings/tap_hold.toml"
M.CONFIG = "/settings/config.toml"

--- The head every tap_hold.toml of the current version carries.
M.META = "[_meta]\nschema_version = 1\n"

M.KEYS = { { id = "escape" }, { id = "caps_lock" } }
M.COMBOS = { { id = "esc_tab" } }

local MODULES = { "keyboard.engine.runtime.config", "tap_hold.engine.file", "core.fs.adapters.file_system",
	"core.logger.engine.logger", "core.logger.engine.shim", "core.text.engine.toml_codec",
	"core.text.engine.toml.codec", "tap_hold.engine.keyboards_apart", "tap_hold.engine.home_row_keys" }

local LEVELS = { "debug", "info", "warn", "error" }

--- A logger that keeps each line as « level tag message ».
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, fmt, ...)
			-- The shipped data files the translation reads are not the user's.
			if tag == "toml_reader" then return end
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(fmt, ...)
		end
	end
	return logger
end

--- Runs a body over the two files.
--- @param tap_hold string|nil Bytes of tap_hold.toml, nil when absent.
--- @param config string|nil Bytes of config.toml, nil when absent.
--- @param body function Receives the world.
function M.with(tap_hold, config, body)
	helpers.with_stub_scope(MODULES, function()
		local world = { lines = {}, writes = {}, files = {}, unreadable = {}, refused = {} }
		world.files[M.TAP_HOLD], world.files[M.CONFIG] = tap_hold, config
		local logger = recording_logger(world.lines)
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		require("settings.engine.migration.outdated").reset_for_tests()
		world.config = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local files = require("core.fs.adapters.file_system")
		local native_read, native_write = files.read_with_status, files.write_if_unchanged
		files.read_with_status = function(path)
			if world.unreadable[path] then return nil, world.unreadable[path] end
			if world.files[path] == nil then return nil, "absent" end
			return world.files[path], "ok"
		end
		files.write_if_unchanged = function(path, content, expected)
			world.writes[#world.writes + 1] = { path = path, content = content, expected = expected }
			local refusal = world.refused[path]
			if refusal then return refusal(path, content, expected) end
			world.files[path] = content
			return true
		end
		local ok, err = pcall(body, world)
		files.read_with_status, files.write_if_unchanged = native_read, native_write
		require("settings.engine.migration.outdated").reset_for_tests()
		if not ok then error(err, 0) end
	end)
end

--- Loads the settings of a world for its small catalogue.
--- @return ... What load_user_config answers.
function M.load(world)
	return world.config.load_user_config(M.KEYS, M.COMBOS, M.TAP_HOLD)
end

--- Saves a state over the files of a world.
--- @return ... What save_user_config answers.
function M.save(world, state, ...)
	return world.config.save_user_config(state, M.TAP_HOLD, ...)
end

--- The lines logged since the last call, only those of the given level when named.
--- @param world table
--- @param level string|nil
--- @return table lines
function M.said(world, level)
	local kept = {}
	for _, line in ipairs(world.lines) do
		if level == nil or line:sub(1, #level + 1) == level .. " " then kept[#kept + 1] = line end
	end
	for index = #world.lines, 1, -1 do world.lines[index] = nil end
	return kept
end

--- The warning an entry the build cannot use leaves.
--- @param path string Its place in the file.
--- @param file string The file that holds it.
--- @param detail string Why it is not used.
--- @return string line
function M.outdated(path, file, detail)
	return "warn config_outdated Outdated entry '" .. path .. "' in '" .. file .. "' ignored (" .. detail
		.. "); the config cleanup only covers config.toml, so fix or delete it in that file."
end

--- The line naming the one retired key of tap_hold.toml the cleanup removes.
M.RETIRED_SWITCH = "warn config_outdated Outdated entry 'karabiner.enabled' in '" .. M.TAP_HOLD
	.. "' ignored (the retired integration key is ignored; integration_enabled owns consent); it is offered for cleanup."

return M
