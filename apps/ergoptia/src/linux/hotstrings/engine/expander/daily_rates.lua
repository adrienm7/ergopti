--- hotstrings/engine/expander/daily_rates.lua

--- ==============================================================================
--- MODULE: Daily Exchange Rates (Linux)
--- DESCRIPTION:
--- Gives the shared owner of the daily rates
--- (hotstrings/engine/matcher/answers/quick_answers/rates_refresh.lua) the HTTP
--- client, the timer and the storage of the daemon.
--- ==============================================================================

local M = {}

local RatesRefresh = require("hotstrings.engine.matcher.answers.quick_answers.rates_refresh")
local WordReset = require("hotstrings.engine.word_reset")
local LEAF = require("settings.engine.keys").LEAF

-- The owner of the one request the client keeps for this module.
local REQUEST_OWNER = "daily_rates"

local function request(url, headers, rule, callback)
	require("core.network.adapters.http_client").get(url, headers, {
		timeout_ms = rule.timeout_ms, max_body_bytes = rule.most_bytes, owner = REQUEST_OWNER,
		https_only = true, follow_redirects = false, failure_log_level = "info",
	}, function(result) callback(result.status, result.body, result.error) end)
end

--- Starts following hotstrings.quick_rates_daily.
--- @param ports table { is_paused = function() -> boolean }.
function M.start(ports)
	local Timer = require("core.events.timer_scheduler")
	local function after(seconds, callback)
		local handle = Timer.after(seconds, callback)
		return handle.armed and handle or nil
	end
	RatesRefresh.start({
		request = request, after = after, cancel = Timer.cancel, is_paused = ports.is_paused,
		is_on = WordReset.quick_rates_daily,
		currencies = function() return WordReset.answer_mode(LEAF.QUICK_CURRENCIES) end,
		logger = require("core.logger.engine.shim"), json = require("core.text.engine.json"),
		paths = require("core.fs.engine.paths"), file_system = require("core.fs.adapters.file_system"),
		storage = require("core.fs.adapters.storage"),
	})
end

M.stop = RatesRefresh.stop

return M
