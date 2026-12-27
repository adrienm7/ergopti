--- tests/unit/gestures/engine/engine/test_recognizer_lifecycle.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Init, Stop And Scroll-Blocker Ownership
--- DESCRIPTION:
--- What the engine answers when it is mounted and released: a start that cannot
--- commit its event tap says why and keeps nothing, a stop that cannot prove the
--- tap disabled is reported and keeps the handle for the next attempt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

helpers.describe("gestures recognizer: mounting", function()

	helpers.it("refuses a state or actions module that is not a table", function()
		Rig.with({ no_init = true }, function(r)
			eq(r.engine.init(nil, r.actions), false)
			eq(r.logged("error", "M.init(): core_state must be a table — module non-functional."), 1)
			eq(r.engine.init(r.state, "actions"), false)
			eq(r.logged("error", "M.init(): actions_mod must be a table — module non-functional."), 1)
			eq(#r.taps, 0, "no tap is built for a refused start")
			eq(r.engine.init(r.state, r.actions), true, "a refusal leaves the module free")
		end)
	end)

	helpers.it("builds one scroll and gesture tap and says when it is ready", function()
		Rig.with({}, function(r)
			eq(#r.taps, 1)
			eq(table.concat(r.tap.types, ","), "22,29")
			eq(r.tap.starts, 1)
			eq(r.logged("start", "Initializing gestures engine dependencies…"), 1)
			eq(r.logged("success", "Gestures engine dependencies initialized."), 1)
			eq(r.lines[1].module, "gestures.engine")
		end)
	end)

	helpers.it("accepts the same owners twice and refuses any other", function()
		Rig.with({}, function(r)
			eq(r.engine.init(r.state, r.actions), true)
			eq(r.logged("warn", "M.init() called more than once — exact dependencies already active."), 1)
			eq(r.engine.init({ enabled = true, ga = {} }, r.actions), false)
			eq(r.engine.init(r.state, {}), false)
			eq(r.logged("error", "M.init() called with mismatched or incomplete engine ownership."), 2)
			eq(#r.taps, 1)
		end)
	end)

	for label, factory in pairs({
		["raises"] = function() error("tap boom") end,
		["answers nothing"] = function() return nil end,
	}) do
		helpers.it("fails the start when the tap constructor " .. label, function()
			Rig.with({ no_init = true, tap_factory = factory }, function(r)
				eq(r.engine.init(r.state, r.actions), false)
				eq(r.logged("error", "Gesture scroll-blocker construction failed: "), 1)
				eq(r.logged("error", "tap boom"), label == "raises" and 1 or 0)
				eq(r.engine.receives_touches(), false)
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: a tap that cannot start", function()

	local broken = {
		{ "has no start", function(tap) tap.start = false end, "eventtap start is unavailable" },
		{ "has no isEnabled", function(tap) tap.isEnabled = false end, "eventtap isEnabled is unavailable" },
		{ "start answers another value", function(tap)
			function tap:start() self.enabled = true; return "other" end
		end, "did not commit (start=other, enabled=true)." },
		{ "start raises", function(tap)
			function tap:start() error("start boom") end
		end, "start boom" },
		{ "stays disabled", function(tap)
			function tap:start() return self end
		end, ", enabled=false)." },
		{ "cannot say whether it runs", function(tap)
			function tap:isEnabled() error("probe boom") end
		end, "probe boom" },
	}
	for _, case in ipairs(broken) do
		helpers.it("fails the start when the tap " .. case[1], function()
			Rig.with({ no_init = true, shape_tap = case[2], trusted = true }, function(r)
				eq(r.engine.init(r.state, r.actions), false)
				local found = false
				for _, line in ipairs(r.lines) do
					if line.level == "error" and line.text:find("did not commit", 1, true)
						and line.text:find(case[3], 1, true) then found = true end
				end
				helpers.assert_true(found, "the start failure must say: " .. case[3])
				eq(r.logged("success", "initialized"), 0)
				eq(r.tap.stops, 1, "the uncommitted tap is rolled back")
				eq(r.engine.receives_touches(), false)
			end)
		end)
	end

	local function disabled(tap) function tap:start() return self end end

	helpers.it("defers quietly while Accessibility is not granted", function()
		Rig.with({ no_init = true, shape_tap = disabled, trusted = false }, function(r)
			eq(r.engine.init(r.state, r.actions), false)
			eq(r.logged("warn", "Gesture scroll-blocker deferred: Accessibility is not granted yet."), 1)
			eq(r.logged("error", "did not commit"), 0)
		end)
	end)

	for label, shape in pairs({
		["the permission cannot be read"] = disabled,
		["the tap state is not a boolean"] = function(tap)
			disabled(tap)
			function tap:isEnabled() return nil end
		end,
		["start raised"] = function(tap) function tap:start() error("x") end end,
	}) do
		helpers.it("reports an error rather than deferring when " .. label, function()
			local trusted = false
			if label == "the permission cannot be read" then trusted = nil end
			Rig.with({ no_init = true, shape_tap = shape, trusted = trusted }, function(r)
				eq(r.engine.init(r.state, r.actions), false)
				eq(r.logged("error", "did not commit"), 1)
				eq(r.logged("warn", "deferred"), 0)
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: releasing", function()

	helpers.it("stops the tap once and frees the module", function()
		Rig.with({}, function(r)
			local first = r.tap
			eq(r.engine.stop(), true)
			eq(first.stops, 1)
			eq(r.logged("done", "Gestures engine stopped."), 1)
			eq(r.engine.receives_touches(), false)
			eq(r.engine.init(r.state, r.actions), true)
			eq(first.stops, 1, "a settled tap is forgotten")
			eq(#r.taps, 2)
		end)
	end)

	local failures = {
		{ "answers nil", function(tap) function tap:stop() self.enabled = false end end },
		{ "answers false", function(tap) function tap:stop() self.enabled = false; return false end end },
		{ "raises", function(tap) function tap:stop() self.enabled = false; error("stop boom") end end, "stop boom" },
		{ "is absent", function(tap) tap.stop = false end, "eventtap stop is unavailable" },
		{ "leaves the tap enabled", function(tap) function tap:stop() return self end end, "enabled=true)." },
		{ "cannot be probed", function(tap)
			function tap:stop() self.broken = true; return self end
			function tap:isEnabled()
				if self.broken then error("probe boom") end
				return self.enabled
			end
		end, "probe boom" },
		{ "leaves an unknown state", function(tap)
			function tap:stop() self.enabled = nil; return self end
		end, "enabled=nil)." },
	}
	for _, case in ipairs(failures) do
		helpers.it("keeps ownership when the tap stop " .. case[1], function()
			Rig.with({ shape_tap = case[2] }, function(r)
				eq(r.engine.stop(), false)
				eq(r.logged("error", "Gesture scroll-blocker teardown did not settle; exact handle retained"), 1)
				if case[3] then eq(r.logged("error", case[3]), 1) end
				eq(r.logged("done", "stopped"), 0)
				eq(r.engine.receives_touches(), true)
				eq(r.engine.init(r.state, r.actions), false, "ownership is incomplete")
				-- The retained tap swallows nothing once revoked.
				r.frame(1, hand(3))
				eq(r.tap.callback({}), false)
			end)
		end)
	end

	helpers.it("clears a retained tap before building another after a failed start", function()
		local settles = false
		local options = { no_init = true, trusted = true, shape_tap = function(tap)
			if not settles then
				function tap:start() return self end
				function tap:stop()
					self.stops = self.stops + 1
					if settles then return self end
				end
			end
		end }
		Rig.with(options, function(r)
			eq(r.engine.init(r.state, r.actions), false)
			eq(r.logged("error", "Gesture scroll-blocker rollback did not settle"), 1)
			eq(r.engine.init(r.state, r.actions), false)
			eq(r.logged("error", "Prior gesture scroll-blocker cleanup did not settle"), 1)
			eq(#r.taps, 1, "no second tap while the first is not proven disabled")
			settles = true
			local first = r.tap
			eq(r.engine.init(r.state, r.actions), true)
			eq(first.stops, 3)
			eq(#r.taps, 2)
		end)
	end)

end)

helpers.describe("gestures recognizer: public state", function()

	helpers.it("receives touches only while enabled and not suspended", function()
		Rig.with({ no_init = true }, function(r)
			eq(r.engine.receives_touches(), false)
			r.engine.init(r.state, r.actions)
			eq(r.engine.receives_touches(), true)
			r.state.suspended = true
			eq(r.engine.receives_touches(), false)
			r.state.suspended, r.state.enabled = false, false
			eq(r.engine.receives_touches(), false)
			r.state.enabled = 1
			eq(r.engine.receives_touches(), false, "only the boolean true is on")
		end)
	end)

	helpers.it("blocks scrolling from three fingers until they lift or are released", function()
		Rig.with({}, function(r)
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10, hand(2))
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10.015625, hand(3))
			r.lift(10.03125)
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(11, hand(3))
			eq(r.engine.is_blocking_scroll(), true)
			eq(r.engine.unblock_scroll(), true)
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(11.015625, hand(3))
			eq(r.engine.is_blocking_scroll(), true)
			r.frame(11.03125, hand(1))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	for _, field in ipairs({ "enabled", "suspended" }) do
		helpers.it("does not block scrolling when the state says off: " .. field, function()
			Rig.with({}, function(r)
				r.state[field] = field == "suspended"
				r.frame(10, hand(3))
				eq(r.engine.is_blocking_scroll(), false)
			end)
		end)
	end

	helpers.it("releases the scroll block before it runs the lift action", function()
		local blocking
		local rig
		Rig.with({ ga = { tap_3 = "a" }, single = function()
			blocking = rig.engine.is_blocking_scroll()
			return true
		end }, function(r)
			rig = r
			r.frame(10, hand(3))
			r.lift(10.0625)
			eq(blocking, false)
		end)
	end)

end)

helpers.describe("gestures recognizer: dropping, hooking and surviving", function()

	for label, release in pairs({
		cancel_current_gesture = function(r) eq(r.engine.cancel_current_gesture(), true) end,
		emergency_reset = function(r)
			r.engine.emergency_reset()
			eq(r.logged("warn", "emergency_reset() called — forcing gesture state reset and scroll unblock."), 1)
		end,
		stop = function(r)
			r.engine.stop()
			r.engine.init(r.state, r.actions)
		end,
	}) do
		helpers.it(label .. " drops the gesture under way without firing it", function()
			Rig.with({ ga = { tap_3 = "a" } }, function(r)
				r.frame(10, hand(3))
				release(r)
				eq(r.engine.is_blocking_scroll(), false)
				r.lift(10.0625)
				eq(#r.fired, 0)
			end)
		end)
	end

	helpers.it("hands every frame to the any-touch hook, even an empty one", function()
		Rig.with({}, function(r)
			local seen = {}
			r.engine.set_any_touch_hook(function(touches) seen[#seen + 1] = #touches end)
			r.engine.process_frame(nil)
			r.frame(10, hand(2))
			r.lift(10.0625)
			eq(table.concat(seen, ","), "2,0")
			r.engine.set_any_touch_hook(nil)
			r.frame(11, hand(2))
			eq(#seen, 2)
		end)
	end)

	helpers.it("keeps recognizing when the any-touch hook raises", function()
		Rig.with({ ga = { tap_3 = "a" } }, function(r)
			r.engine.set_any_touch_hook(function() error("hook boom") end)
			r.frame(10, hand(3))
			r.lift(10.0625)
			eq(r.actions_fired(), "a")
			eq(r.logged("error", "Callback 'Gesture any-touch hook' raised"), 2)
			r.engine.set_any_touch_hook(nil)
		end)
	end)

	helpers.it("records that the trackpad delivered a contact, not an empty frame", function()
		Rig.with({}, function(r)
			_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = nil
			r.lift(10)
			eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, nil)
			r.frame(11, hand(1))
			eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, true)
		end)
	end)

	helpers.it("survives a commit that raises and takes the next gesture", function()
		local broken = true
		Rig.with({ ga = { tap_3 = "a" }, system_held = function()
			if broken then error("held boom") end
			return false
		end }, function(r)
			r.frame(10, hand(3))
			r.lift(10.0625)
			eq(r.logged("error", "Callback 'Gesture commit' raised"), 1)
			broken = false
			r.frame(11, hand(3))
			r.lift(11.0625)
			eq(r.actions_fired(), "a")
		end)
	end)

end)
