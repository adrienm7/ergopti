--- _shared/tests/lua/shortcuts/script_chords_world.lua

--- ==============================================================================
--- MODULE: Script Chords Test World
--- DESCRIPTION:
--- A fresh Linux script_chords module over a real config.toml, with the logger,
--- the action catalogue and the file layer observable, restored after the case.
---
--- FEATURES & RATIONALE:
--- 1. Each fault is a field of the log the case sets (read, write_refused,
---    catalogue_path, on_assignable): the rest answers as the real module does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local M = {}

local KNOWN = { "script_pause_toggle", "script_reload", "open_personal_shortcuts", "script_quit", "screen_capture" }

M.CAPTURE = '[shortcuts.script_control]\nscript_altgr_delete = "screen_capture"\n'

--- One press of a slot's key right after AltGr.
--- @param code number evdev keycode.
--- @return table detail
function M.press(code)
	return { code = code, mods = { altgr = true }, prior_role = "altgr" }
end
M.ENTER, M.BACKSPACE, M.DELETE = M.press(28), M.press(14), M.press(111)

--- Replaces a file's content.
--- @param path string
--- @param body string
function M.write(path, body)
	local handle = assert(io.open(path, "wb"))
	handle:write(body)
	handle:close()
end

--- Calls what must raise and returns the message.
--- @param fn function
--- @return string detail
function M.raised(fn, ...)
	local ok, detail = pcall(fn, ...)
	helpers.assert_eq(ok, false)
	return tostring(detail)
end

local function replace_logger(replace, log)
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(module, message, ...)
			log.lines[#log.lines + 1] = level .. " " .. module .. ": " .. string.format(message, ...)
		end
	end }))
end

local function replace_catalogue(replace, log)
	log.manager = {
		is_assignable = function(id)
			if log.on_assignable then log.on_assignable(id) end
			return log.known[id] == true
		end,
		execute_action = function(action) log.executed[#log.executed + 1] = action end,
	}
	replace("gestures.engine.manager", log.manager)
end

local function replace_files(replace, log)
	replace("settings.engine.paths", { config = function() return log.path end })
	local Paths = require("core.fs.engine.paths")
	replace("core.fs.engine.paths", setmetatable({ shared = function(relative)
		if log.catalogue_path ~= nil then return log.catalogue_path or nil end
		return Paths.shared(relative)
	end }, { __index = Paths }))
	local Writer = require("core.text.engine.toml_codec.writer")
	replace("core.text.engine.toml_codec.writer", setmetatable({
		read_classified = function(...)
			if log.read then return log.read(...) end
			return Writer.read_classified(...)
		end,
		batch_write = function(...)
			log.writes = (log.writes or 0) + 1
			if log.write_refused then return false, "disk full" end
			return Writer.batch_write(...)
		end,
	}, { __index = Writer }))
end

--- The daemon side a case drives: the ports, the tick and the log.
local function wire(Chords, log)
	log.ports = {
		is_paused = function() return log.paused end,
		defer = function(fn) log.deferred[#log.deferred + 1] = fn return true end,
	}
	function log.init(pause_epoch)
		return Chords.init({ is_paused = log.ports.is_paused, defer = log.ports.defer, pause_epoch = pause_epoch })
	end
	function log.run()
		local queued = log.deferred
		log.deferred = {}
		for _, fn in ipairs(queued) do fn() end
	end
	function log.has(line)
		for _, each in ipairs(log.lines) do if each == line then return true end end
		return false
	end
end

--- Runs a case over a fresh module; init() is left to the case.
--- @param source string|nil config.toml content; nil for an absent file.
--- @param body function (Chords, log)
function M.with_chords(source, body)
	local replace, put_back = World.replacements()
	local path = os.tmpname()
	os.remove(path)
	if source then M.write(path, source) end
	local log = { deferred = {}, executed = {}, lines = {}, paused = false, known = {}, path = path }
	for _, id in ipairs(KNOWN) do log.known[id] = true end
	replace_logger(replace, log)
	replace_catalogue(replace, log)
	replace_files(replace, log)
	local Outdated = require("settings.engine.migration.outdated")
	Outdated.reset_for_tests()
	local previous = package.loaded["shortcuts.engine.script_chords"]
	package.loaded["shortcuts.engine.script_chords"] = nil
	local Chords = require("shortcuts.engine.script_chords")
	wire(Chords, log)
	local ok, err = pcall(body, Chords, log)
	package.loaded["shortcuts.engine.script_chords"] = previous
	put_back()
	Outdated.reset_for_tests()
	os.remove(path)
	os.remove(path .. ".tmp")
	helpers.assert_true(ok, tostring(err))
end

return M
