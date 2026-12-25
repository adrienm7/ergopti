--- tests/unit/platform/input/keyboard_hook/lifecycle/test_start_options.lua

--- ==============================================================================
--- MODULE: What A Capture Starts With
--- DESCRIPTION:
--- The devices a start opens, in which order it works, and that each callback
--- belongs to the session that brought it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7"
local WHEEL_NOTCH = { type = 2, code = 8, value = 1, timestamp_us = 1 }
local CLICK = { type = 1, code = 0x110, value = 1, timestamp_us = 2 }





-- ==========================
-- ==========================
-- ======= 1/ Devices =======
-- ==========================
-- ==========================

helpers.describe("keyboard hook: the devices a start opens", function()

	helpers.it("clears the layout state, then takes each keyboard, then reads its lights", function()
		Session.run({ idle = true, keyboards = { LEFT, RIGHT } }, function(w)
			w.leds[LEFT] = { [1] = true }
			w.leds[RIGHT] = { [0] = true }
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(w.happened(), { "xkb reset",
				"open keyboard:" .. LEFT, "grab keyboard:" .. LEFT, "open keyboard:" .. RIGHT, "grab keyboard:" .. RIGHT,
				"xkb 58:1", "xkb 58:0" }, "the first keyboard's locked CapsLock is taken over")
			helpers.assert_eq({ w.lines("success"), w.lines("error"), w.lines("warn") }, { 1, 0, 0 })
			helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering(), w.hook.last_stop() }, { true, false, nil })
		end)
	end)

	helpers.it("opens nothing again when it already runs", function()
		Session.run({}, function(w)
			helpers.assert_eq(w.hook.start(w.start_options), nil, "a second start changes nothing")
			helpers.assert_eq({ w.happened(), w.lines("debug"), w.hook.isRunning() }, { {}, 1, true })
		end)
	end)

	helpers.it("opens the one device the user names, else every keyboard", function()
		for _, case in ipairs({
			{ RIGHT, RIGHT, LEFT, "a named device" },
			{ "", LEFT, RIGHT, "an empty name" },
			{ 4, LEFT, RIGHT, "a value that is no path" },
		}) do
			Session.run({ start = { device = case[1] } }, function(w)
				helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. case[2]), true, case[4])
				helpers.assert_eq(w.reader.is_open("keyboard:" .. case[3]), false, case[4])
			end)
		end
	end)

	helpers.it("opens the mice only for someone who listens, and never grabs them", function()
		local listen = function() return true end
		for _, case in ipairs({
			{ {}, {}, false, "nobody listens" },
			{ {}, { onClick = listen }, true, "clicks" },
			{ {}, { onPointerEvent = listen }, true, "every pointer event" },
			{ {}, { onEmitRelative = listen }, true, "a layer that may bind the wheel" },
			{ { observe = true }, { onEmitRelative = listen }, false, "a layer without the grab binds nothing" },
			{ {}, { onClick = 3 }, false, "a value that is no callback" },
			{ {}, { onClick = listen, device = LEFT }, true, "clicks beside a named keyboard" },
			{ {}, { device = LEFT }, false, "a named keyboard alone" },
		}) do
			case[1].pointers, case[1].start = { MOUSE }, case[2]
			Session.run(case[1], function(w)
				helpers.assert_eq(w.reader.is_open("pointer:" .. MOUSE), case[3], case[4])
				helpers.assert_eq(w.reader.is_grabbed("pointer:" .. MOUSE), false)
			end)
		end
	end)

	helpers.it("runs without options, as an observer nobody hears", function()
		for _, options in ipairs({ "none", 3 }) do
			Session.run({ idle = true }, function(w)
				helpers.assert_eq(w.hook.start(options ~= "none" and options or nil), true)
				helpers.assert_eq({ w.hook.get_mode(), w.reader.is_grabbed("keyboard:" .. LEFT) }, { "observe", false })
				w.type(LEFT, { 30, 1 }, { 30, 0 })
				helpers.assert_eq(w.hook.isRunning(), true)
			end)
		end
	end)

	helpers.it("publishes the layout family it was given, and keeps the last without one", function()
		Session.run({ start = { layout = "azerty" } }, function(w)
			helpers.assert_eq(w.hook.get_layout(), "azerty")
			w.hook.stop()
			w.start_options.layout = nil
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(w.hook.get_layout(), "azerty")
		end)
	end)

end)





-- ============================
-- ============================
-- ======= 2/ Callbacks =======
-- ============================
-- ============================

--- Feeds one of everything a callback can hear: a letter, a control key, a
--- queue overflow, a wheel notch and a click.
--- @param w table
local function feed_everything(w)
	w.type(LEFT, { 30, 1 }, { 30, 0 }, { 14, 1 }, { 14, 0 }, { 100, 1 }, { 100, 0 })
	w.queues[MOUSE] = { WHEEL_NOTCH, CLICK }
	w.hook.pump()
	w.queues[LEFT] = { { type = 0, code = 3, value = 0, timestamp_us = 9e6 } }
	w.hook.pump()
end

local CALLBACKS = { "onChar", "onKey", "onPhysical", "onHold", "onClick", "onPointerEvent", "onConsume",
	"onHeldModifierKey", "onDesync" }

helpers.describe("keyboard hook: the callbacks of a session", function()

	helpers.it("calls each callback it was given, and only in the session that gave it", function()
		for _, name in ipairs(CALLBACKS) do
			Session.run({ pointers = { MOUSE }, start = { onClick = function() end } }, function(w)
				local heard = 0
				w.hook.stop()
				local given = {}
				for option, value in pairs(w.start_options) do given[option] = value end
				given[name] = function() heard = heard + 1 end
				helpers.assert_eq(w.hook.start(given), true)
				feed_everything(w)
				helpers.assert_true(heard > 0, name .. " must hear its session")
				w.hook.stop()
				heard = 0
				w.start_options[name] = nil
				helpers.assert_eq(w.hook.start(w.start_options), true)
				feed_everything(w)
				helpers.assert_eq(heard, 0, name .. " must not hear the next session")
			end)
		end
	end)

	helpers.it("ignores a value that is no callback", function()
		for _, name in ipairs(CALLBACKS) do
			Session.run({ start = { [name] = "not a function" } }, function(w)
				feed_everything(w)
				helpers.assert_eq({ w.hook.isRunning(), w.lines("error") }, { true, 0 }, name .. " must not be called")
			end)
		end
	end)

	helpers.it("reports holds under the policy of the session, and without one", function()
		local plan = {}
		for _, case in ipairs({
			{ nil, 1, "no policy: every hold counts" },
			{ function() return plan end, 1, "a policy that keeps its answer" },
			{ function() return nil end, 0, "a policy that refuses" },
			{ function() return {} end, 0, "a policy that changed during the hold" },
		}) do
			local holds = 0
			Session.run({ start = { onHoldAdmission = case[1], onHold = function() holds = holds + 1 end } }, function(w)
				w.type(LEFT, { 30, 1 }, { 30, 0 })
				helpers.assert_eq(holds, case[2], case[3])
			end)
		end
	end)

	helpers.it("starts the device check over with each session", function()
		Session.run({}, function(w)
			w.hook.check_device()
			w.hook.stop()
			helpers.assert_eq(w.hook.start(w.start_options), true)
			w.happened()
			w.keyboards = { RIGHT }
			for _ = 1, w.hook.DEVICE_CHECK_TICKS - 1 do w.hook.check_device() end
			helpers.assert_eq(w.happened(), {}, "a full round has not passed")
			w.hook.check_device()
			helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), true)
		end)
	end)

end)

helpers.describe("keyboard hook: a device that names nothing", function()

	helpers.it("pins nothing", function()
		Session.run({ start = { device = "", pinned = true } }, function(w)
			w.keyboards = { "/dev/input/event2" }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.reader.is_open("keyboard:/dev/input/event2"), true)
		end)
	end)

end)

helpers.describe("keyboard hook: the line of its start", function()

	helpers.it("names the layout family of the metrics", function()
		for _, layout in ipairs({ "azerty", false }) do
			Session.run({ idle = true, start = { layout = layout or nil } }, function(w)
				w.hook.start(w.start_options)
				local line
				for _, text in ipairs(w.said) do line = text:match("^Keyboard hook started.*") or line end
				helpers.assert_eq(line, "Keyboard hook started (keyboards=1 pointers=0 input_family=" .. (layout or "qwerty") .. " intercept=true).")
			end)
		end
	end)

end)
