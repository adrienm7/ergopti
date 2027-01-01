--- hotstrings/engine/matcher/daily_rates.lua

--- ==============================================================================
--- MODULE: Daily Exchange Rates (macOS)
--- DESCRIPTION:
--- Gives the shared owner of the daily rates
--- (hotstrings/engine/matcher/answers/quick_answers/rates_refresh.lua) the HTTP
--- worker, the timer and the storage of the driver.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.logger")
local Paths = require("core.fs.engine.paths")
local RatesRefresh = require("hotstrings.engine.matcher.answers.quick_answers.rates_refresh")

--- The launcher's worker: it follows the proxy of the system and no redirect.
local function request(url, headers, rule, callback)
	local policy = Json.decode(FileSystem.read(Paths.shared("core/network/data/managed_network.json")))
	local contract = require("core.network.engine.failure").new(policy)
	local worker = require("core.network.adapters.managed_http_worker").new({
		timeout_sec = rule.timeout_ms // 1000,
		most_bytes = rule.most_bytes + rule.frames_bytes,
		classify = function(receipt) return contract.classify(receipt, {}) end,
	})
	local is_sent = worker.get(url, headers, function(result) callback(result.status, result.body, result.error) end)
	if is_sent ~= true then callback(0, nil, "not sent") end
end

--- Starts following hotstrings.quick_rates_daily. A failure costs the newer rates
--- alone, never the menu.
--- @param keymap table The keymap module, which holds the settings.
--- @param modules table The driver's modules; shortcuts_mod tells its pause.
--- @return table|nil session { stop }, nil when it could not start.
function M.start_session(keymap, modules)
	local Timer = require("core.events.timer_scheduler")
	local is_started, problem = pcall(RatesRefresh.start, {
		file_system = FileSystem, paths = Paths, json = Json, logger = Logger,
		storage = require("core.fs.adapters.storage"),
		request = request,
		after = function(seconds, callback)
			local handle, is_committed = Timer.after(seconds, callback)
			return is_committed and handle or nil
		end,
		cancel = Timer.cancel,
		is_on = function() return keymap.is_quick_rates_daily() end,
		currencies = function() return keymap.get_quick_currencies() end,
		is_paused = function()
			local shortcuts = modules.shortcuts_mod
			return shortcuts ~= nil and shortcuts.is_paused ~= nil and shortcuts.is_paused()
		end,
	})
	if is_started then return { stop = RatesRefresh.stop } end
	Logger.error("keymap.daily_rates", "The daily exchange rates could not start: %s.", tostring(problem))
	return nil
end

return M
