--- tests/unit/platform/input/keyboard_hook/lifecycle/test_stop.lua

--- ==============================================================================
--- MODULE: Giving The Keyboard Back
--- DESCRIPTION:
--- A stop, wanted or forced, must leave no key down on the desktop and no
--- device grabbed, say why it happened, and never close a session that a
--- callback started while the old one was going away.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7"

--- A remap engine whose CapsLock sends Ctrl.
local function caps_as_ctrl(w) return Session.engine(w, { [58] = 29 }) end

--- The same, delivering in acknowledged frames.
local function caps_as_ctrl_in_frames(w) return Session.engine(w, { [58] = 29 }, true) end





-- ================================
-- ================================
-- ======= 1/ A wanted stop =======
-- ================================
-- ================================

helpers.describe("keyboard hook: stopped by its owner", function()

	helpers.it("releases the engine's keys, then the forwarded ones, then closes the devices", function()
		for _, engine in ipairs({ caps_as_ctrl, caps_as_ctrl_in_frames }) do
			Session.run({ keyboards = { LEFT, RIGHT }, pointers = { MOUSE }, start = { onClick = function() end }, engine = engine }, function(w)
				w.type(LEFT, { 58, 1 }, { 30, 1 })
				w.type(RIGHT, { 48, 1 })
				w.happened()
				w.log = {}
				w.hook.stop()
				local trail = {}
				for _, step in ipairs(w.happened()) do if not step:find("^xkb") and not step:find("^engine ack") then trail[#trail + 1] = step end end
				helpers.assert_eq(trail, { "engine release 1", "emit 29:0", "emit 30:0", "emit 48:0",
					"close pointer:" .. MOUSE, "close keyboard:" .. LEFT, "close keyboard:" .. RIGHT })
				helpers.assert_eq({ w.lines("info"), w.lines("error"), w.lines("warn") }, { 1, 0, 0 })
			end)
		end
	end)

	helpers.it("releases many forwarded keys in the order of their codes", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			for _, code in ipairs({ 50, 31, 48, 20, 37, 24, 45, 33 }) do w.type(RIGHT, { code, 1 }) end
			w.happened()
			w.log = {}
			w.hook.stop()
			local released = {}
			for _, step in ipairs(w.happened()) do released[#released + 1] = tonumber(step:match("^emit (%d+):0$")) end
			helpers.assert_eq(released, { 20, 24, 31, 33, 37, 45, 48, 50 })
		end)
	end)

	helpers.it("says it was deliberate, and answers a copy", function()
		Session.run({}, function(w)
			w.hook.stop()
			helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering() }, { false, false })
			local stop = w.hook.last_stop()
			helpers.assert_eq({ stop.deliberate, stop.reason, type(stop.detail) }, { true, "owner_stop", "string" })
			stop.reason = "changed by a caller"
			helpers.assert_eq(w.hook.last_stop().reason, "owner_stop")
			w.log = {}
			w.hook.stop()
			helpers.assert_eq({ w.happened()[1], w.lines("info") }, { "close keyboard:" .. LEFT, 0 }, "a second stop does nothing")
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(w.hook.last_stop(), nil, "a new session has not stopped")
		end)
	end)

	helpers.it("forgets what was held, so the next session starts clean", function()
		Session.run({ engine = caps_as_ctrl, start = { onConsume = function(detail) return detail.code == 46 end } }, function(w)
			w.type(LEFT, { 30, 1 }, { 58, 1 }, { 46, 1 })
			w.hook.stop()
			helpers.assert_eq(w.hook.held_forwarded_keys(), {}, "nothing is down on the desktop")
			w.start_options.onConsume = nil
			w.engine.sent = {}
			helpers.assert_eq(w.hook.start(w.start_options), true)
			w.happened()
			w.type(LEFT, { 58, 1 }, { 58, 0 }, { 46, 1 }, { 30, 1 })
			local emitted = {}
			for _, step in ipairs(w.happened()) do if step:find("^emit") then emitted[#emitted + 1] = step end end
			helpers.assert_eq(emitted, { "emit 29:1", "emit 29:0", "emit 46:1", "emit 30:1" }, "every key works again")
		end)
	end)

	helpers.it("gives a pinned device up with the session", function()
		Session.run({ start = { device = LEFT, pinned = true } }, function(w)
			w.hook.stop()
			w.start_options.device, w.start_options.pinned = nil, nil
			helpers.assert_eq(w.hook.start(w.start_options), true)
			w.keyboards = { RIGHT }
			w.check()
			helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), true, "the next session follows the finder")
		end)
	end)

end)





-- ============================================
-- ============================================
-- ======= 2/ A stop that cannot finish =======
-- ============================================
-- ============================================

helpers.describe("keyboard hook: a stop whose output is refused", function()

	helpers.it("closes every device all the same and names the failure", function()
		for _, case in ipairs({
			{ {}, { 30, 1 }, function(w) w.refused.emit["30:0"] = true end, "a forwarded key refuses its release" },
			{ { engine = caps_as_ctrl }, { 58, 1 }, function(w) w.refused.emit["29:0"] = true end, "an engine key does" },
			{ { engine = caps_as_ctrl_in_frames }, { 58, 1 }, function(w) w.on.ack_retirement = function() return false end end,
				"the engine does not settle" },
		}) do
			Session.run(case[1], function(w)
				w.type(LEFT, case[2])
				case[3](w)
				w.hook.stop()
				helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open("keyboard:" .. LEFT) }, { false, false }, case[4])
				local stop = w.hook.last_stop()
				helpers.assert_eq({ stop.deliberate, stop.reason }, { false, "emergency_stop" }, case[4])
				helpers.assert_true(w.lines("error") >= 1 and w.lines("info") == 0, case[4])
			end)
		end
	end)

end)

helpers.describe("keyboard hook: an emergency stop", function()

	helpers.it("releases what it can, then closes everything, and says why", function()
		for _, engine in ipairs({ caps_as_ctrl, caps_as_ctrl_in_frames }) do
			Session.run({ pointers = { MOUSE }, start = { onClick = function() end }, engine = engine }, function(w)
				w.type(LEFT, { 58, 1 }, { 30, 1 })
				w.happened()
				w.hook.emergency_stop("the output died")
				local trail = w.happened()
				helpers.assert_eq({ trail[1], trail[#trail - 1], trail[#trail] },
					{ "engine release 1", "close pointer:" .. MOUSE, "close keyboard:" .. LEFT })
				helpers.assert_contains(table.concat(trail, "|"), "emit 30:0")
				helpers.assert_eq(w.hook.last_stop(), { deliberate = false, reason = "emergency_stop", detail = "the output died" })
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering(), w.lines("error") }, { false, false, 1 })
			end)
		end
	end)

	helpers.it("names a cause even without one, and never raises", function()
		Session.run({ engine = caps_as_ctrl }, function(w)
			w.type(LEFT, { 30, 1 })
			w.on.release_all = function() error("controlled engine failure", 0) end
			w.hook.emergency_stop()
			helpers.assert_true(#w.hook.last_stop().detail > 0)
			helpers.assert_eq(w.reader.is_open("keyboard:" .. LEFT), false)
		end)
	end)

	helpers.it("retires the whole output instead of single keys once it owes one", function()
		Session.run({}, function(w)
			w.type(LEFT, { 30, 1 })
			w.happened()
			w.on.has_debt = function() return true end
			w.hook.emergency_stop("debt")
			helpers.assert_eq(w.happened(), { "retire output", "close keyboard:" .. LEFT }, "a key-up could not be trusted")
		end)
	end)

	helpers.it("retires the output when a release is refused half-way", function()
		Session.run({}, function(w)
			w.type(LEFT, { 30, 1 })
			w.happened()
			w.refused.emit["30:0"] = true
			w.hook.emergency_stop("refused")
			helpers.assert_eq(w.happened(), { "retire output", "close keyboard:" .. LEFT })
		end)
	end)

	helpers.it("unlocks the CapsLock of a CapsWord session and tells it", function()
		for _, stop in ipairs({ "stop", "emergency_stop" }) do
			Session.run({}, function(w)
				local sent, told = 0, {}
				w.hook.lock_caps_for_word(function() sent = sent + 1; return true end, function(reason) told[#told + 1] = type(reason) end)
				w.hook[stop]()
				helpers.assert_eq({ sent, told, w.hook.caps_word_lock_held() }, { 2, { "string" }, false }, stop)
			end)
		end
	end)

end)





-- ==============================================
-- ==============================================
-- ======= 3/ A session started meanwhile =======
-- ==============================================
-- ==============================================

-- Where a callback can end the old session and start another one while the old
-- one is still going away.
local MOMENTS = {
	["the CapsWord session is told"] = function(w, replace)
		w.hook.lock_caps_for_word(function() return true end, replace)
	end,
	["the engine releases its keys"] = function(w, replace)
		w.on.release_all = function(release, engine) replace(); return release(engine) end
	end,
	["a forwarded key is released"] = function(w, replace)
		w.type(LEFT, { 30, 1 })
		w.on.emit = function() replace(); return true end
	end,
	["the mouse is reset"] = function(w, replace) w.start_options.onPointerEvent = replace end,
	["a device is closed"] = function(w, replace)
		w.on.close = function(close, slot) close(slot); replace() end
	end,
}

helpers.describe("keyboard hook: a session started while another one stops", function()

	helpers.it("is left alone by the rest of the old stop", function()
		for _, stop in ipairs({ "stop", "emergency_stop" }) do
			for moment, arrange in pairs(MOMENTS) do
				Session.run({ idle = true, pointers = { MOUSE }, engine = caps_as_ctrl }, function(w)
					local label, replaced = stop .. " while " .. moment, false
					local function replace()
						if replaced then return end
						replaced = true
						w.hook.stop()
						w.on = {}
						helpers.assert_eq(w.hook.start(w.start_options), true, label .. ": the new session starts")
					end
					if moment == "the mouse is reset" then arrange(w, replace) end
					helpers.assert_eq(w.hook.start(w.start_options), true)
					if moment ~= "the mouse is reset" then arrange(w, replace) end
					helpers.assert_eq(w.hook[stop]("old session"), false, label .. ": the old stop gives way")
					helpers.assert_eq(replaced, true, label)
					helpers.assert_eq({ w.hook.isRunning(), w.reader.is_grabbed("keyboard:" .. LEFT) }, { true, true }, label)
					helpers.assert_eq(w.hook.last_stop(), nil, label)
					w.happened()
					w.type(LEFT, { 48, 1 })
					helpers.assert_eq(w.hook.held_forwarded_keys(), { 48 }, label .. ": and types")
				end)
			end
		end
	end)

end)

helpers.describe("keyboard hook: a session started as an emergency gives the output up", function()

	helpers.it("keeps its keyboard and its output", function()
		local cases = {
			["a release is refused"] = function(w, replace) w.on.emit = function() replace(); return false end end,
			["the output that owes a key is retired"] = function(w, replace)
				w.on.has_debt = function() return true end
				w.on.retire_output = function() replace(); return true end
			end,
		}
		for label, arrange in pairs(cases) do
			Session.run({}, function(w)
				w.type(LEFT, { 30, 1 })
				w.happened()
				arrange(w, function()
					w.on = {}
					w.hook.stop()
					helpers.assert_eq(w.hook.start(w.start_options), true, label)
				end)
				helpers.assert_eq({ w.hook.emergency_stop("old session"), w.hook.isRunning() }, { false, true }, label)
				for _, step in ipairs(w.happened()) do helpers.assert_true(step ~= "retire output", label) end
			end)
		end
	end)

end)
