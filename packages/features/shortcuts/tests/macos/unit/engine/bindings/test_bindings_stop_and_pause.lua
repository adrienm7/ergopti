--- tests/unit/shortcuts/engine/bindings/test_bindings_stop_and_pause.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Stop and Pause
--- DESCRIPTION:
--- A stop or a pause releases everything once, says what did not settle, and
--- answers for what is still owed until a retry clears it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"

--- Runs a scenario over a started layer holding the wrap tap.
local function started(options, scenario)
	Desk.with_bindings(options, function(bindings, desk)
		helpers.assert_eq(bindings.enable(WRAP), true)
		helpers.assert_eq(bindings.start(), true)
		Desk.forget(desk)
		scenario(bindings, desk)
	end)
end

helpers.describe("bindings stop", function()
	helpers.it("stops every child, the keep-awake and the hotkey, once", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("stop") .. ",awake.stop_awake," .. RELEASE)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(bindings.has_pause_debt(), false)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), "", "nothing is left to stop")
			helpers.assert_eq(#desk.errors, 0)
		end)
	end)

	helpers.it("still stops the children of a layer never started but left open", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("stop"), "no keep-awake was ever armed")
		end)
	end)

	helpers.it("has nothing to do over parked children and no hotkey", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.stop()
			Desk.forget(desk)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("releases a hotkey held by a layer that was never started", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.stop()
			bindings.enable(WRAP)
			Desk.forget(desk)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("stop") .. "," .. RELEASE)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
		end)
	end)

	for _, answer in ipairs({ false, "nil", "raise" }) do
		helpers.it("keeps the keep-awake teardown owed when it answers " .. tostring(answer), function()
			started(nil, function(bindings, desk)
				desk.answers["awake.stop_awake"] = answer
				helpers.assert_eq(bindings.stop(), false)
				helpers.assert_true(Desk.logged(desk.errors, "Keep-awake teardown did not settle"))
				helpers.assert_true(Desk.logged(desk.errors, "stop is incomplete"))
				desk.answers["awake.stop_awake"] = nil
				Desk.forget(desk)
				helpers.assert_eq(bindings.stop(), true)
				helpers.assert_true(Desk.take(desk):find("awake.stop_awake", 1, true) ~= nil)
				helpers.assert_eq(#desk.errors, 0)
				Desk.forget(desk)
				helpers.assert_eq(bindings.stop(), true)
				helpers.assert_eq(Desk.take(desk), "", "the teardown is paid")
			end)
		end)
	end

end)

helpers.describe("bindings stop: what stays owed", function()
	helpers.it("retries a keep-awake teardown even once no hotkey or child is owed", function()
		started(nil, function(bindings, desk)
			desk.answers["awake.stop_awake"] = false
			bindings.stop()
			Desk.forget(desk)
			helpers.assert_eq(bindings.stop(), false)
			helpers.assert_true(Desk.take(desk):find("awake.stop_awake", 1, true) ~= nil)
		end)
	end)

	helpers.it("fails when a child does not stop, and owes it until it does", function()
		started(nil, function(bindings, desk)
			desk.answers["pixel.stop"] = false
			helpers.assert_eq(bindings.stop(), false)
			helpers.assert_true(Desk.logged(desk.errors, "Shortcut child 'pixel' stop did not settle"))
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("cannot settle while a factory is still running", function()
		Desk.with_bindings(nil, function(bindings, desk)
			local answer, owed
			desk.hooks[WRAP .. ".factory"] = function()
				owed = bindings.has_pause_debt()
				answer = bindings.stop()
			end
			helpers.assert_eq(bindings.enable(WRAP), false)
			helpers.assert_eq(owed, true, "a running acquisition is owed")
			helpers.assert_eq(answer, false)
		end)
	end)
end)

helpers.describe("bindings pause", function()
	helpers.it("parks every child, the keep-awake and the hotkey", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("pause") .. ",awake.pause_awake," .. RELEASE)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("stops a keep-awake that cannot pause", function()
		started({ without = { "system.pause_awake" } }, function(bindings, desk)
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_true(Desk.take(desk):find("awake.stop_awake", 1, true) ~= nil)
		end)
	end)

	for _, answer in ipairs({ false, "raise" }) do
		helpers.it("says when the keep-awake pause answers " .. tostring(answer), function()
			started(nil, function(bindings, desk)
				desk.answers["awake.pause_awake"] = answer
				helpers.assert_eq(bindings.pause(), false)
				helpers.assert_true(Desk.logged(desk.errors, "Keep-awake pause did not settle"))
				helpers.assert_eq(bindings.is_bound(WRAP), false, "the hotkey is released all the same")
			end)
		end)
	end

	helpers.it("fails on a refusing child or a kept hotkey", function()
		started(nil, function(bindings, desk)
			desk.answers["text.pause"] = "raise"
			helpers.assert_eq(bindings.pause(), false)
			helpers.assert_true(Desk.logged(desk.errors, "RAISED:text.pause"))
		end)
		started(nil, function(bindings, desk)
			desk.answers[RELEASE] = false
			helpers.assert_eq(bindings.pause(), false)
		end)
	end)

end)

helpers.describe("bindings pause: what a resume will restore", function()
	helpers.it("remembers the layer was on through a second pause", function()
		started(nil, function(bindings, desk)
			bindings.pause()
			bindings.pause()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), true)
			helpers.assert_true(Desk.take(desk):find("awake.resume_awake", 1, true) ~= nil)
		end)
	end)

	helpers.it("does not turn on at resume a layer that was off", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.pause()
			Desk.forget(desk)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(Desk.take(desk), Desk.edges("pause"), "the children are only fenced")
			helpers.assert_eq(bindings.is_bound(WRAP), false)
		end)
	end)

	helpers.it("forgets that the layer was on once it is stopped", function()
		started(nil, function(bindings)
			bindings.pause()
			bindings.stop()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	helpers.it("forgets the pause once a later start went through", function()
		started(nil, function(bindings)
			bindings.pause()
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.start(), true)
			bindings.stop()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	helpers.it("forgets the pause snapshot when an already-on layer is started again", function()
		started(nil, function(bindings)
			bindings.pause()
			bindings.release_pause_admission()
			bindings.resume_hotkeys_after_pause()
			bindings.start()
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)
end)

return true
