--- tests/unit/shortcuts/engine/keep_awake/test_keep_awake_jitter_ticks.lua

--- ==============================================================================
--- MODULE: Keep-Awake Jitter Tick Tests (macOS)
--- DESCRIPTION:
--- What keep-awake does between the toggle and its end: where the pointer goes
--- at each tick and back, the heartbeat key, and what happens when a timer is
--- refused or a callback of an ended session is delivered late.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")
local Timings = require("core.timing.engine.timings")
local Keycodes = require("platform.input.keycodes")

local JITTER = Timings.count("keep_awake", "jitter_px")
local TICK_MIN = Timings.sec("keep_awake", "tick_min_ms")
local TICK_MAX = Timings.sec("keep_awake", "tick_max_ms")

local function frame(x, y, w, h)
	return { frame = function() return { x = x, y = y, w = w, h = h } end }
end

--- The pointer moves made after the activation's one-pixel nudge.
local function last_move(desk)
	return desk.moves[#desk.moves]
end

--- Turns keep-awake on and returns the number of pointer moves so far.
local function start(desk)
	assert(desk.system.toggle_awake() == true)
	return #desk.moves
end

helpers.describe("keep-awake jitter ticks", function()
	helpers.it("arms a tick between the shared bounds and nudges one pixel either way", function()
		for edge, offset in pairs({ low = -1, high = 1 }) do
			Desk.with({ random_edge = edge }, function(desk)
				start(desk)
				helpers.assert_eq(desk.timers[1].delay, TICK_MIN + 0.5 * (TICK_MAX - TICK_MIN))
				helpers.assert_eq(desk.moves, { { x = 500 + offset, y = 400 } })
			end)
		end
	end)

	helpers.it("moves within the jitter radius of the origin, then returns there", function()
		for edge, sign in pairs({ low = -1, high = 1 }) do
			Desk.with({ random_edge = edge }, function(desk)
				start(desk)
				desk:fire(1)
				helpers.assert_eq(last_move(desk), { x = 500 + sign * JITTER, y = 400 + sign * JITTER })
				helpers.assert_eq(desk.declared, 1, "the display is told the user is there")
				helpers.assert_eq(desk.timers[2].delay, Timings.sec("keep_awake", "return_delay_ms"))
				desk:fire(2)
				helpers.assert_eq(last_move(desk), { x = 500, y = 400 })
				helpers.assert_eq(#desk.strokes, 1, "one heartbeat per tick")
				helpers.assert_eq(desk.strokes[1].key, Keycodes.F18_WAKE_OS)
				helpers.assert_eq(desk.strokes[1].delay, 0, "the stroke must not block the run loop")
				helpers.assert_eq(desk.strokes[1].transaction.effect, "replacement")
				helpers.assert_eq(#desk.timers, 3, "the next tick is armed")
			end)
		end
	end)

	helpers.it("jitters around the origin recorded at the start, not where the pointer drifted", function()
		Desk.with({}, function(desk)
			start(desk)
			desk.pointer = { x = 502, y = 402 }
			desk:fire(1)
			helpers.assert_eq(last_move(desk), { x = 500 - JITTER, y = 400 - JITTER })
		end)
	end)

	helpers.it("keeps the pointer inside the screen it is on", function()
		local screen = frame(100, 200, 50, 40)
		for _, case in ipairs({
			{ edge = "low", pointer = { x = 100, y = 200 }, expected = { x = 100, y = 200 } },
			{ edge = "high", pointer = { x = 149, y = 239 }, expected = { x = 149, y = 239 } },
		}) do
			for _, field in ipairs({ "screen", "main_screen" }) do
				Desk.with({ random_edge = case.edge, pointer = case.pointer, [field] = screen }, function(desk)
					start(desk)
					desk:fire(1)
					helpers.assert_eq(last_move(desk), case.expected, field)
				end)
			end
		end
	end)

	helpers.it("still ticks when no screen or an unreadable screen is reported", function()
		for _, screen in ipairs({ false, {} }) do
			Desk.with({ screen = screen or nil }, function(desk)
				start(desk)
				desk:fire(1)
				helpers.assert_eq(last_move(desk), { x = 500 - JITTER, y = 400 - JITTER })
				helpers.assert_eq(#desk.strokes, 1)
				helpers.assert_eq(desk.system.is_awake_active(), true)
			end)
		end
	end)
end)

helpers.describe("keep-awake jitter ticks, part 2", function()
	helpers.it("uses the pointer read at the tick when none was readable at the start", function()
		Desk.with({ mouse_raises = true }, function(desk)
			helpers.assert_eq(desk.system.toggle_awake(), true)
			helpers.assert_eq(desk.moves, {})
			desk.mouse_raises = false
			desk:fire(1)
			helpers.assert_eq(last_move(desk), { x = 500 - JITTER, y = 400 - JITTER })
		end)
		Desk.with({ mouse_raises = true }, function(desk)
			start(desk)
			desk:fire(1)
			helpers.assert_eq(desk.moves, {}, "no origin, no move")
			helpers.assert_eq(#desk.strokes, 1, "the heartbeat does not depend on the pointer")
			helpers.assert_eq(desk.declared, 0)
		end)
		Desk.with({}, function(desk)
			desk.pointer = nil
			start(desk)
			desk:fire(1)
			helpers.assert_eq(desk.moves, {})
			helpers.assert_eq(#desk.strokes, 1)
		end)
	end)

	helpers.it("ignores a tick or a return delivered after its session ended", function()
		local endings = {
			toggle = function(desk) desk.system.toggle_awake() end,
			stop = function(desk) desk.system.stop_awake() end,
			activity = function(desk)
				desk.awake = desk.awake + 60
				desk.taps[1].callback(desk:event({ type = desk.types.scrollWheel }))
				desk:run_deferred()
			end,
		}
		for name, finish in pairs(endings) do
			for _, restart in ipairs({ false, true }) do
				Desk.with({}, function(desk)
					start(desk)
					desk:fire(1)
					finish(desk)
					if restart then start(desk) end
					local moves, timers, keys = #desk.moves, #desk.timers, #desk.strokes
					desk:fire(2)
					desk:fire(3)
					helpers.assert_eq(#desk.moves, moves, name .. " restart=" .. tostring(restart))
					helpers.assert_eq(#desk.timers, timers, name)
					helpers.assert_eq(#desk.strokes, keys, name)
				end)
			end
		end
	end)

	helpers.it("keeps the new session's timers when an old callback arrives late", function()
		Desk.with({}, function(desk)
			start(desk)
			desk.system.toggle_awake()
			start(desk)
			desk:fire(1)
			desk.system.toggle_awake()
			helpers.assert_eq(desk.timers[2].timer, nil, "the live tick was canceled by the toggle")
		end)
		Desk.with({}, function(desk)
			start(desk)
			desk:fire(1)
			desk:fire(3)
			desk:fire(2)
			desk.system.toggle_awake()
			helpers.assert_eq(desk.timers[4].timer, nil, "the pending return was canceled by the toggle")
			helpers.assert_eq(desk.timers[5].timer, nil, "the pending tick was canceled by the toggle")
		end)
	end)
end)

helpers.describe("keep-awake jitter ticks, part 3", function()
	helpers.it("reports a fired timer that could not be released as pending cleanup", function()
		for _, index in ipairs({ 2, 3 }) do
			Desk.with({}, function(desk)
				start(desk)
				desk:fire(1)
				desk.timers[index].refuse = true
				if index == 2 then desk:fire(2, true) end
				helpers.assert_eq(desk.system.toggle_awake(), false, "timer " .. index)
			end)
		end
	end)

	helpers.it("ends the session when the previous cursor return cannot be canceled", function()
		Desk.with({}, function(desk)
			start(desk)
			desk:fire(1)
			desk.timers[2].refuse = true
			local closed = #desk.closed
			desk:fire(3)
			helpers.assert_eq(desk.system.is_awake_active(), false)
			helpers.assert_eq(desk.taps[1].enabled, false, "the input watcher is stopped")
			helpers.assert_true(#desk.closed > closed, "the banner is closed")
			helpers.assert_eq(#desk.timers, 3, "no further tick")
			helpers.assert_contains(desk:log_text("error"), "cursor-return cleanup did not settle")
			desk.timers[2].refuse = false
			start(desk)
			local moves = #desk.moves
			desk:fire(2)
			helpers.assert_eq(#desk.moves, moves, "the retained return stays inert")
		end)
	end)

	helpers.it("retries the cursor return of the previous tick before moving again", function()
		Desk.with({}, function(desk)
			start(desk)
			desk:fire(1)
			desk:fire(3)
			helpers.assert_eq(desk.timers[2].timer, nil)
			helpers.assert_eq(desk.system.is_awake_active(), true)
			helpers.assert_eq(#desk.timers, 5)
		end)
	end)

	helpers.it("restores the pointer at once when the return timer does not commit", function()
		for _, plan in ipairs({ { raise = true }, { committed = false }, { committed = false, refuse = true } }) do
			Desk.with({ timer_plans = { [2] = plan } }, function(desk)
				start(desk)
				desk:fire(1)
				helpers.assert_eq(last_move(desk), { x = 500, y = 400 })
				helpers.assert_contains(desk:log_text("error"), "cursor-return timer did not commit")
				helpers.assert_eq(desk.system.is_awake_active(), true)
				helpers.assert_eq(desk.system.toggle_awake(), plan.refuse ~= true,
					"an unreleased return timer stays a debt")
			end)
		end
		Desk.with({}, function(desk)
			start(desk)
			desk:fire(1)
			helpers.assert_eq(last_move(desk), { x = 500 - JITTER, y = 400 - JITTER },
				"a committed return leaves the pointer out until it fires")
		end)
	end)
end)

helpers.describe("keep-awake jitter ticks, part 4", function()
	helpers.it("ends the session when the next tick cannot be armed", function()
		for _, case in ipairs({
			{ plan = { raise = true }, message = "jitter timer construction raised" },
			{ plan = { committed = false }, message = "jitter timer did not commit" },
		}) do
			Desk.with({ timer_plans = { [3] = case.plan } }, function(desk)
				start(desk)
				local closed = #desk.closed
				desk:fire(1)
				helpers.assert_eq(desk.system.is_awake_active(), false)
				helpers.assert_eq(desk.taps[1].enabled, false)
				helpers.assert_eq(desk.timers[2].timer, nil, "the cursor return is canceled")
				helpers.assert_true(#desk.closed > closed)
				helpers.assert_contains(desk:log_text("error"), case.message)
				helpers.assert_contains(desk:log_text("error"), "next jitter tick could not be armed")
				start(desk)
				local moves = #desk.moves
				desk:fire(2)
				helpers.assert_eq(#desk.moves, moves)
			end)
		end
	end)

	helpers.it("ends the session when a fired tick cannot be released", function()
		Desk.with({}, function(desk)
			start(desk)
			desk.timers[1].refuse = true
			desk:fire(1, true)
			helpers.assert_eq(desk.system.is_awake_active(), false)
			helpers.assert_contains(desk:log_text("error"), "jitter timer cleanup remains pending")
		end)
		Desk.with({}, function(desk)
			start(desk)
			desk:fire(1, true)
			helpers.assert_eq(desk.system.is_awake_active(), true, "a released tick is replaced")
			helpers.assert_eq(desk.timers[1].timer, nil)
		end)
	end)

	helpers.it("logs why the heartbeat key could not be sent and drops its transaction", function()
		for _, case in ipairs({
			{ options = { emit_refused = true }, message = "could not be queued", cancels = 1 },
			{ options = { seal_refused = true }, message = "could not be sealed", cancels = 1 },
			{ options = { begin_raises = true }, message = "no transaction" },
		}) do
			Desk.with(case.options, function(desk)
				helpers.assert_eq(desk.system._emit_activity_keystroke(), false)
				helpers.assert_contains(desk:log_text("error"), case.message)
				helpers.assert_contains(desk:log_text("error"), "shortcuts.actions.system: Keep-awake F18")
				helpers.assert_eq(desk.canceled_transactions, case.cancels)
			end)
		end
		Desk.with({}, function(desk)
			helpers.assert_eq(desk.system._emit_activity_keystroke(), true)
			helpers.assert_eq(desk.canceled_transactions, nil)
			helpers.assert_eq(desk:log_text("error"), "")
		end)
	end)
end)

return true
