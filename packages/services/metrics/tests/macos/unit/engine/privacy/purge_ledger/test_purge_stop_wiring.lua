--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_stop_wiring.lua

--- ==============================================================================
--- MODULE: Turning The Metrics Off Starts The Pending Purge
--- DESCRIPTION:
--- The driver stops the engine when the metrics are off, also at a start: that is
--- when a recorded purge must still reach this device's history file.
--- ==============================================================================

local helpers = require("tests.helpers")
local ActivationFixture = require("tests.unit.metrics.engine.lifecycle.test_activation_callback_fail_closed")

local OFFLINE = "metrics.engine.journal.purge_offline"

helpers.describe("the engine stopped with the metrics off", function()
	helpers.it("asks for the recorded purges over its own metrics folders", function()
		local context = ActivationFixture.load_keystats({})
		local previous, calls = package.loaded[OFFLINE], {}
		package.loaded[OFFLINE] = { start = function(...) calls[#calls + 1] = { ... } end, cancel = function() end }
		local stopped, result = pcall(context.keystats.stop)
		package.loaded[OFFLINE] = previous
		helpers.assert_true(stopped, tostring(result))
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq({ calls[1][1], calls[1][2] }, { context.state.LOG_DIR, context.state.CACHE_DIR })
	end)
end)

helpers.describe("the engine running after a purge left a saved copy", function()
	helpers.it("tries the copy again from its maintenance timer", function()
		local names = { "metrics.adapters.private_copies", "metrics.adapters.transfer_host" }
		local previous, retries = {}, 0
		for index, name in ipairs(names) do previous[index] = package.loaded[name] end
		package.loaded[names[2]] = { attach = function() end, maintain = function() end }
		local context = ActivationFixture.load_keystats({ timer_lifecycle = true })
		package.loaded[names[1]] = { retry_purged = function() retries = retries + 1 end }
		for _, timer in pairs(context.timer_handles) do timer:fire() end
		for index, name in ipairs(names) do package.loaded[name] = previous[index] end
		helpers.assert_eq({ context.maintenance_calls, retries }, { 1, 1 })
	end)
end)

helpers.describe("a purge that has to tell the safety copy", function()
	local COPY, TRANSFER = "metrics.engine.journal.purge_copy", "metrics.adapters.transfer_host"
	local PATHS = { data_sql_path = "/metrics/by_device/device-a/data.sql" }

	helpers.it("reaches the statistics transfer as soon as the engine is loaded", function()
		package.loaded[COPY] = nil
		ActivationFixture.load_keystats({})
		local previous, told, answer = package.loaded[TRANSFER], {}, true
		package.loaded[TRANSFER] = { purge_ports = function()
			return { purged = function(device_id) told[#told + 1] = device_id return answer end }
		end }
		local PurgeCopy = require(COPY)
		local accepted = PurgeCopy.tell(PATHS)
		answer = false
		local refused = PurgeCopy.tell(PATHS)
		package.loaded[TRANSFER] = previous
		helpers.assert_eq({ accepted, refused, told }, { true, false, { "device-a", "device-a" } })
	end)

	helpers.it("is not taken for told when the transfer cannot be reached", function()
		package.loaded[COPY] = nil
		local PurgeCopy = require(COPY)
		helpers.assert_eq(PurgeCopy.tell(PATHS), false)
		package.loaded[COPY] = nil
	end)
end)
