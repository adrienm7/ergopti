--- tests/support/settings/preferences_contract_world.lua

--- ==============================================================================
--- MODULE: AI Preferences Contract Test World
--- DESCRIPTION:
--- Loads a private copy of ai.engine.preferences over fake writer, stat and clock
--- ports and restores every replaced one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Writer = require("core.text.engine.toml_codec.writer")
local Outdated = require("settings.engine.migration.outdated")
local Timings = require("core.timing.engine.timings")
local Logger = require("core.logger.engine.shim")

local PATH = "/fake/config.toml"
local QUIET = Timings.ms("llm", "config_change_token_quiet_ms")
local NAN, HUGE = 0 / 0, math.huge
local STAMP_SEC = 1000
local STAMP_MS = STAMP_SEC * 1000

local function stat_image()
	return { type = "file", dev = 1, ino = 2, size = 3, mode = 4,
		mtime = { sec = STAMP_SEC, nsec = 0 }, ctime = { sec = STAMP_SEC, nsec = 0 } }
end

--- Loads a private copy of the owner over fake ports and restores every one.
--- @param options table|nil content, stat, no_luv.
--- @param body function body(preferences, world)
local function with_preferences(options, body)
	options = options or {}
	local world = { content = options.content, status = options.content and "ok" or "absent",
		stat = options.stat, reads = 0, writes = {}, reports = {}, errors = {}, refused_paths = {},
		now = { sec = 0, usec = 0 } }
	local saved = {}
	local saved_preload = package.preload.luv
	for _, name in ipairs({ "ai.engine.preferences", "settings.engine.paths", "luv" }) do
		saved[name] = package.loaded[name]
	end
	local originals = { read = Writer.read_classified, refusal = Writer.write_refusal,
		write = Writer.batch_write, report = Outdated.report, error = Logger.error }
	Writer.read_classified = function(path)
		world.reads = world.reads + 1
		world.read_path = path
		local content, status, detail = world.content, world.status, world.detail
		if world.during_read then world.during_read() end
		if status ~= "ok" then content = nil end
		return content, status, detail
	end
	Writer.write_refusal = function(path)
		world.refused_paths[#world.refused_paths + 1] = path
		return world.refusal
	end
	Writer.batch_write = function(path, operations, adapter, expected, on_error, admission, on_notice)
		world.writes[#world.writes + 1] = { path = path, operations = operations, adapter = adapter,
			expected = expected, admission = admission, on_notice = on_notice }
		if world.write_raises then error("disk full") end
		if world.write_result == nil then return true end
		return world.write_result, world.write_detail
	end
	Outdated.report = function(segments, detail)
		world.reports[#world.reports + 1] = { segments = segments, detail = detail }
	end
	Logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	local ok, err = pcall(function()
		package.loaded["settings.engine.paths"] = { config = function(name)
			assert(name == "config.toml", "unexpected configuration file " .. tostring(name))
			return PATH
		end }
		if options.no_luv then
			package.loaded.luv = nil
			package.preload.luv = function() error("no luv on this host") end
		else
			package.loaded.luv = {
				fs_lstat = function(path)
					assert(path == PATH, "stat of another file")
					if not world.stat then return nil end
					local copy = {}
					for key, value in pairs(world.stat) do
						copy[key] = type(value) == "table" and { sec = value.sec, nsec = value.nsec } or value
					end
					return copy
				end,
				gettimeofday = function() return world.now.sec, world.now.usec end,
			}
		end
		package.loaded["ai.engine.preferences"] = nil
		local preferences = require("ai.engine.preferences")
		package.loaded.luv = saved.luv
		body(preferences, world)
	end)
	Writer.read_classified, Writer.write_refusal = originals.read, originals.refusal
	Writer.batch_write, Outdated.report, Logger.error = originals.write, originals.report, originals.error
	package.preload.luv = saved_preload
	for _, name in ipairs({ "ai.engine.preferences", "settings.engine.paths", "luv" }) do
		package.loaded[name] = saved[name]
	end
	if not ok then error(err, 0) end
end

local function owner(pending)
	local token = { busy = pending == true }
	function token.pending() return token.busy end
	return token
end

local function temperature(value) return "[llm.generation]\ntemperature = " .. value .. "\n" end

return {
	PATH = PATH,
	QUIET = QUIET,
	NAN = NAN,
	HUGE = HUGE,
	STAMP_SEC = STAMP_SEC,
	STAMP_MS = STAMP_MS,
	stat_image = stat_image,
	with_preferences = with_preferences,
	owner = owner,
	temperature = temperature,
}
