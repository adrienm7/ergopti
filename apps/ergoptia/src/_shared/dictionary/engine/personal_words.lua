--- _shared/dictionary/engine/personal_words.lua

--- ==============================================================================
--- MODULE: The User's Own Words (Shared)
--- DESCRIPTION:
--- Gathers the words the user types often from the typing statistics, for the
--- completions of dictionary/engine/init.lua. macOS and Linux run this file;
--- windows/dictionary/engine/personal_words.ahk is its port.
---
--- FEATURES & RATIONALE:
--- 1. No store of its own: the statistics already count each word, behind their
---    filters of passwords, private windows and excluded applications. While
---    they are off nothing is read, and what was gathered is dropped.
--- 2. Never in the way of a key: one day at a time, a few rows a turn, only once
---    the user paused.
--- 3. The newest day grows while it is read: only what was added to it since is
---    counted. A day that lost words, or is gone, was erased by the user:
---    everything is gathered again.
--- ==============================================================================

local Learned = require("dictionary.engine.learned")
local Ledger = require("dictionary.engine.learned_ledger")

local M = {}
local Words = {}
Words.__index = Words

local PORTS = { "is_on", "days", "words_of", "after", "cancel", "now_ms", "erasures",
	"report" }

--- @param ports table {
---   is_on = function() -> whether the statistics are collected,
---   days = function(count) -> the days of the last `count` that hold words, "YYYY-MM-DD", the newest first, or nil,
---   words_of = function(day) -> { { token, count }, … } or nil,
---   after = function(seconds, fn) -> handle, cancel = function(handle),
---   now_ms = function() -> monotonic milliseconds,
---   erasures = function() -> a number that changes when statistics are erased, report = function(message) logs an error }
--- @return table
function M.new(ports)
	for _, name in ipairs(PORTS) do
		if type(ports) ~= "table" or type(ports[name]) ~= "function" then
			error("the personal words need the " .. name .. " port", 2)
		end
	end
	return setmetatable({ ports = ports, touched_at = -math.huge }, Words)
end

--- Drops what was gathered.
function Words:_forget()
	self.gathered, self.queue, self.rows = nil, nil, nil
	self.known, self.newest, self.counted, self.next_counted = {}, nil, {}, nil
end

--- Drops what was gathered when the statistics are off, or were erased since.
--- @return boolean usable
function Words:_check()
	local erasures = self.ports.erasures()
	local usable = self.ports.is_on() == true
	if not usable or erasures ~= self.erasures then self:_forget() end
	self.erasures = erasures
	return usable
end

--- Waits for the next turn.
function Words:_wait(seconds)
	self.timer = self.ports.after(seconds, function()
		self.timer = nil
		local ran, next_s = pcall(self._turn, self)
		if not ran then
			self.ports.report("the words of the statistics were not gathered: " .. tostring(next_s))
			self:_forget()
			next_s = self.settings.refresh_s
		end
		self:_wait(next_s)
	end)
end

--- Starts gathering for an engine, or starts again for another one.
--- @param engine table Dictionary.new's result.
function Words:start(engine)
	self:stop()
	self.engine, self.settings = engine, engine.constants.personal
	self.limits = engine:personal_limits()
	self:_wait(self.settings.turn_s)
end

--- Stops and drops everything.
function Words:stop()
	if self.timer ~= nil then self.ports.cancel(self.timer) end
	self.timer, self.engine = nil, nil
	self:_forget()
end

--- Gathers for the engine that completes, and drops everything without one. The
--- same engine again changes nothing.
--- @param engine table|nil Dictionary.new's result, or nil while nothing completes.
function Words:follow(engine)
	if engine == self.engine then return end
	if engine ~= nil then self:start(engine) else self:stop() end
end

--- A key was typed: the gathering waits for a pause.
function Words:touched()
	self.touched_at = self.ports.now_ms()
end

--- What is gathered so far, or nil while the statistics are off.
--- @return table|nil
function Words:memory()
	if self.gathered ~= nil then self:_check() end
	return self.gathered
end

--- Lists what there is to read: every day at first, then the newest one again
--- and those after it.
--- @return boolean listed False when the statistics did not answer.
function Words:_list()
	local days = self.ports.days(self.settings.days)
	if days == nil then return false end
	local present = {}
	for _, day in ipairs(days) do present[day] = true end
	for day in pairs(self.known) do
		-- The oldest days only leave the window; one that is gone from its middle was erased.
		local is_erased = #days == 0 or (not present[day] and day > days[#days])
		if is_erased then
			self:_forget()
			break
		end
	end
	if self.gathered == nil then self.gathered = Learned.create() end
	self.queue = {}
	for _, day in ipairs(days) do
		if self.newest == nil then self.queue[#self.queue + 1] = day
		elseif day >= self.newest then table.insert(self.queue, 1, day) end
	end
	self.latest = days[1]
	return true
end

--- Counts some rows of the day being read.
--- @return boolean kept False when the day lost words since its last reading.
function Words:_gather_rows()
	local last = math.min(self.at + self.settings.rows_a_turn - 1, #self.rows)
	local stamp = tonumber((self.day:gsub("-", "")))
	local again = self.day == self.newest
	for index = self.at, last do
		local token, count = self.rows[index][1], self.rows[index][2]
		local before = again and self.counted[token] or 0
		if count < before then return false end
		if count > before then
			Ledger.gather(self.gathered, self.limits, self.engine.charset, token, count - before, stamp)
		end
		if self.day == self.latest then self.counting[token] = count end
	end
	self.at = last + 1
	return true
end

--- One turn of the gathering.
--- @return number seconds Until the next one.
function Words:_turn()
	local s = self.settings
	if not self:_check() then return s.refresh_s end
	local quiet_for = self.ports.now_ms() - self.touched_at
	if quiet_for < s.quiet_ms then return (s.quiet_ms - quiet_for) / 1000 end
	if self.rows ~= nil then
		if not self:_gather_rows() then
			self:_forget()
			return s.turn_s
		end
		if self.at > #self.rows then
			self.rows = nil
			self.known[self.day] = true
			if self.day == self.latest then self.next_counted = self.counting end
		end
		return s.turn_s
	end
	if self.queue == nil then return self:_list() and s.turn_s or s.refresh_s end
	local day = table.remove(self.queue, 1)
	if day ~= nil then
		local rows = self.ports.words_of(day)
		if rows == nil then
			self:_forget()
			return s.refresh_s
		end
		self.rows, self.day, self.at, self.counting = rows, day, 1, {}
		return s.turn_s
	end
	self.queue = nil
	if self.next_counted ~= nil then self.newest, self.counted, self.next_counted = self.latest, self.next_counted, nil end
	Learned.trim(self.gathered, self.limits)
	return s.refresh_s
end

return M
