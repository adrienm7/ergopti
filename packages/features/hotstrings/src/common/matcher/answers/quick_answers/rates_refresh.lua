--- common/hotstrings/engine/matcher/answers/quick_answers/rates_refresh.lua

--- ==============================================================================
--- MODULE: Daily Exchange Rates (shared)
--- DESCRIPTION:
--- Asks the European Central Bank for its public file of rates once a day, when the
--- user turned hotstrings.quick_rates_daily on, and keeps the last good one.
---
--- FEATURES & RATIONALE:
--- 1. A timer alone asks, never a question the user types: the request does not even
---    say that an amount was converted, and it holds nothing but the name of the program.
--- 2. Off, no timer runs and nothing is asked. Turned off while an answer is awaited,
---    the answer is dropped.
--- 3. The bank sees at most one question a day. One that never left the computer, no
---    network being there, is tried again after an hour.
--- 4. A refused file leaves the last good rates; an offer always shows their day.
--- ==============================================================================

local M = {}

local HostZone = require("core.timing.host_zone")
local AnswerModes = require("hotstrings.engine.matcher.answers.typed_sum").MODE
local Rates = require("hotstrings.engine.matcher.answers.quick_answers.rates")

-- The rule of the questions, below common/.
M.RULE_PATH = "hotstrings/data/quick_answers/rates_refresh.json"

-- The name of this owner in the log.
local LOG = "hotstrings.daily_rates"

local OK_STATUS = 200

-- The owner that runs, nil before the start and after the stop.
local _running = nil

local PORTS = { "request", "after", "cancel", "load", "save", "now", "is_wanted", "is_paused", "log" }

local Owner = {}
Owner.__index = Owner

--- What an earlier session kept, read once; its rates serve when they are good.
function Owner:kept()
	if self.record ~= nil then return self.record end
	local stored = self.ports.load()
	self.record = type(stored) == "table" and stored or {}
	if self.record.rates ~= nil then
		local rates, problem = Rates.admit(self.record.rates, self.rule)
		if rates == nil then self.ports.log.warn("The exchange rates kept are refused: %s.", problem) end
		self.record.rates = rates
		Rates.keep(rates)
	end
	return self.record
end

--- Takes the answer of the bank, or says why not.
function Owner:answered(status, body, problem)
	local ports = self.ports
	local last = { asked_at = ports.now(), is_unsent = status == 0, rates = self:kept().rates }
	local rates = nil
	if status == OK_STATUS then
		rates, problem = Rates.read(body, self.rule)
	elseif status ~= 0 then
		problem = "HTTP " .. tostring(status)
	end
	last.rates = rates or last.rates
	self.record = last
	if ports.save(last) ~= true then
		ports.log.error("The exchange rates could not be saved; this session keeps them.")
	end
	if rates ~= nil then
		Rates.keep(rates)
		return ports.log.info("Exchange rates of %s received.", rates.day)
	end
	-- No network is no fault.
	local level = status == 0 and ports.log.info or ports.log.warn
	level("No new exchange rates: %s; the last good ones stay.", tostring(problem))
end

function Owner:ask()
	local rule, question = self.rule, {}
	self.asking = question
	self.ports.log.debug("Asking for the exchange rates of the day.")
	self.ports.request(rule.url, { ["User-Agent"] = rule.user_agent }, rule, function(status, body, problem)
		if self.asking ~= question then return end
		self.asking = nil
		self:answered(tonumber(status) or 0, body, problem)
	end)
end

function Owner:look()
	self.timer = nil
	if not self.ports.is_wanted() then return end
	self:arm(self.rule.look_sec)
	if self.asking == nil and self.ports.is_paused() ~= true
		and Rates.is_due(self:kept(), self.ports.now(), self.rule) then
		self:ask()
	end
end

function Owner:arm(seconds)
	self.timer = self.ports.after(seconds, function() self:look() end)
	if self.timer == nil then self.ports.log.error("The timer of the exchange rates could not be set.") end
end

--- Stops asking; an answer on its way is dropped.
function Owner:stop()
	self.asking = nil
	if self.timer ~= nil then self.ports.cancel(self.timer) end
	self.timer = nil
end

--- Follows the settings: to be called at the start and when one of them changes.
--- The rates already kept serve whatever the setting, being the newest known.
function Owner:sync()
	self:kept()
	if not self.ports.is_wanted() then return self:stop() end
	if self.timer == nil then self:arm(self.rule.first_sec) end
end

--- Creates the owner of the questions.
--- @param rule table rates_refresh.json.
--- @param ports table
---   request function(url, headers, rule, callback) -> nil. rule.timeout_ms and rule.most_bytes
---     bound the answer; callback(status, body, problem) once, status 0 when no answer came.
---   after function(seconds, callback) -> handle, or nil when no timer could be set.
---   cancel function(handle).
---   load function() -> any What save was last given, nil before.
---   save function(record) -> boolean.
---   now function() -> number Seconds since 1970.
---   is_wanted function() -> boolean The setting, and that currencies are answered at all.
---   is_paused function() -> boolean|nil The driver's pause.
---   log table { debug, info, warn, error }, each function(format, ...).
--- @return table owner { sync, stop }
function M.new(rule, ports)
	for _, name in ipairs(PORTS) do
		if ports[name] == nil then error("the daily rates need the " .. name .. " port", 2) end
	end
	return setmetatable({ rule = rule, ports = ports }, Owner)
end

--- The log of this owner, in the driver's.
local function log_of(logger)
	local log = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		log[level] = function(...) logger[level](LOG, ...) end
	end
	return log
end

--- Starts asking, once for a driver.
--- @param host table What the driver gives:
---   file_system table { read(path) -> string|nil }; paths table { shared(path) };
---     json table { decode(text) -> table }.
---   request, after, cancel, is_paused As M.new.
---   storage table { get(key), set(key, value) -> boolean }.
---   is_on function() -> boolean hotstrings.quick_rates_daily.
---   currencies function() -> string The answer mode of the currencies.
---   logger table The driver's logger.
function M.start(host)
	if _running ~= nil then error("the daily rates are already started", 2) end
	local text = assert(host.file_system.read(host.paths.shared(M.RULE_PATH)), "the rule of the daily rates is unreadable")
	local rule = host.json.decode(text)
	_running = M.new(rule, {
		request = host.request, after = host.after, cancel = host.cancel, is_paused = host.is_paused,
		load = function() return host.storage.get(rule.storage_key) end,
		save = function(record) return host.storage.set(rule.storage_key, record) end,
		now = HostZone.now,
		is_wanted = function()
			return host.is_on() and host.currencies() ~= AnswerModes.OFF
		end,
		log = log_of(host.logger),
	})
	_running:sync()
end

--- Follows a setting that changed; nothing before the start, which reads them all.
function M.sync()
	if _running ~= nil then _running:sync() end
end

--- Stops asking, when the driver ends.
function M.stop()
	if _running ~= nil then _running:stop() end
	_running = nil
end

return M
