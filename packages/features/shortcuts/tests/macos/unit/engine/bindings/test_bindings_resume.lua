--- tests/unit/shortcuts/engine/bindings/test_bindings_resume.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Resume and Rebind
--- DESCRIPTION:
--- A resume gives back exactly what the pause took, or parks everything again
--- and says why. A layout rebind exchanges the hotkeys and nothing else. What
--- is still owed is answered until it is paid.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"
local FACTORY = WRAP .. ".factory"

--- Runs a scenario over a started layer holding the wrap tap.
local function started(options, scenario)
	Desk.with_bindings(options, function(bindings, desk)
		helpers.assert_eq(bindings.enable(WRAP), true)
		helpers.assert_eq(bindings.start(), true)
		Desk.forget(desk)
		scenario(bindings, desk)
	end)
end

--- The same layer, then paused.
local function paused(options, scenario)
	started(options, function(bindings, desk)
		helpers.assert_eq(bindings.pause(), true)
		Desk.forget(desk)
		scenario(bindings, desk)
	end)
end

helpers.describe("bindings resume", function()
	helpers.it("reopens the children, the hotkey and the keep-awake, in that order", function()
		paused(nil, function(bindings, desk)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("resume") .. "," .. FACTORY .. ",awake.resume_awake")
			helpers.assert_eq(desk.handles[1].args[2](), true)
			helpers.assert_eq(bindings.has_pause_debt(), false)
			Desk.forget(desk)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), "", "a second resume touches nothing")
		end)
	end)

	helpers.it("starts a layer that was off only when asked to activate it", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.pause()
			helpers.assert_eq(bindings.resume_after_pause(false), true)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(bindings.resume_after_pause(true), true)
			helpers.assert_eq(bindings.is_started(), true)
			helpers.assert_eq(desk.state.text.paused, false)
		end)
	end)

	helpers.it("answers for a layer already on, without touching it", function()
		started(nil, function(bindings, desk)
			desk.answers[RELEASE] = false
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), "")
			helpers.assert_eq(bindings.is_started(), true)
		end)
	end)

	helpers.it("fails a cleanup-only resume that cannot park a child or a hotkey", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.pause()
			desk.answers["apps.pause"] = false
			helpers.assert_eq(bindings.resume_after_pause(), false)
			helpers.assert_true(Desk.logged(desk.errors, "cleanup-only resume fence"))
		end)
		started(nil, function(bindings, desk)
			desk.answers[RELEASE] = false
			bindings.pause()
			helpers.assert_eq(bindings.stop(), false)
			helpers.assert_eq(bindings.resume_after_pause(), false)
		end)
	end)

	helpers.it("fails and keeps the pause snapshot when the children cannot reopen", function()
		paused(nil, function(bindings, desk)
			desk.answers["text.resume"] = false
			helpers.assert_eq(bindings.resume_after_pause(), false)
			helpers.assert_eq(Desk.take(desk):find("awake", 1, true), nil)
			desk.answers["text.resume"] = nil
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), true)
		end)
	end)

	helpers.it("resumes a layer whose keep-awake cannot resume, and forgets the snapshot", function()
		paused({ without = { "system.resume_awake" } }, function(bindings)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.has_pause_debt(), true, "only the released hotkeys are owed")
		end)
	end)
end)

helpers.describe("bindings resume: a keep-awake that refuses", function()
	for _, answer in ipairs({ false, "nil", "raise" }) do
		helpers.it("parks everything again when it answers " .. tostring(answer), function()
			paused(nil, function(bindings, desk)
				desk.answers["awake.resume_awake"] = answer
				helpers.assert_eq(bindings.resume_after_pause(), false)
				helpers.assert_true(Desk.logged(desk.errors, "Keep-awake resume did not commit"))
				helpers.assert_eq(#desk.errors, 1, "the rollback itself settled")
				helpers.assert_eq(Desk.take(desk), Desk.edges("resume") .. "," .. FACTORY
					.. ",awake.resume_awake,awake.pause_awake," .. Desk.edges("pause", true) .. "," .. RELEASE)
				helpers.assert_eq(bindings.is_started(), false)
				helpers.assert_eq(bindings.is_bound(WRAP), false)
				helpers.assert_eq(desk.handles[1].args[2](), false)
				desk.answers["awake.resume_awake"] = nil
				helpers.assert_eq(bindings.resume_after_pause(), true, "the snapshot is kept for a retry")
				helpers.assert_eq(bindings.is_started(), true)
			end)
		end)
	end

	helpers.it("rolls the keep-awake back with stop when it cannot pause", function()
		paused({ without = { "system.pause_awake" } }, function(bindings, desk)
			desk.answers["awake.resume_awake"] = false
			helpers.assert_eq(bindings.resume_after_pause(), false)
			helpers.assert_true(Desk.take(desk):find("awake.resume_awake,awake.stop_awake", 1, true) ~= nil)
		end)
	end)

	for _, answer in ipairs({ false, "raise" }) do
		helpers.it("names every rollback step left incomplete: " .. tostring(answer), function()
			paused(nil, function(bindings, desk)
				desk.answers["awake.resume_awake"] = false
				desk.answers["awake.pause_awake"] = answer
				desk.answers["mouse.pause"] = false
				desk.answers[RELEASE] = false
				helpers.assert_eq(bindings.resume_after_pause(), false)
				helpers.assert_true(Desk.logged(desk.errors, "Keep-awake resume rollback did not settle"))
				helpers.assert_true(Desk.logged(desk.errors, "child resume rollback is incomplete"))
				helpers.assert_true(Desk.logged(desk.errors, "Hotkey resume rollback is incomplete"))
			end)
		end)
	end
end)

helpers.describe("bindings layout rebind", function()
	helpers.it("exchanges the hotkey and touches neither child nor keep-awake", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.rebind(), true)
			helpers.assert_eq(Desk.take(desk), RELEASE .. "," .. FACTORY)
			helpers.assert_eq(bindings.is_started(), true)
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("re-arms nothing on a layer that is off or paused", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			Desk.forget(desk)
			helpers.assert_eq(bindings.rebind(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
		paused(nil, function(bindings, desk)
			helpers.assert_eq(bindings.rebind(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	local FAILURES = {
		["could not release every prior owner"] = function(_, desk) desk.answers[RELEASE] = false end,
		["lost lifecycle admission during release"] = function(bindings, desk)
			desk.hooks[RELEASE] = function()
				desk.hooks[RELEASE] = nil
				bindings.pause_hotkeys_only()
			end
		end,
		["could not commit replacement owners"] = function(bindings, desk)
			desk.hooks[FACTORY] = function() bindings.release_pause_admission() end
		end,
	}
	for reason, arrange in pairs(FAILURES) do
		helpers.it("fails, says it " .. reason .. " and stays owed", function()
			started(nil, function(bindings, desk)
				arrange(bindings, desk)
				helpers.assert_eq(bindings.rebind(), false)
				helpers.assert_true(Desk.logged(desk.errors, reason), table.concat(desk.errors, "\n"))
				helpers.assert_eq(bindings.is_started(), false)
				helpers.assert_eq(bindings.has_pause_debt(), true)
			end)
		end)
	end
end)

helpers.describe("bindings layout hotkeys alone", function()
	helpers.it("releases and re-arms only the hotkeys", function()
		started(nil, function(bindings, desk)
			helpers.assert_eq(bindings.pause_hotkeys_only(), true)
			helpers.assert_eq(Desk.take(desk), RELEASE)
			helpers.assert_eq(bindings.has_pause_debt(), true, "the rebind is owed")
			helpers.assert_eq(bindings.resume_hotkeys_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), FACTORY)
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("fails on a kept hotkey, and on a factory still running", function()
		started(nil, function(bindings, desk)
			desk.answers[RELEASE] = false
			helpers.assert_eq(bindings.pause_hotkeys_only(), false)
		end)
		Desk.with_bindings(nil, function(bindings, desk)
			local answer, whole
			desk.hooks[FACTORY] = function()
				answer = bindings.pause_hotkeys_only()
				whole = bindings.pause()
			end
			bindings.enable(WRAP)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(whole, false)
		end)
	end)

	helpers.it("owes nothing for hotkeys paused on a layer that was off", function()
		Desk.with_bindings(nil, function(bindings)
			bindings.stop()
			helpers.assert_eq(bindings.pause_hotkeys_only(), true)
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.has_pause_debt(), false)
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	helpers.it("a refused re-arm keeps the rebind owed, a stop clears it", function()
		started(nil, function(bindings, desk)
			bindings.pause_hotkeys_only()
			desk.hooks[FACTORY] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.resume_hotkeys_after_pause(), false)
			helpers.assert_eq(bindings.has_pause_debt(), true)
			desk.hooks[FACTORY] = nil
			Desk.forget(desk)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("stop") .. ",awake.stop_awake",
				"the rebind's keep-awake is torn down with the layer")
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

end)

helpers.describe("bindings: a rebind paid later", function()
	helpers.it("a start pays the rebind", function()
		started(nil, function(bindings)
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("restores a rebind snapshot with its keep-awake", function()
		started(nil, function(bindings, desk)
			bindings.pause_hotkeys_only()
			Desk.forget(desk)
			helpers.assert_eq(bindings.resume_rebind_after_pause(), true)
			helpers.assert_eq(Desk.take(desk), FACTORY .. ",awake.resume_awake")
			helpers.assert_eq(bindings.is_started(), true)
		end)
	end)

	helpers.it("remembers through a pause that a rebind was under way", function()
		started(nil, function(bindings)
			bindings.pause_hotkeys_only()
			bindings.pause()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), true)
		end)
	end)
end)

helpers.describe("bindings: what is still owed", function()
	local DEBTS = {
		["a child busy"] = function(desk) desk.state.apps.pending = true end,
		["a child parked under a started layer"] = function(desk) desk.state.pixel.paused = true end,
		["a child that cannot be read"] = function(desk) desk.answers["mouse.is_paused"] = "raise" end,
		["a child answering no boolean"] = function(desk) desk.answers["mouse.has_pending"] = "nil" end,
	}
	for label, arrange in pairs(DEBTS) do
		helpers.it("counts " .. label, function()
			started(nil, function(bindings, desk)
				helpers.assert_eq(bindings.has_pause_debt(), false)
				arrange(desk)
				helpers.assert_eq(bindings.has_pause_debt(), true)
			end)
		end)
	end

	helpers.it("counts an open child and a held hotkey under a stopped layer", function()
		started(nil, function(bindings, desk)
			bindings.stop()
			desk.state.text.paused = false
			helpers.assert_eq(bindings.has_pause_debt(), true)
			desk.state.text.paused = true
			helpers.assert_eq(bindings.has_pause_debt(), false)
			bindings.enable(WRAP)
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)

	helpers.it("names a child with no lifecycle or query function", function()
		Desk.with_bindings({ without = { "text.pause_text_actions", "apps.has_pending_apps_action" } },
			function(bindings, desk)
				helpers.assert_eq(bindings.pause(), false)
				helpers.assert_true(Desk.logged(desk.errors, "'text' has no 'pause_text_actions' lifecycle API"))
				helpers.assert_true(Desk.logged(desk.errors, "'apps' has no 'has_pending_apps_action' query API"))
				helpers.assert_eq(bindings.has_pause_debt(), true)
			end)
	end)

	helpers.it("names an ambiguous query", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.answers["apps.is_paused"] = "nil"
			helpers.assert_eq(bindings.pause(), false)
			helpers.assert_true(Desk.logged(desk.errors, "'apps' query 'is_apps_actions_paused' is ambiguous"))
		end)
	end)
end)

return true
