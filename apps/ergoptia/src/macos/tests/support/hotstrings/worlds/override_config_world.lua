--- tests/support/hotstrings/worlds/override_config_world.lua

--- ==============================================================================
--- MODULE: Override Config World (macOS test support)
--- DESCRIPTION:
--- The real hotstring configuration over a temporary override file, with every
--- log line recorded, a file system that can be told to refuse, and a delay
--- owner that can be told to refuse the projection.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"hotstrings.engine.catalogue.config", "core.logger.engine.logger", "core.fs.adapters.file_system",
	"core.lifecycle.engine.init_guard",
}

local function recording_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done" }) do
		logger[level] = function(tag, message, ...)
			if tag ~= "hotstrings_config" then return end
			w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	return logger
end

local function file_system(w)
	local real = require("tests.support.file_system_write_stub")
	return {
		read_with_status = function(path)
			if w.read then return w.read(path) end
			return real.read_with_status(path)
		end,
		write = real.write,
		write_if_unchanged = function(path, content, expected, on_error)
			w.writes = w.writes + 1
			if w.write then return w.write(path, content, expected, on_error) end
			return real.write_if_unchanged(path, content, expected)
		end,
	}
end

--- The lines logged at one level that hold `fragment`.
local function count_of(w, fragment)
	local count = 0
	for _, line in ipairs(w.lines) do
		if line:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

local function read_file(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Runs `body(world)` over a fresh, not yet initialized configuration.
--- @param content string|nil Override file bytes; nil for no file.
--- @param body function
function M.with(content, body)
	local path = os.tmpname()
	os.remove(path)
	if content then
		local handle = assert(io.open(path, "w"))
		handle:write(content)
		handle:close()
	end
	local w = { path = path, lines = {}, writes = 0, accept_delays = true, projections = {} }
	w.logged = function(fragment) return count_of(w, fragment) end
	w.bytes = function() return read_file(path) end
	local ok, detail = pcall(helpers.with_fresh_modules, OWNED, function()
		package.loaded["core.logger.engine.logger"] = recording_logger(w)
		package.loaded["core.fs.adapters.file_system"] = file_system(w)
		w.config = require("hotstrings.engine.catalogue.config")
		w.init = function(extra)
			local options = { override_path = path, toml_resolver = function() return nil end,
				delay_transaction = function(projection, publish)
					w.projections[#w.projections + 1] = projection
					if not w.accept_delays then return false end
					return publish()
				end }
			for key, value in pairs(extra or {}) do options[key] = value end
			return w.config.init(options)
		end
		body(w)
	end)
	os.remove(path)
	if not ok then error(detail, 0) end
end

return M
