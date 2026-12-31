--- dictionary/engine/learned_start.lua

--- ==============================================================================
--- MODULE: Learned Words, Their Start
--- DESCRIPTION:
--- Starts the words the user types often on macOS and Linux: their limits, their
--- letters, the day of the clock and the timers, over the sealed file of each system
--- (dictionary/engine/learned_ports.lua).
--- ==============================================================================

local M = {}

local Charset = require("dictionary.engine.charset")
local Logger = require("core.logger.engine.shim")
local Owner = require("dictionary.engine.learned_owner")
local Timers = require("core.events.timer_scheduler")
local Toml = require("core.text.engine.toml_codec.codec")

local SEC_PER_DAY = 86400

--- The day of the clock on the wall: midnight here, not in Greenwich.
--- @param clock table The driver's `os` library.
--- @return integer
local function today(clock)
	local now = clock.date("*t")
	return math.floor(clock.time({ year = now.year, month = now.month, day = now.day, hour = 12 }) / SEC_PER_DAY)
end

--- @param folder string The shared data of the dictionary.
--- @param read function read(path) -> text|nil.
--- @param clock table The driver's `os` library.
--- @param on_forgotten function on_forgotten(word|nil), nil for every word.
local function start(folder, read, clock, on_forgotten)
	local limits = Toml.decode(assert(read(folder .. "/constants.toml"), "constants.toml missing")).learned
	Owner.init({
		letters = Charset.load(folder .. "/charset.txt", read),
		limits = limits,
		file = require("dictionary.engine.learned_ports").sealed_file(limits),
		day = function() return today(clock) end,
		after = Timers.after,
		cancel = Timers.cancel,
		save_after_sec = limits.save_after_ms / 1000,
	})
	Owner.follow(function(word, kept) if not kept then on_forgotten(word) end end)
end

--- Reads the words kept, then follows what the user forgets. Once per driver life. A failure
--- is logged and stays here: the dictionary corrects without them.
--- @return boolean started
function M.start(...)
	local started, failure = xpcall(start, debug.traceback, ...)
	if not started then Logger.error("dictionary.learned", "The learned words were not started: %s.", tostring(failure)) end
	return started
end

return M
