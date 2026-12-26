--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_ports.lua

--- ==============================================================================
--- MODULE: The Guard On Simpler Desktops
--- DESCRIPTION:
--- Without a helper for the window context, or without a watcher at all, the
--- guard still closes recording until a fresh verdict arrives. These cases also
--- state what it refuses to be built from.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.privacy.guard_world")

--- What a withdrawal threw away: cancellations, buffer resets, detector epochs.
local function lost(state)
	return state.cancels .. "/" .. state.resets .. "/" .. state.invalidations
end

helpers.describe("A watcher without window context", function()
	local function watch()
		return World.new({ mode = "watch" })
	end

	it("admits the field it is told of, and closes a password field", function()
		local guard, state = watch()
		helpers.assert_eq(guard.blocks_text(), false)
		helpers.assert_eq(state.take(), "true false/true")
		helpers.assert_eq(lost(state), "1/1/1")
		helpers.assert_eq(guard.blocks_text(), false)
		helpers.assert_eq(state.take(), "", "the same field changes nothing")
		helpers.assert_eq(lost(state), "1/1/1")
		state.field = World.field("/pw", World.PASSWORD)
		helpers.assert_eq(guard.blocks_text(), true)
		helpers.assert_eq(state.take(), "true true/true")
	end)

	it("tells the listener whether a field was admitted, and ignores titles", function()
		local _, state = watch()
		helpers.assert_eq(state.listener(World.field()), true)
		helpers.assert_eq(state.listener(World.field(), "Title"), false)
		helpers.assert_eq(state.listener(World.field(), nil), true)
		helpers.assert_eq(state.listener(nil), false)
	end)

	it("stays closed when the detector refuses or is missing", function()
		for _, broken in ipairs({
			{ accept = false },
			{ accept = function() error("no") end },
			{ options = { without = { "publishFocus" } } },
			{ options = { no_detector = true } },
		}) do
			local options = broken.options or {}
			options.mode = "watch"
			local guard, state = World.new(options)
			state.accept_focus = broken.accept
			helpers.assert_eq(state.listener(World.field()), false)
			helpers.assert_true(guard.blocks_text())
			helpers.assert_true(not state.take():find("false", 1, true))
		end
	end)

	it("waits for the focus to settle after a navigation", function()
		local guard, state = watch()
		state.listener(World.field())
		guard.invalidate()
		state.take()
		helpers.assert_eq(state.listener(World.field()), false, "not before the focus settled")
		helpers.assert_eq(state.take(), "")
		helpers.assert_eq(guard.refresh(), false)
		state.now = state.now + 249
		helpers.assert_eq(guard.refresh(), false)
		helpers.assert_eq(#state.barriers, 0)
		state.now = state.now + 1
		helpers.assert_eq(guard.refresh(), true)
		helpers.assert_eq(state.take(), "true false/true")
		helpers.assert_eq(guard.is_pending(), false)
		helpers.assert_eq(guard.refresh(true), false, "nothing is pending")
		helpers.assert_eq(#state.barriers, 1)
	end)

	it("admits at once a window already settled, even at the clock's start", function()
		local guard, state = watch()
		state.now = 0
		state.notify = false
		helpers.assert_eq(guard.prime(), true)
		helpers.assert_eq(guard.blocks_text(), false)
	end)
end)

helpers.describe("A detector without a watcher", function()
	local function probe(options)
		options = options or {}
		options.mode = "probe"
		return World.new(options)
	end

	it("publishes the verdict of a settled focus once", function()
		for _, case in ipairs({ { World.TEXT, "false/true" }, { World.PASSWORD, "true/true" } }) do
			local guard, state = probe()
			state.field.role = case[1]
			guard.invalidate()
			state.take()
			helpers.assert_eq(guard.refresh(), false)
			state.now = state.now + 249
			helpers.assert_eq(guard.refresh(), false)
			helpers.assert_eq(state.refreshed, nil)
			state.now = state.now + 1
			helpers.assert_eq(guard.refresh(), true)
			helpers.assert_eq(state.take(), case[2])
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(state.refreshed, 1)
			helpers.assert_eq(guard.is_pending(), false)
		end
	end)

	for _, case in ipairs({
		{ "the probe throws", function(state) state.on_refresh = function() error("no") end end },
		{ "the probe is refused", function(state) state.on_refresh = function() return false end end },
		{ "the verdict cannot be read", function(state) state.secure_answer = function() error("no") end end },
		{ "the verdict is no boolean", function(state) state.secure_answer = function() return nil end end },
	}) do
		it("stays closed, without hammering, when " .. case[1], function()
			local guard, state = probe()
			case[2](state)
			guard.invalidate()
			state.take()
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(state.take(), "true")
			helpers.assert_eq(guard.is_pending(), false)
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(state.refreshed, 1)
		end)
	end

	it("stays closed without a detector that can probe", function()
		for _, options in ipairs({ { no_detector = true }, { without = { "refresh" } } }) do
			local guard, state = probe(options)
			helpers.assert_eq(guard.refresh(true), false)
			helpers.assert_eq(state.take(), "true")
		end
	end)

	it("does nothing once stopped", function()
		local guard, state = probe()
		guard.invalidate()
		guard.stop()
		state.take()
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(state.refreshed, nil)
	end)
end)

helpers.describe("The guard's own requirements", function()
	local Guard = require("metrics.engine.focus_guard")
	local function keystats() return { set_secure_field = function() end } end
	local function nothing() return 0 end

	local function make(extra)
		local opts = { keystats = keystats(), now_ms = nothing }
		for key, value in pairs(extra) do opts[key] = value end
		return Guard.new(opts)
	end

	local function refused(build, why)
		local ok, reason = pcall(build)
		helpers.assert_eq(ok, false, why)
		helpers.assert_true(tostring(reason):find(why, 1, true) ~= nil, tostring(reason))
	end

	it("names the port it is missing", function()
		refused(function() return Guard.new() end, "keystats.set_secure_field")
		refused(function() return Guard.new("x") end, "keystats.set_secure_field")
		refused(function() return Guard.new({ now_ms = nothing }) end, "keystats.set_secure_field")
		refused(function() return Guard.new({ keystats = {}, now_ms = nothing }) end, "keystats.set_secure_field")
		refused(function() return Guard.new({ keystats = keystats() }) end, "monotonic now_ms")
		make({})
	end)

	it("requires context capture and publication together", function()
		local why = "must be provided together"
		refused(function() return make({ capture_context = nothing }) end, why)
		refused(function() return make({ publish_context = nothing }) end, why)
		refused(function() return make({ capture_context_async = nothing, retry_ms = 1 }) end, why)
		refused(function() return make({ capture_context_async = 5, retry_ms = 1, publish_context = nothing }) end, why)
		refused(function() return make({ capture_context_async = nothing, capture_context = nothing, retry_ms = 1,
			publish_context = nothing }) end, why)
		refused(function() return make({ capture_context = 5, publish_context = nothing }) end, why)
		make({ capture_context = nothing, publish_context = nothing })
		make({ capture_context_async = nothing, publish_context = nothing, retry_ms = 1 })
	end)

	it("requires a positive whole retry interval for the asynchronous helper", function()
		for _, retry in ipairs({ false, "5", 0, -1, 1.5 }) do
			refused(function()
				return make({ capture_context_async = nothing, publish_context = nothing, retry_ms = retry or nil })
			end, "positive integer retry interval")
		end
	end)

	it("refuses a window policy or a state observer that is no function", function()
		refused(function() return make({ window_policy = true }) end, "window_policy must be a function")
		refused(function() return make({ on_state = true }) end, "on_state must be a function")
	end)

	it("settles at once when no delay, or a negative one, is asked", function()
		for _, delay in ipairs({ false, -5 }) do
			local guard, state = World.new({ mode = "probe", opts = { settle_ms = delay } })
			guard.invalidate()
			helpers.assert_eq(guard.refresh(), true, tostring(delay))
			helpers.assert_eq(state.refreshed, 1)
		end
	end)
end)
