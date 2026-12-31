--- tests/unit/platform/input/keyboard_hook/lifecycle/test_engine_install.lua

--- ==============================================================================
--- MODULE: Installing And Removing The Remap Engine
--- DESCRIPTION:
--- The tap-hold engine can change while keys are down: a preference, a pause,
--- a keyboard that leaves. What the old one held must come up once, and a key
--- it took must never reach the desktop as the key it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"
local CAPS, CTRL, ESCAPE = 58, 29, 1

local function caps_as(target, frames)
	return function(w) return Session.engine(w, { [CAPS] = target }, frames) end
end

--- What was sent to the desktop since the last look.
local function emitted(w)
	local sent = {}
	for _, step in ipairs(w.happened()) do if step:find("^emit") then sent[#sent + 1] = step:sub(6) end end
	return sent
end





-- =========================================
-- =========================================
-- ======= 1/ A swap under held keys =======
-- =========================================
-- =========================================

helpers.describe("keyboard hook: another engine under held keys", function()

	helpers.it("lifts what the old engine holds and swallows the rest of that press", function()
		for _, frames in ipairs({ false, true }) do
			for _, successor in ipairs({ "another", "none" }) do
				Session.run({ engine = caps_as(CTRL, frames) }, function(w)
					w.type(LEFT, { CAPS, 1 })
					w.happened()
					local after = successor == "another" and caps_as(ESCAPE, frames)(w) or nil
					helpers.assert_eq(w.hook.set_remapper(after), true)
					helpers.assert_eq(emitted(w), { "29:0" })
					w.type(LEFT, { CAPS, 2 }, { CAPS, 0 })
					helpers.assert_eq(emitted(w), {}, "no engine knows this press any more")
					w.type(LEFT, { CAPS, 1 }, { CAPS, 0 })
					helpers.assert_eq(emitted(w), after and { "1:1", "1:0" } or { "58:1", "58:0" }, "the next press is new")
				end)
			end
		end
	end)

	helpers.it("lets a key that was already typing end as itself", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.type(LEFT, { CAPS, 1 })
			w.happened()
			helpers.assert_eq(w.hook.set_remapper(caps_as(CTRL)(w)), true)
			w.type(LEFT, { CAPS, 2 }, { CAPS, 0 })
			helpers.assert_eq(emitted(w), { "58:2", "58:0" }, "the desktop saw this CapsLock go down")
			w.type(LEFT, { CAPS, 1 }, { CAPS, 0 })
			helpers.assert_eq(emitted(w), { "29:1", "29:0" })
		end)
	end)

end)

helpers.describe("keyboard hook: how an engine is installed", function()

	helpers.it("keeps the old engine when it cannot let go, and refuses one that cannot start", function()
		for _, case in ipairs({
			{ "ack_retirement", { "29:1", "29:0" }, "the old engine does not settle" },
			{ "activate", { "29:1", "29:0" }, "the new engine does not start" },
		}) do
			Session.run({ engine = caps_as(CTRL, true) }, function(w)
				local after = caps_as(ESCAPE, true)(w)
				w.on[case[1]] = function() return false end
				helpers.assert_eq(w.hook.set_remapper(after), false, case[3])
				w.on = {}
				w.happened()
				w.type(LEFT, { CAPS, 1 }, { CAPS, 0 })
				helpers.assert_eq(emitted(w), case[2], case[3])
			end)
		end
	end)

	helpers.it("accepts an engine that needs no activation", function()
		Session.run({}, function(w)
			local plain = caps_as(CTRL)(w)
			plain.activate = nil
			helpers.assert_eq(w.hook.set_remapper(plain), true)
			w.type(LEFT, { CAPS, 1 })
			helpers.assert_eq(emitted(w), { "29:1" })
		end)
	end)

	helpers.it("runs a tap through the callback installed with the engine, and only that one", function()
		Session.run({}, function(w)
			local ran = {}
			local function tapping()
				local engine = caps_as(CTRL)(w)
				engine.process = function(_, code, value)
					if code ~= CAPS then return nil end
					return {}, value == 0 and "open_menu" or nil, "binding"
				end
				return engine
			end
			helpers.assert_eq(w.hook.set_remapper(tapping(), function(action, binding) ran[#ran + 1] = action .. "/" .. binding end), true)
			w.type(LEFT, { CAPS, 1 }, { CAPS, 0 })
			helpers.assert_eq(ran, { "open_menu/binding" })
			for _, callback in ipairs({ false, "open_menu" }) do
				helpers.assert_eq(w.hook.set_remapper(tapping(), callback or nil), true)
				w.type(LEFT, { CAPS, 1 }, { CAPS, 0 })
				helpers.assert_eq({ #ran, w.hook.isRunning() }, { 1, true })
			end
		end)
	end)

	helpers.it("lifts the engine's keys as it is switched off and says whether it could", function()
		for _, accepted in ipairs({ true, false }) do
			Session.run({ engine = caps_as(CTRL, true) }, function(w)
				w.type(LEFT, { CAPS, 1 })
				w.happened()
				if not accepted then w.on.ack_retirement = function() return false end end
				helpers.assert_eq(w.hook.set_remapper(nil), accepted)
				helpers.assert_eq(emitted(w), { "29:0" })
			end)
		end
		Session.run({}, function(w) helpers.assert_eq(w.hook.set_remapper(nil), true, "no engine holds nothing") end)
	end)

end)





-- =========================================
-- =========================================
-- ======= 2/ A keyboard that leaves =======
-- =========================================
-- =========================================

helpers.describe("keyboard hook: a keyboard leaves under the engine", function()

	helpers.it("restarts the engine only when it holds a key of that keyboard", function()
		for _, case in ipairs({
			{ LEFT, true, "its CapsLock is down" },
			{ RIGHT, false, "the other keyboard's CapsLock is down" },
		}) do
			for _, frames in ipairs({ false, true }) do
				Session.run({ keyboards = { LEFT, RIGHT }, engine = caps_as(CTRL, frames) }, function(w)
					w.type(case[1], { CAPS, 1 })
					w.happened()
					w.keyboards = { RIGHT }
					helpers.assert_eq(w.check(), true, case[3])
					local trail = table.concat(w.happened(), "|")
					helpers.assert_eq(trail:find("engine activate", 1, true) ~= nil, case[2], case[3])
					helpers.assert_eq(w.hook.held_modifiers(), { ctrl = not case[2] or nil }, case[3])
					w.type(RIGHT, { CAPS, 1 }, { CAPS, 0 })
					helpers.assert_eq(w.hook.held_modifiers(), {}, case[3])
					helpers.assert_eq(w.hook.isRunning(), true)
				end)
			end
		end
	end)

	helpers.it("swallows the rest of a press the other keyboard shared in the old engine", function()
		Session.run({ keyboards = { LEFT, RIGHT }, engine = caps_as(CTRL, true) }, function(w)
			w.type(LEFT, { CAPS, 1 })
			w.type(RIGHT, { CAPS, 1 })
			w.keyboards = { RIGHT }
			helpers.assert_eq(w.check(), true)
			w.happened()
			w.type(RIGHT, { CAPS, 2 }, { CAPS, 0 })
			helpers.assert_eq(emitted(w), {}, "the restarted engine never saw this press")
			w.type(RIGHT, { CAPS, 1 }, { CAPS, 0 })
			helpers.assert_eq(emitted(w), { "29:1", "29:0" })
		end)
	end)

	helpers.it("ends the capture when the engine cannot be restarted", function()
		for _, case in ipairs({
			{ "ack_retirement", function() return false end, "it does not settle" },
			{ "activate", function() return false end, "it does not start" },
			{ "capture_input_owner", function() return nil end, "it gives no input right" },
			{ "input_owner_current", function() return false end, "its input right is not current" },
		}) do
			Session.run({ keyboards = { LEFT, RIGHT }, engine = caps_as(CTRL, true) }, function(w)
				w.type(LEFT, { CAPS, 1 })
				w.on[case[1]] = case[2]
				w.keyboards = { RIGHT }
				helpers.assert_eq(w.check(), false, case[3])
				helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open("keyboard:" .. RIGHT) }, { false, false }, case[3])
			end)
		end
	end)

	helpers.it("ends the capture when the engine is replaced while it restarts", function()
		for _, moment in ipairs({ "release_all", "activate", "capture_input_owner" }) do
			Session.run({ keyboards = { LEFT, RIGHT }, engine = caps_as(CTRL, true) }, function(w)
				w.type(LEFT, { CAPS, 1 })
				w.on[moment] = function(modelled, ...)
					w.on[moment] = nil
					local answer = modelled(...)
					w.hook.set_remapper(nil)
					return answer
				end
				w.keyboards = { RIGHT }
				helpers.assert_eq(w.check(), false, moment)
				helpers.assert_eq(w.hook.isRunning(), false, moment)
			end)
		end
	end)

end)
