--- common/dictionary/engine/statistics_words.lua

--- ==============================================================================
--- MODULE: Words Of The Statistics (Shared)
--- DESCRIPTION:
--- Reads the words the typing statistics of this computer counted, for the
--- endings the word engine offers (words/data/counted_words.lua). macOS and Linux run
--- this file; on Windows, statistics_words.ahk asks the same of the engine's host.
---
--- FEATURES & RATIONALE:
--- 1. No setting and no store of its own: the statistics already count each word,
---    behind their filters of passwords, private windows and excluded
---    applications. While they are off nothing is read, and what was read goes.
--- 2. Never in the way of a key: one day a turn, only once the user paused.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "dictionary.statistics"

local Reading = {}
Reading.__index = Reading

local MS_PER_S = 1000
local PORTS = { "is_on", "days", "words_of", "erasures", "after", "cancel", "now_ms", "report" }
local ENGINE = { "counted_days", "count_day", "forget_counted" }

local function checked(from, names, what)
	for _, name in ipairs(names) do
		if type(from) ~= "table" or type(from[name]) ~= "function" then
			error("the words of the statistics need the " .. name .. " " .. what, 3)
		end
	end
end

--- @param ports table {
---   is_on = function() -> whether the statistics are collected,
---   days = function(count) -> the days of the last `count` that hold words, « YYYY-MM-DD », the newest first, or nil,
---   words_of = function(day) -> { { token, times }, … } or nil,
---   erasures = function() -> a number that changes when statistics are erased,
---   after = function(seconds, fn) -> handle, cancel = function(handle), now_ms = function() -> monotonic milliseconds,
---   report = function(message) logs an error }
--- @param engine table word_owner.lua.
--- @param settings table constants.toml [statistics_words].
--- @return table
function M.new(ports, engine, settings)
	checked(ports, PORTS, "port")
	checked(engine, ENGINE, "of the word engine")
	return setmetatable({ ports = ports, engine = engine, settings = settings, touched_at = -math.huge,
		erasures = ports.erasures(), wanted = nil, has_words = false, timer = nil }, Reading)
end

local function forget(self)
	self.wanted = nil
	if not self.has_words then return end
	self.has_words = false
	self.engine.forget_counted()
end

--- Lets the words go as soon as the statistics are off or were erased; to call before the words are asked for.
--- @return boolean usable Whether the statistics may be read.
function Reading:check()
	local erasures = self.ports.erasures()
	local is_on = self.ports.is_on() == true
	if not is_on or erasures ~= self.erasures then forget(self) end
	self.erasures = erasures
	return is_on
end

--- Asks which days to read, or reads the next one.
--- @return number seconds Until the next turn.
local function turn(self)
	local s = self.settings
	if not self:check() then return s.refresh_s end
	local quiet_for = self.ports.now_ms() - self.touched_at
	if quiet_for < s.quiet_ms then return (s.quiet_ms - quiet_for) / MS_PER_S end
	if self.wanted == nil then
		local days = self.ports.days(s.days)
		if days == nil then return s.refresh_s end
		self.wanted = self.engine.counted_days(days)
	end
	local day = table.remove(self.wanted, 1)
	if day == nil then
		self.wanted = nil
		return s.refresh_s
	end
	local rows = self.ports.words_of(day)
	if rows == nil then
		self.wanted = nil
		return s.refresh_s
	end
	self.has_words = true
	-- A day that lost words was erased: the days are asked again, every one this time.
	if not self.engine.count_day(day, rows) then self.wanted = nil end
	return s.turn_s
end

local function wait(self, seconds)
	self.timer = self.ports.after(seconds, function()
		self.timer = nil
		local ran, next_s = pcall(turn, self)
		if not ran then
			self.ports.report("the words of the statistics were not read: " .. tostring(next_s))
			forget(self)
			next_s = self.settings.refresh_s
		end
		wait(self, next_s)
	end)
end

--- Reads while endings are offered, and lets everything go otherwise.
--- @param is_wanted boolean
function Reading:follow(is_wanted)
	if is_wanted == (self.timer ~= nil) then return end
	if is_wanted then return wait(self, self.settings.turn_s) end
	self.ports.cancel(self.timer)
	self.timer = nil
	forget(self)
end

--- The reading of a Lua driver, over its timers and the settings of the shared data.
--- @param folder string The shared data of the dictionary.
--- @param read function read(path) -> text|nil.
--- @param source table The statistics of this driver: { is_on, days, words_of, erasures } as M.new takes them.
--- @param now_ms function A monotonic clock.
--- @param engine table word_owner.lua.
--- @return table
function M.of_driver(folder, read, source, now_ms, engine)
	local Timers = require("core.events.timer_scheduler")
	local Toml = require("core.text.engine.toml_codec.codec")
	local text = assert(read(folder .. "/constants.toml"), "constants.toml missing")
	return M.new({ is_on = source.is_on, days = source.days, words_of = source.words_of, erasures = source.erasures,
		after = Timers.after, cancel = Timers.cancel, now_ms = now_ms,
		report = function(message) Logger.error(LOG, "%s.", message) end }, engine, Toml.decode(text).statistics_words)
end

--- A key was typed: the reading waits for a pause.
function Reading:touched()
	self.touched_at = self.ports.now_ms()
end

return M
