--- tests/unit/diagnostics/engine/test_hid_diagnostic_mailbox_behaviour.lua

--- ==============================================================================
--- MODULE: HID Diagnostic Mailbox Behaviour
--- DESCRIPTION:
--- Pins the exact delivered lines, the pump's interval, the bounded capacity
--- per kind, the order of records, the overflow and recovery summaries with
--- their own retries, and the lifecycle refusals.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.events.timer_scheduler",
	"core.logger.engine.logger",
	"diagnostics.engine.hid_diagnostic_mailbox",
}

--- Loads a fresh mailbox over a recording scheduler and logger.
--- `world.refuse(tag, message)` returning true makes that log call raise.
local function with_mailbox(body)
	helpers.with_stub_scope(MODULES, function()
		local world = { logs = {}, intervals = {}, pumps = {}, cancels = 0, cancel_result = true,
			refuse = function() return false end }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "start", "success" }) do
			logger[level] = function(tag, message, ...)
				local line = string.format(message, ...)
				if world.refuse(tag, line) then error("sink refused", 0) end
				world.logs[#world.logs + 1] = { level = level, tag = tag, line = line }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			every = function(seconds, callback)
				world.intervals[#world.intervals + 1] = seconds
				world.pumps[#world.pumps + 1] = callback
				return { id = #world.pumps }, true
			end,
			cancel = function()
				world.cancels = world.cancels + 1
				return world.cancel_result
			end,
		}
		package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = nil
		local mailbox = require("diagnostics.engine.hid_diagnostic_mailbox")
		body(mailbox, world)
	end)
end

--- The delivered diagnostic lines of one level.
local function lines(world, level)
	local found = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then found[#found + 1] = entry end
	end
	return found
end

helpers.describe("HID mailbox: delivered records", function()
	helpers.it("pumps every two seconds and bounds the queue at sixty-four records", function()
		with_mailbox(function(M, world)
			helpers.assert_eq(M.DEFAULT_STATE.capacity, 64)
			helpers.assert_true(M.start())
			helpers.assert_eq(world.intervals, { 2 })
		end)
	end)

	helpers.it("delivers both kinds in publication order with their own tags and numbers", function()
		with_mailbox(function(M, world)
			M.start()
			M.report_resolver_failure({ section = "abcde", suffix = "xy" })
			M.report_preview_provider_failure(7.9)
			M.report_preview_provider_failure("7")
			M.report_resolver_failure(nil)
			M.report_resolver_failure({ section = 12, suffix = false })
			world.pumps[1]()
			local errors = lines(world, "error")
			local resolver = "Dynamic resolver raised; matching continued "
				.. "(%d-byte section identifier, %d-byte suffix; failure content withheld)."
			local preview = "Preview provider #%d raised; static fallback retained (failure content withheld)."
			helpers.assert_eq(errors, {
				{ level = "error", tag = "dynamic_hotstrings.rules", line = resolver:format(5, 2) },
				{ level = "error", tag = "keymap.llm_bridge", line = preview:format(7) },
				{ level = "error", tag = "keymap.llm_bridge", line = preview:format(0) },
				{ level = "error", tag = "dynamic_hotstrings.rules", line = resolver:format(0, 0) },
				{ level = "error", tag = "dynamic_hotstrings.rules", line = resolver:format(0, 0) },
			})
			helpers.assert_eq(M.status(), { running = true, pending = 0, overflow_preview = 0,
				overflow_resolver = 0, delivery_failures = 0 })
		end)
	end)
end)

helpers.describe("HID mailbox: overflow and recovery", function()
	helpers.it("retains exactly the capacity and counts the rest by kind", function()
		with_mailbox(function(M, world)
			for index = 1, 64 do helpers.assert_true(M.report_preview_provider_failure(index)) end
			helpers.assert_eq(M.status().overflow_preview, 0)
			helpers.assert_eq(M.status().pending, 64)
			helpers.assert_true(M.report_resolver_failure({}))
			helpers.assert_true(M.report_resolver_failure({}))
			helpers.assert_true(M.report_preview_provider_failure(65))
			helpers.assert_eq(M.status(), { running = false, pending = 64, overflow_preview = 1,
				overflow_resolver = 2, delivery_failures = 0 })
			M.start()
			world.pumps[1]()
			local errors = lines(world, "error")
			helpers.assert_eq(#errors, 65)
			helpers.assert_eq(errors[65], { level = "error", tag = "diagnostics.hid_mailbox",
				line = "HID diagnostic mailbox reached its 64-record bound; 1 preview-provider and 2 resolver "
					.. "failure(s) were coalesced without content." })
		end)
	end)

	helpers.it("reports an overflow of resolver failures alone", function()
		with_mailbox(function(M, world)
			for _ = 1, 65 do M.report_resolver_failure({}) end
			M.start()
			world.pumps[1]()
			helpers.assert_contains(lines(world, "error")[65].line, "0 preview-provider and 1 resolver")
			helpers.assert_eq(M.status().overflow_resolver, 0)
		end)
	end)

	helpers.it("keeps the overflow counts until the summary itself is delivered", function()
		with_mailbox(function(M, world)
			for index = 1, 66 do M.report_preview_provider_failure(index) end
			M.start()
			world.refuse = function(tag, line) return tag == "diagnostics.hid_mailbox" and line:find("bound") ~= nil end
			world.pumps[1]()
			helpers.assert_eq(M.status(), { running = true, pending = 0, overflow_preview = 2,
				overflow_resolver = 0, delivery_failures = 1 })
			world.refuse = function() return false end
			world.pumps[1]()
			helpers.assert_eq(M.status().overflow_preview, 0)
			helpers.assert_eq(M.status().delivery_failures, 0)
			helpers.assert_eq(lines(world, "warn"), { { level = "warn", tag = "diagnostics.hid_mailbox",
				line = "HID diagnostic delivery recovered after 1 failed off-HID pump attempt(s)." } })
		end)
	end)

	helpers.it("delivers no summary ahead of a blocked record and counts each failed attempt", function()
		with_mailbox(function(M, world)
			for index = 1, 65 do M.report_preview_provider_failure(index) end
			M.start()
			world.refuse = function(tag) return tag == "keymap.llm_bridge" end
			world.pumps[1]()
			world.pumps[1]()
			helpers.assert_eq(M.status().delivery_failures, 2)
			helpers.assert_eq(M.status().pending, 64)
			helpers.assert_eq(#lines(world, "error"), 0, "nothing overtakes the blocked record")
		end)
	end)

	helpers.it("retries the recovery warning until it is delivered", function()
		with_mailbox(function(M, world)
			M.report_preview_provider_failure(1)
			M.start()
			world.refuse = function() return true end
			world.logs = {}
			world.pumps[1]()
			world.refuse = function(_, line) return line:find("recovered") ~= nil end
			world.pumps[1]()
			helpers.assert_eq(M.status().pending, 0)
			helpers.assert_eq(M.status().delivery_failures, 2)
			world.refuse = function() return false end
			world.pumps[1]()
			helpers.assert_eq(M.status().delivery_failures, 0)
			helpers.assert_contains(lines(world, "warn")[1].line, "recovered after 2 failed")
			helpers.assert_eq(#lines(world, "warn"), 1)
		end)
	end)
end)

helpers.describe("HID mailbox: lifecycle", function()
	helpers.it("keeps the running pump on a second start", function()
		with_mailbox(function(M, world)
			helpers.assert_true(M.start())
			helpers.assert_true(M.start())
			helpers.assert_eq(#world.pumps, 1)
			helpers.assert_eq(world.cancels, 0)
			helpers.assert_eq(#lines(world, "warn"), 1)
			helpers.assert_true(M.is_running())
		end)
	end)

	helpers.it("pairs start and stop lines and drains what was pending at stop", function()
		with_mailbox(function(M, world)
			M.start()
			M.report_preview_provider_failure(5)
			helpers.assert_true(M.stop())
			helpers.assert_eq(#lines(world, "start"), 2)
			helpers.assert_eq(#lines(world, "success"), 2)
			helpers.assert_eq(M.status().pending, 0)
			helpers.assert_eq(#lines(world, "error"), 1)
			helpers.assert_eq(M.is_running(), false)
		end)
	end)

	helpers.it("refuses to report a stop whose drain failed, though the timer is gone", function()
		with_mailbox(function(M, world)
			M.start()
			M.report_preview_provider_failure(5)
			world.refuse = function(tag) return tag == "keymap.llm_bridge" end
			helpers.assert_eq(M.stop(), false)
			helpers.assert_eq(M.status().pending, 1)
			helpers.assert_eq(M.is_running(), false)
			helpers.assert_eq(#lines(world, "success"), 1, "only the start succeeded")
			helpers.assert_contains(lines(world, "error")[1].line, "retained pending records")
		end)
	end)

	helpers.it("stops cleanly when never started", function()
		with_mailbox(function(M, world)
			helpers.assert_true(M.stop())
			helpers.assert_eq(world.cancels, 0)
		end)
	end)
end)
