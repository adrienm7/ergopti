--- tests/unit/shortcuts/engine/bindings/test_bindings_start.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Start
--- DESCRIPTION:
--- What a start does with children left paused or busy, what it undoes when a
--- child or the lifecycle refuses it halfway, and what it says about each.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local AWAKE_STOP = "awake.stop_awake"

--- Runs a scenario over a layer that was started with the wrap tap, then stopped.
local function after_a_stop(options, scenario)
	Desk.with_bindings(options, function(bindings, desk)
		helpers.assert_eq(bindings.enable(WRAP), true)
		helpers.assert_eq(bindings.start(), true)
		helpers.assert_eq(bindings.stop(), true)
		Desk.forget(desk)
		scenario(bindings, desk)
	end)
end

--- Starts the layer with the wrap tap refused.
local function refused(scenario)
	Desk.with_bindings(nil, function(bindings, desk)
		bindings.pause()
		bindings.enable(WRAP)
		desk.answers[WRAP .. ".factory"] = "nil"
		bindings.resume_after_pause(true)
		scenario(bindings, desk)
	end)
end

helpers.describe("bindings start: the children", function()
	helpers.it("takes only the hotkey when every child is already open", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			desk.calls = {}
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), WRAP .. ".release," .. WRAP .. ".factory",
				"a hotkey held before the start is exchanged, no child is touched")
		end)
	end)

	helpers.it("reopens every parked child, then takes the hotkey", function()
		after_a_stop(nil, function(bindings, desk)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), Desk.edges("resume") .. "," .. WRAP .. ".factory")
			helpers.assert_eq(bindings.has_pause_debt(), false)
			helpers.assert_eq(bindings.is_started(), true)
		end)
	end)

	helpers.it("claims the shared children under the bindings' own parent", function()
		after_a_stop(nil, function(bindings, desk)
			bindings.start()
			for _, child in ipairs({ "text", "mouse", "screenshot" }) do
				helpers.assert_eq(desk.claims[child .. ".resume"], "shortcut_bindings", child)
				helpers.assert_eq(desk.claims[child .. ".is_paused"], "shortcut_bindings", child)
				helpers.assert_eq(desk.claims[child .. ".has_pending"], "shortcut_bindings", child)
			end
			helpers.assert_eq(desk.claims["apps.resume"], "(none)")
		end)
	end)

	helpers.it("cycles a busy child before reopening it, and leaves a busy capture alone", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.state.apps.pending = true
			desk.state.screenshot.pending = true
			desk.hooks["apps.resume"] = function() desk.state.screenshot.pending = false end
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), "apps.pause,apps.resume")
		end)
	end)

	helpers.it("starts nothing while a child cannot be read", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			desk.calls, desk.handles = {}, {}
			desk.answers["text.has_pending"] = "nil"
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(Desk.take(desk), WRAP .. ".release", "no child is touched, no hotkey taken")
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_true(Desk.logged(desk.errors, "cannot start while child cleanup is pending"))
			desk.answers["text.has_pending"] = nil
			helpers.assert_eq(bindings.start(), true, "the refused start holds nothing back")
		end)
	end)

end)

helpers.describe("bindings start: a child that refuses", function()
	local REFUSALS = {
		{ label = "the cleanup is refused", answer = "apps.pause", value = false },
		{ label = "the cleanup does not park it", answer = "apps.is_paused", value = false },
		{ label = "the resume is refused", answer = "apps.resume", value = false },
		{ label = "the resume leaves it busy", hook = true },
	}
	for _, case in ipairs(REFUSALS) do
		helpers.it("parks what it reopened and fails when " .. case.label, function()
			Desk.with_bindings(nil, function(bindings, desk)
				desk.state.text.paused = true
				desk.state.apps.pending = true
				if case.hook then
					desk.hooks["apps.resume"] = function()
						desk.answers["apps.has_pending"] = true
					end
				else
					desk.answers[case.answer] = case.value
				end
				helpers.assert_eq(bindings.start(), false)
				helpers.assert_eq(bindings.is_started(), false)
				helpers.assert_eq(desk.state.text.paused, true, "the reopened sibling is parked again")
				local calls = Desk.take(desk)
				helpers.assert_true(calls:find("apps%.pause,text%.pause$") ~= nil,
					"parked in reverse order: " .. calls)
				helpers.assert_nil(calls:find("mouse", 1, true))
				helpers.assert_true(Desk.logged(desk.errors, "cannot start while child cleanup is pending"))
			end)
		end)
	end
end)

helpers.describe("bindings start: a lifecycle change halfway", function()
	helpers.it("rejects a start overtaken while releasing a kept hotkey", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			desk.answers[WRAP .. ".release"] = false
			bindings.pause_hotkeys_only()
			bindings.release_pause_admission()
			desk.answers[WRAP .. ".release"] = nil
			Desk.forget(desk)
			desk.hooks[WRAP .. ".release"] = function()
				desk.hooks[WRAP .. ".release"] = nil
				bindings.release_pause_admission()
			end
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "lifecycle changed during predecessor cleanup"))
			helpers.assert_eq(bindings.is_started(), false)
		end)
	end)

	helpers.it("rejects a start overtaken while a child reopens, and parks it again", function()
		after_a_stop(nil, function(bindings, desk)
			desk.hooks["text.resume"] = function() bindings.pause_hotkeys_only() end
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "lifecycle changed during child admission"))
			helpers.assert_eq(Desk.take(desk), Desk.edges("resume") .. "," .. Desk.edges("pause", true))
			helpers.assert_eq(#desk.handles, 0)
		end)
	end)

	helpers.it("rejects a start overtaken inside a factory and publishes no hotkey", function()
		after_a_stop(nil, function(bindings, desk)
			desk.hooks[WRAP .. ".factory"] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "lifecycle changed during factory '" .. WRAP .. "'"))
			helpers.assert_eq(desk.handles[1].released, true)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(Desk.logged(desk.errors, "incomplete"), false)
			desk.hooks[WRAP .. ".factory"] = nil
			helpers.assert_eq(bindings.start(), true, "the rejected transaction is closed")
		end)
	end)

	helpers.it("says which rollback stays incomplete", function()
		after_a_stop(nil, function(bindings, desk)
			desk.hooks[WRAP .. ".factory"] = function() bindings.release_pause_admission() end
			desk.answers[WRAP .. ".release"] = false
			desk.answers["mouse.pause"] = false
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "startup rollback is incomplete"))
			helpers.assert_true(Desk.logged(desk.errors, "Shortcut child admission rollback is incomplete"))
		end)
	end)

	helpers.it("refuses to start behind a pause, and to start inside its own start", function()
		after_a_stop(nil, function(bindings, desk)
			local nested
			desk.hooks[WRAP .. ".factory"] = function() nested = bindings.start() end
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(nested, false)
			bindings.pause()
			desk.calls = {}
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)
end)

helpers.describe("bindings start: cleanup still owed", function()
	helpers.it("answers a second start without touching anything, delivery on again", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.start()
			desk.calls = {}
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), "")
			helpers.assert_eq(desk.handles[1].args[2](), true)
		end)
	end)

	helpers.it("waits for the keep-awake teardown", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.start()
			desk.answers[AWAKE_STOP] = false
			helpers.assert_eq(bindings.stop(), false)
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "cannot start while keep-awake cleanup is pending"))
			desk.answers[AWAKE_STOP] = nil
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(bindings.start(), true)
		end)
	end)

	helpers.it("waits for a hotkey that will not release", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.start()
			desk.answers[WRAP .. ".release"] = false
			helpers.assert_eq(bindings.stop(), false)
			helpers.assert_true(Desk.logged(desk.errors, "Hotkey '" .. WRAP .. "' teardown did not settle"))
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "cannot start while native cleanup is pending"))
			desk.answers[WRAP .. ".release"] = nil
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
		end)
	end)
end)

helpers.describe("bindings start: a refused hotkey", function()
	local CAUSES = {
		refused = "REFUSED_BY_MACOS", ["nil"] = "its factory returned no hotkey",
		raise = "its factory raised", text = "its factory returned no hotkey",
	}
	for answer, cause in pairs(CAUSES) do
		helpers.it("records why a factory answering " .. answer .. " left it unbound", function()
			Desk.with_bindings(nil, function(bindings, desk)
				bindings.pause()
				bindings.enable(WRAP)
				desk.answers[WRAP .. ".factory"] = answer
				helpers.assert_eq(bindings.resume_after_pause(true), true)
				helpers.assert_eq(bindings.pending_bindings()[WRAP], cause)
				helpers.assert_eq(desk.retry.scheduled, 1)
				helpers.assert_eq(desk.retry.tag, "shortcuts.bindings")
				if answer == "raise" then
					helpers.assert_true(Desk.logged(desk.errors, "factory raised"))
					helpers.assert_true(Desk.logged(desk.errors, "RAISED:" .. WRAP .. ".factory"))
				else
					helpers.assert_true(Desk.logged(desk.warnings, "could not be registered (" .. cause .. ")"))
				end
				bindings.pending_bindings()[WRAP] = nil
				helpers.assert_eq(bindings.pending_bindings()[WRAP], cause, "callers get a copy")
			end)
		end)
	end

	helpers.it("schedules no retry when every hotkey bound", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			bindings.start()
			helpers.assert_eq(desk.retry.scheduled, 0)
		end)
	end)

end)

helpers.describe("bindings start: retrying a refused hotkey", function()
	helpers.it("retries until the hotkey binds", function()
		refused(function(bindings, desk)
			helpers.assert_eq(desk.retry.attempt(), false)
			desk.answers[WRAP .. ".factory"] = nil
			helpers.assert_eq(desk.retry.attempt(), true)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
			helpers.assert_nil(bindings.pending_bindings()[WRAP])
		end)
	end)

	helpers.it("drops the retry of a shortcut disabled or bound meanwhile", function()
		refused(function(bindings, desk)
			desk.answers[WRAP .. ".factory"] = nil
			helpers.assert_eq(bindings.enable(WRAP), true)
			desk.handles = {}
			helpers.assert_eq(bindings.bind_pending(), true)
			helpers.assert_eq(#desk.handles, 0, "a bound hotkey is not taken twice")
		end)
		refused(function(bindings)
			bindings.disable(WRAP)
			helpers.assert_nil(bindings.pending_bindings()[WRAP])
		end)
	end)

	helpers.it("forgets the refusals and cancels the retry with the layer", function()
		refused(function(bindings, desk)
			local before = desk.retry.cancelled
			bindings.stop()
			helpers.assert_eq(desk.retry.cancelled, before + 1)
			helpers.assert_nil(bindings.pending_bindings()[WRAP])
		end)
	end)

end)

helpers.describe("bindings start: a retry overtaken", function()
	helpers.it("retries nothing inside a start", function()
		refused(function(bindings, desk)
			bindings.stop()
			local answer
			desk.hooks[WRAP .. ".factory"] = function()
				desk.hooks[WRAP .. ".factory"] = nil
				answer = bindings.bind_pending()
			end
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(answer, true)
		end)
	end)

	helpers.it("gives back a retried hotkey overtaken by a pause", function()
		refused(function(bindings, desk)
			desk.answers[WRAP .. ".factory"] = nil
			desk.handles = {}
			desk.hooks[WRAP .. ".factory"] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.bind_pending(), false)
			helpers.assert_eq(desk.handles[1].released, true)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
		end)
	end)

	helpers.it("keeps a retried hotkey overtaken and refusing its release", function()
		refused(function(bindings, desk)
			desk.answers[WRAP .. ".factory"] = nil
			desk.answers[WRAP .. ".release"] = false
			desk.hooks[WRAP .. ".factory"] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.bind_pending(), false)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
		end)
	end)
end)

return true
