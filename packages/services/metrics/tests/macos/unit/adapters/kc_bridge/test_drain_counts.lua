--- tests/unit/metrics/adapters/kc_bridge/test_drain_counts.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger Drain Counts
--- DESCRIPTION:
--- Appends real ledger lines and checks exactly what reaches the metrics: one
--- press or release per line, on the right key, application and duration, never
--- twice and never once the bridge was told not to persist.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

local NANOSECONDS_PER_MS = 1000000

-- Ledger name, macOS key name the host map is asked for, probe keycode.
local NAMES = {
	{ "left_command", "cmd", 201 }, { "right_command", "rightcmd", 202 },
	{ "left_shift", "shift", 203 }, { "right_shift", "rightshift", 204 },
	{ "left_option", "alt", 205 }, { "right_option", "rightalt", 206 },
	{ "left_control", "ctrl", 207 }, { "right_control", "rightctrl", 208 },
	{ "delete_or_backspace", "delete", 209 }, { "delete_forward", "forwarddelete", 210 },
	{ "return_or_enter", "return", 211 }, { "spacebar", "space", 212 },
	{ "caps_lock", "capslock", 213 }, { "left_arrow", "left", 214 },
	{ "right_arrow", "right", 215 }, { "up_arrow", "up", 216 },
	{ "down_arrow", "down", 217 }, { "page_up", "pageup", 218 },
	{ "page_down", "pagedown", 219 },
}

--- Runs a scenario on an initialized bridge with a recording log manager.
--- @param callback function Receives the scenario context.
--- @param options table|nil state (core state), gate (persistence predicate).
local function with_bridge(callback, options)
	options = options or {}
	fixture.with_context(function(ctx)
		local bridge = ctx.load()
		ctx.now_ms = 0
		_G.hs.timer.absoluteTime = function() return ctx.now_ms * NANOSECONDS_PER_MS end
		for _, name in ipairs(NAMES) do _G.hs.keycodes.map[name[2]] = name[3] end
		ctx.state = options.state or { active_app_name = "Notes" }
		ctx.rows = {}
		ctx.log_manager = {
			log_karabiner_press = function(kc, app) ctx.rows[#ctx.rows + 1] = { "press", kc, app } end,
			log_karabiner_release = function(kc, app, hold)
				ctx.rows[#ctx.rows + 1] = { "release", kc, app, hold }
			end,
		}
		assert(bridge.init(ctx.state, ctx.log_manager, {}, {}, options.gate or function() return true end) == true)
		ctx.bridge = bridge
		--- Appends every line, then delivers one watcher event.
		function ctx.drain(...)
			for _, line in ipairs({ ... }) do ctx.append(line) end
			ctx.watcher_callback()
		end
		callback(ctx)
	end)
end

helpers.describe("KC ledger counts", function()
	helpers.it("credits each Karabiner name to its own key", function()
		with_bridge(function(ctx)
			local expected = {}
			for index, name in ipairs(NAMES) do
				ctx.append(name[1])
				expected[index] = { "press", name[3], "Notes" }
			end
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, expected)
			helpers.assert_eq(ctx.bridge.get_stats().drained_total, #NAMES)
		end)
	end)

	helpers.it("never credits the same line twice", function()
		with_bridge(function(ctx)
			ctx.drain("a")
			ctx.watcher_callback()
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, { { "press", 0, "Notes" } })
			helpers.assert_eq(ctx.bridge.get_stats().drained_total, 1)
			ctx.drain("b")
			helpers.assert_eq(ctx.rows, { { "press", 0, "Notes" }, { "press", 1, "Notes" } })
			helpers.assert_eq(ctx.bridge.get_stats().drained_total, 2)
		end)
	end)

	helpers.it("ignores blank lines, padding and unknown names without counting them", function()
		with_bridge(function(ctx)
			ctx.drain("", "   ", "  a  ", "no_such_key", "U:no_such_key", "\tU:b\r")
			helpers.assert_eq(ctx.rows, { { "press", 0, "Notes" }, { "release", 1, "Notes", 0 } })
			helpers.assert_eq(ctx.bridge.get_stats().drained_total, 2)
		end)
	end)

	helpers.it("reports each key's own hold duration, once", function()
		with_bridge(function(ctx)
			ctx.now_ms = 1000
			ctx.drain("a")
			ctx.now_ms = 1100.25
			ctx.drain("b")
			ctx.now_ms = 1250.75
			ctx.drain("U:a")
			ctx.now_ms = 1500.25
			ctx.drain("U:b")
			ctx.now_ms = 1600
			ctx.drain("U:a", "U:c")
			helpers.assert_eq(ctx.rows, {
				{ "press", 0, "Notes" }, { "press", 1, "Notes" },
				{ "release", 0, "Notes", 250 }, { "release", 1, "Notes", 400 },
				{ "release", 0, "Notes", 0 }, { "release", 8, "Notes", 0 },
			})
		end)
	end)
end)

helpers.describe("KC ledger counts: application, gate and restart", function()
	helpers.it("lends no press time to a release after a stop and restart", function()
		with_bridge(function(ctx)
			ctx.now_ms = 1000
			ctx.drain("a")
			assert(ctx.bridge.stop() == true)
			assert(ctx.bridge.start() == true)
			ctx.now_ms = 90000
			ctx.drain("U:a")
			helpers.assert_eq(ctx.rows[#ctx.rows], { "release", 0, "Notes", 0 })
		end)
	end)

	helpers.it("names the application Unknown when none is published", function()
		for _, state in ipairs({ {}, { active_app_name = 42 }, { active_app_name = false } }) do
			with_bridge(function(ctx)
				ctx.drain("a", "U:a")
				helpers.assert_eq(ctx.rows, { { "press", 0, "Unknown" }, { "release", 0, "Unknown", 0 } })
			end, { state = state })
		end
	end)

	helpers.it("persists nothing unless the gate answers exactly true, and replays nothing later", function()
		for _, answer in ipairs({ "false", "nil", "text", "number", "raise" }) do
			local verdict = answer
			with_bridge(function(ctx)
				ctx.drain("a", "U:a")
				helpers.assert_eq(ctx.rows, {}, answer .. ": nothing may reach the metrics")
				verdict = "open"
				ctx.watcher_callback()
				helpers.assert_eq(ctx.rows, {}, answer .. ": a refused line is never replayed")
				ctx.drain("b")
				helpers.assert_eq(ctx.rows, { { "press", 1, "Notes" } })
			end, { gate = function()
				if verdict == "open" then return true end
				if verdict == "raise" then error("injected gate failure") end
				if verdict == "text" then return "yes" end
				if verdict == "number" then return 1 end
				if verdict == "false" then return false end
				return nil
			end })
		end
	end)
end)

helpers.describe("KC ledger counts: sinks, truncation and stats", function()
	helpers.it("still counts presses for a log manager without a release sink", function()
		with_bridge(function(ctx)
			ctx.log_manager.log_karabiner_release = nil
			ctx.drain("a", "U:a", "b")
			helpers.assert_eq(ctx.rows, { { "press", 0, "Notes" }, { "press", 1, "Notes" } })
		end)
	end)

	helpers.it("reads a truncated ledger again from its first byte", function()
		with_bridge(function(ctx)
			ctx.drain("a", "a", "a")
			local handle = assert(io.open(ctx.root .. "/metrics/karabiner_kc.log", "w"))
			assert(handle:write("b\n"))
			assert(handle:close())
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows[#ctx.rows], { "press", 1, "Notes" })
			helpers.assert_eq(#ctx.rows, 4)
			helpers.assert_eq(ctx.bridge.get_stats().offset, 2)
		end)
	end)

	helpers.it("survives a log sink that raises and keeps draining", function()
		with_bridge(function(ctx)
			local record = ctx.log_manager.log_karabiner_press
			ctx.log_manager.log_karabiner_press = function() error("injected sink failure") end
			ctx.drain("a")
			ctx.log_manager.log_karabiner_press = record
			ctx.watcher_callback()
			helpers.assert_true(#ctx.rows <= 1, "a failed drain may retry its line but never double it")
		end)
	end)

	helpers.it("answers its ledger path, byte offset and claimed key count", function()
		with_bridge(function(ctx)
			local bridge = ctx.bridge
			bridge.refresh_managed_set({ k = { tap = "both", hold = "none" } },
				{ { id = "both", karabiner_to = { { key_code = "a" }, { key_code = "b" } } } })
			ctx.drain("a")
			local stats = bridge.get_stats()
			helpers.assert_eq(stats.log_path, ctx.root .. "/metrics/karabiner_kc.log")
			helpers.assert_eq(stats.offset, 2)
			helpers.assert_eq(stats.suppressed, 2)
		end)
	end)
end)
