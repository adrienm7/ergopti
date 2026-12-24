--- tests/unit/platform/input/synthetic_input/records/test_native_contract.lua

--- ==============================================================================
--- MODULE: Synthetic Input Native Contract Tests
--- DESCRIPTION:
--- The adapter refuses to load on a Mac whose Quartz bindings are incomplete and
--- names the missing one, and publishes the bounds its consumers rely on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

--- Each native member the adapter needs: how to take it away, and the name the
--- refusal must give so that the log says what is missing.
local MISSING = {
	{ "hs.eventtap is", function(hs) hs.eventtap = false end },
	{ "hs.eventtap.event is", function(hs) hs.eventtap.event = nil end },
	{ "hs.eventtap.event.properties is", function(hs) hs.eventtap.event.properties = nil end },
	{ "hs.eventtap.event.types is", function(hs) hs.eventtap.event.types = nil end },
	{ "eventSourceUserData is", function(hs) hs.eventtap.event.properties.eventSourceUserData = nil end },
	{ "eventSourceUnixProcessID is", function(hs)
		hs.eventtap.event.properties.eventSourceUnixProcessID = nil
	end },
	{ "mouseEventButtonNumber is", function(hs)
		hs.eventtap.event.properties.mouseEventButtonNumber = nil
	end },
	{ "otherMouseUp is", function(hs) hs.eventtap.event.types.otherMouseUp = nil end },
	{ "leftMouseUp is", function(hs) hs.eventtap.event.types.leftMouseUp = nil end },
	{ "rightMouseUp is", function(hs) hs.eventtap.event.types.rightMouseUp = nil end },
	{ "keyDown is", function(hs) hs.eventtap.event.types.keyDown = nil end },
	{ "keyUp is", function(hs) hs.eventtap.event.types.keyUp = nil end },
	{ "newKeyEvent is", function(hs) hs.eventtap.event.newKeyEvent = nil end },
	{ "newMouseEvent is", function(hs) hs.eventtap.event.newMouseEvent = nil end },
	{ "hs.eventtap.new is", function(hs) hs.eventtap.new = nil end },
	{ "hs.timer is", function(hs) hs.timer = false end },
	{ "hs.timer.doAfter is", function(hs) hs.timer.doAfter = nil end },
	{ "hs.timer.delayed is", function(hs) hs.timer.delayed = nil end },
	{ "hs.timer.delayed.new is", function(hs) hs.timer.delayed.new = nil end },
	{ "hs.timer.absoluteTime is", function(hs) hs.timer.absoluteTime = nil end },
	{ "hs.timer.absoluteTime returned", function(hs)
		hs.timer.absoluteTime = function() return nil end
	end },
	{ "hs.timer.secondsSinceEpoch is", function(hs) hs.timer.secondsSinceEpoch = nil end },
	{ "hs.timer.secondsSinceEpoch returned", function(hs)
		hs.timer.secondsSinceEpoch = function() return nil end
	end },
	{ "processID is", function(hs) hs.processInfo = false end },
	{ "processID is", function(hs) hs.processInfo = {} end },
	{ "hs.mouse.absolutePosition is", function(hs) hs.mouse = false end },
	{ "hs.mouse.absolutePosition is", function(hs) hs.mouse = {} end },
	{ "hs.application is", function(hs) hs.application = false end },
}

--- The bounds other modules and the native timing depend on.
local BOUNDS = {
	MAGIC = "ERGOPTI_SYNTHETIC_V1",
	RECORD_LIMIT = 4096,
	CONSUMER_LIMIT = 16,
	SESSION_BLOCK_HISTORY_LIMIT = 64,
	STALE_CONTEXT_DEDUPE_LIMIT = 4096,
	PUMP_DELIVERY_TIMEOUT_SEC = 0.25,
	STALE_PHYSICAL_EVENT_MS = 500,
	PUMP_MOUSE_BUTTON = 31,
	PUMP_WATCHDOG_MAX_FAILURES = 5,
	ACTION_LISTENER_RETRY_SEC = 0.05,
	ACTION_LISTENER_RETRY_MAX_SEC = 0.8,
	ACTION_LISTENER_MAX_ATTEMPTS = 5,
	SERIAL_POST_MAX_ATTEMPTS = 5,
	PERIODIC_OWNER_TICK_SEC = 0.005,
	IDLE_WAITER_TICK_SEC = 0.01,
	PACED_TRAILING_TICKS = 2,
}

--- Loads the adapter and returns why it refused.
--- @param options table World options.
--- @return string refusal Empty when it loaded.
local function refusal_of(options)
	local ok, err = pcall(World.run, options, function() end)
	return ok and "" or tostring(err)
end

helpers.describe("synthetic input: native contract", function()
	helpers.it("names the missing native member instead of loading half an adapter", function()
		for index, case in ipairs(MISSING) do
			local refusal = refusal_of({
				prepare = function(fixture) case[2](fixture.hs_overrides) end,
			})
			helpers.assert_true(refusal:find(case[1], 1, true) ~= nil,
				"case " .. index .. " must say « " .. case[1] .. " », got: " .. refusal:sub(1, 160))
		end
	end)

	helpers.it("publishes the bounds its consumers and the timings rely on", function()
		World.run(nil, function(synthetic)
			for name, value in pairs(BOUNDS) do
				helpers.assert_eq(synthetic[name], value, name)
			end
		end)
	end)

	helpers.it("starts with no work of its own", function()
		World.run(nil, function(synthetic)
			local stats = synthetic.stats()
			for _, name in ipairs({ "generation", "action_handoffs", "active_transactions",
				"records", "pending", "pending_deferred", "pending_loopbacks",
				"pending_lifecycle_callbacks", "pending_post_callback_actions",
				"pending_ordered_input_actions", "pending_ordered_physical_replays",
				"pending_periodic_cleanup", "prepared_mouse_events", "stale_context_tags" }) do
				helpers.assert_eq(stats[name], 0, name .. " of a fresh adapter")
			end
			helpers.assert_eq(stats.pump_started, false, "the pump starts lazily")
		end)
	end)
end)

--- Refusals of the two retained lifecycle dispatchers, by creation order.
local DISPATCHER_REFUSALS = {
	{ label = "raises", answer = function() error("no delayed timer") end, detail = "no delayed timer" },
	{ label = "answers nil", answer = function() return nil end, detail = "nil" },
	{ label = "has no start", answer = function() return { stop = function() end } end, detail = "table" },
}

helpers.describe("synthetic input: lifecycle dispatchers are part of the contract", function()
	helpers.it("refuses to load without its primary or its backup dispatcher", function()
		for position, role in ipairs({ "primary", "backup" }) do
			for _, case in ipairs(DISPATCHER_REFUSALS) do
				local refusal = refusal_of({
					prepare = function(fixture)
						local create, calls = fixture.timer.delayed.new, 0
						fixture.timer.delayed.new = function(...)
							calls = calls + 1
							if calls == position then return case.answer() end
							return create(...)
						end
					end,
				})
				local label = role .. " " .. case.label
				helpers.assert_true(refusal:find("deferred lifecycle " .. role
					.. " dispatcher is unavailable: ", 1, true) ~= nil,
					label .. " must be named, got: " .. refusal:sub(1, 160))
				helpers.assert_true(refusal:find(case.detail, 1, true) ~= nil,
					label .. " must keep the native detail")
			end
		end
	end)
end)
