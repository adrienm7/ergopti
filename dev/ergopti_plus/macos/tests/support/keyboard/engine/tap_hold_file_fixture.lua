--- tests/support/keyboard/engine/tap_hold_file_fixture.lua

--- ==============================================================================
--- MODULE: Tap-Hold File Fixture (test support)
--- DESCRIPTION:
--- A private folder holding a user's tap_hold.toml and config.toml, and the real
--- macOS configuration module reading and saving them.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MODULES = { "keyboard.engine.runtime.config", "tap_hold.engine.file", "tap_hold.engine.keyboards_apart", "core.fs.adapters.file_system", "core.logger.engine.logger",
	"core.logger.engine.shim", "core.text.engine.toml_codec", "core.text.engine.toml.codec" }

M.STAMP = "20990101-000000"

--- Reads a whole file, nil when it is absent.
--- @param path string
--- @return string|nil
function M.read(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local text = fh:read("*a")
	fh:close()
	return text
end

--- Writes a whole file.
function M.write(path, text)
	local fh = assert(io.open(path, "wb")); assert(fh:write(text)); assert(fh:close())
end

--- A Lua value as a JSON-free comparable copy (expected.toml is TOML).
function M.decode(text)
	return require("core.text.engine.toml_codec").decode(text)
end

--- A logger that keeps the warnings and the errors as the log would show them.
--- @return table logger, table warnings, table errors
local function recording_logger()
	local logger, kept = helpers.make_logger_stub(), { warn = {}, error = {} }
	for level, lines in pairs(kept) do
		logger[level] = function(_, fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
	end
	return logger, kept.warn, kept.error
end

--- Runs body against a private folder holding the driver's tap_hold.toml.
--- @param body function Receives the fixture.
function M.with_folder(body)
	helpers.with_stub_scope(MODULES, function()
		local logger, warnings, errors = recording_logger()
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		require("settings.engine.migration.outdated").reset_for_tests()
		local config = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local dir = os.tmpname()
		os.remove(dir)
		assert(os.execute('mkdir "' .. dir .. '"'))
		local path = dir .. "/tap_hold.toml"
		local files = require("core.fs.adapters.file_system")
		local native_write = files.write_if_unchanged
		-- The source fence is the writer's own; the fixture publishes the
		-- candidate over the unchanged source it was given.
		files.write_if_unchanged = function(destination, content, expected)
			local current = M.read(destination)
			helpers.assert_eq(expected.status, current and "ok" or "absent")
			if current then helpers.assert_eq(expected.content, current) end
			M.write(destination, content)
			return true
		end
		local Json = require("core.fs.adapters.json_codec")
		local data = helpers.driver_root() .. "/keyboard/data/"
		local keys = Json.decode(M.read(data .. "tap_hold_keys.json"))
		local combos = Json.decode(M.read(data .. "mod_combos.json"))
		local ok, err = pcall(body, { config = config, dir = dir, path = path, config_path = dir .. "/config.toml",
			keys = keys, combos = combos,
			warnings = warnings, errors = errors, files = files, native_write = native_write,
			load = function() return config.load_user_config(keys, combos, path) end })
		files.write_if_unchanged = native_write
		for _, name in ipairs({ "tap_hold.toml", "config.toml", "config_karabiner.toml",
			"config_karabiner.toml.migrated", "config.pre-v22-" .. M.STAMP .. ".toml", "tap_hold.pre-v22-" .. M.STAMP .. ".toml" }) do
			os.remove(dir .. "/" .. name)
		end
		os.execute('rmdir "' .. dir .. '"')
		if not ok then error(err, 0) end
	end)
end

return M
