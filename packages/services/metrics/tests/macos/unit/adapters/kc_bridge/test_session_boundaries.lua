--- tests/unit/metrics/adapters/kc_bridge/test_session_boundaries.lua

--- ==============================================================================
--- MODULE: Karabiner Bridge Session Boundaries
--- DESCRIPTION:
--- Which ledger lines belong to the running session, which watcher events are
--- still live, and which repeated initializations are the same bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

--- Runs a scenario with a loaded bridge and a press counter.
--- @param callback function Receives context, bridge and the recorded keycodes.
local function with_loaded(callback)
	fixture.with_context(function(ctx)
		local bridge = ctx.load()
		local presses = {}
		local sink = { log_karabiner_press = function(kc) presses[#presses + 1] = kc end }
		callback(ctx, bridge, presses, sink)
	end)
end

local function allow() return true end

helpers.describe("KC bridge session boundaries", function()
	helpers.it("never counts lines left in the ledger by an earlier session", function()
		with_loaded(function(ctx, bridge, presses, sink)
			ctx.append("a")
			ctx.append("a")
			assert(bridge.init({}, sink, {}, {}, allow) == true)
			ctx.watcher_callback()
			helpers.assert_eq(presses, {})
			ctx.append("b")
			ctx.watcher_callback()
			helpers.assert_eq(presses, { 1 })
		end)
	end)

	helpers.it("keeps the unread lines when start() is repeated on a running bridge", function()
		with_loaded(function(ctx, bridge, presses, sink)
			assert(bridge.init({}, sink, {}, {}, allow) == true)
			ctx.append("a")
			helpers.assert_eq(bridge.start(), true)
			helpers.assert_eq(#ctx.watchers, 1, "a running bridge keeps its one watcher")
			ctx.watcher_callback()
			helpers.assert_eq(presses, { 0 })
		end)
	end)

	helpers.it("discards what was written while stopped and ignores the retired watcher", function()
		with_loaded(function(ctx, bridge, presses, sink)
			assert(bridge.init({}, sink, {}, {}, allow) == true)
			local retired = ctx.watcher_callback
			helpers.assert_eq(bridge.stop(), true)
			ctx.append("a")
			retired()
			helpers.assert_eq(presses, {}, "a stopped bridge reads nothing")
			helpers.assert_eq(bridge.start(), true)
			ctx.append("b")
			retired()
			helpers.assert_eq(presses, {}, "a replaced watcher reads nothing")
			ctx.watcher_callback()
			helpers.assert_eq(presses, { 1 })
		end)
	end)

	helpers.it("keeps counting after a failed drain", function()
		with_loaded(function(ctx, bridge, presses, sink)
			local record = sink.log_karabiner_press
			assert(bridge.init({}, sink, {}, {}, allow) == true)
			sink.log_karabiner_press = function() error("injected sink failure") end
			ctx.append("a")
			ctx.watcher_callback()
			sink.log_karabiner_press = record
			ctx.append("b")
			ctx.watcher_callback()
			helpers.assert_true(presses[#presses] == 1, "the next press must still be counted")
		end)
	end)
end)

helpers.describe("KC bridge initialization and claims", function()
	helpers.it("refuses bad dependencies and stays unstartable", function()
		with_loaded(function(ctx, bridge)
			helpers.assert_eq(bridge.init(nil, nil, {}, {}, allow), false)
			helpers.assert_eq(bridge.init({}, nil, {}, {}, nil), false)
			helpers.assert_eq(bridge.init({}, nil, {}, {}, true), false)
			helpers.assert_eq(bridge.start(), false)
			helpers.assert_eq(#ctx.watchers, 0)
		end)
	end)

	helpers.it("accepts a repeated init only with every original dependency while running", function()
		with_loaded(function(_, bridge)
			local state, lm, config, actions = {}, {}, {}, {}
			assert(bridge.init(state, lm, config, actions, allow) == true)
			helpers.assert_eq(bridge.init(state, lm, config, actions, allow), true)
			helpers.assert_eq(bridge.init({}, lm, config, actions, allow), false)
			helpers.assert_eq(bridge.init(state, {}, config, actions, allow), false)
			helpers.assert_eq(bridge.init(state, lm, {}, actions, allow), false)
			helpers.assert_eq(bridge.init(state, lm, config, {}, allow), false)
			helpers.assert_eq(bridge.init(state, lm, config, actions, function() return true end), false)
			assert(bridge.stop() == true)
			helpers.assert_eq(bridge.init(state, lm, config, actions, allow), false,
				"a stopped bridge is not a committed one")
		end)
	end)

	helpers.it("claims the configured outputs at init, on every action slot but none", function()
		with_loaded(function(_, bridge)
			local actions = {
				{ id = "none", karabiner_to = { { key_code = "a" } } },
				{ id = "tap", karabiner_to = { "noise", { shell_command = "x" }, { key_code = "b" } } },
				{ id = "hold", karabiner_to = { { key_code = "c" } } },
				{ id = "bare" },
			}
			assert(bridge.init({}, nil, {
				one = { tap = "tap", hold = "hold" }, two = { tap = "none", hold = "bare" },
				three = { tap = "missing", hold = "none" },
			}, actions, allow) == true)
			helpers.assert_eq(bridge.is_ke_managed_output_kc(1), true)
			helpers.assert_eq(bridge.is_ke_managed_output_kc(8), true)
			helpers.assert_eq(bridge.is_ke_managed_output_kc(0), false, "the none slot claims nothing")
			helpers.assert_eq(bridge.get_stats().suppressed, 2)
		end)
	end)

	helpers.it("starts with no claim when the configuration is not ready", function()
		for _, pair in ipairs({ { nil, {} }, { {}, nil } }) do
			with_loaded(function(_, bridge)
				helpers.assert_eq(bridge.init({}, nil, pair[1], pair[2], allow), true)
				helpers.assert_eq(bridge.get_stats().suppressed, 0)
			end)
		end
	end)
end)
