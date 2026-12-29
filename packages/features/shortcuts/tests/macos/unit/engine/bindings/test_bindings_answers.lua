--- tests/unit/shortcuts/engine/bindings/test_bindings_answers.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Answers and Names
--- DESCRIPTION:
--- The names a failing child is reported under, what counts as a hotkey, the
--- debt a passing ambiguity leaves and the preferences a disable records.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"
local FACTORY = WRAP .. ".factory"

helpers.describe("bindings: a failing child is named with the step", function()
	for _, child in ipairs(Desk.CHILDREN) do
		helpers.it("names " .. child.id .. " at pause and stop", function()
			Desk.with_bindings(nil, function(bindings, desk)
				desk.answers[child.id .. ".pause"] = false
				desk.answers[child.id .. ".stop"] = false
				bindings.pause()
				bindings.stop()
				helpers.assert_true(Desk.logged(desk.errors, "Shortcut child '" .. child.id .. "' pause did not settle"))
				helpers.assert_true(Desk.logged(desk.errors, "Shortcut child '" .. child.id .. "' stop did not settle"))
			end)
		end)
	end

	local BOUNDARIES = {
		{ answer = "apps.pause", text = "startup cleanup did not settle", rollback = "startup cleanup rollback" },
		{ answer = "apps.resume", text = "startup resume did not settle", rollback = "startup resume rollback" },
	}
	for _, case in ipairs(BOUNDARIES) do
		helpers.it("names the step of a start: " .. case.text, function()
			Desk.with_bindings(nil, function(bindings, desk)
				desk.state.apps.pending = true
				desk.state.text.paused = true
				desk.answers[case.answer] = false
				desk.hooks["text.resume"] = function() desk.answers["text.pause"] = false end
				helpers.assert_eq(bindings.start(), false)
				helpers.assert_true(Desk.logged(desk.errors, "'apps' " .. case.text))
				helpers.assert_true(Desk.logged(desk.errors, "'text' " .. case.rollback .. " did not settle"))
			end)
		end)
	end

	helpers.it("names the rollback of an overtaken start and of a refused resume", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.pause()
			desk.answers["text.pause"] = false
			desk.answers["awake.resume_awake"] = false
			bindings.resume_after_pause(true)
			helpers.assert_true(Desk.logged(desk.errors, "'text' resume rollback did not settle"))
		end)
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			desk.state.text.paused = true
			desk.answers["text.pause"] = false
			desk.hooks[FACTORY] = function() bindings.release_pause_admission() end
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_true(Desk.logged(desk.errors, "'text' hotkey startup rollback did not settle"))
		end)
	end)
end)

helpers.describe("bindings: what a child leaves owed", function()
	helpers.it("cycles, at the next start, a child whose query was once ambiguous", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.answers["apps.has_pending"] = "raise"
			helpers.assert_eq(bindings.has_pause_debt(), true)
			desk.answers["apps.has_pending"] = nil
			Desk.forget(desk)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), "apps.pause,apps.resume")
			helpers.assert_eq(bindings.has_pause_debt(), false, "the cycle paid the debt")
		end)
	end)

	helpers.it("cycles, at the next start, a child whose query function was missing", function()
		Desk.with_bindings(nil, function(bindings, desk)
			local query = desk.facades.apps.has_pending_apps_action
			desk.facades.apps.has_pending_apps_action = nil
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(Desk.take(desk), "", "an unreadable child stops everything")
			desk.facades.apps.has_pending_apps_action = query
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(Desk.take(desk), "apps.pause,apps.resume")
		end)
	end)

	helpers.it("fails a pause over a parked child that has no pause function", function()
		Desk.with_bindings({ without = { "text.pause_text_actions" } }, function(bindings, desk)
			desk.state.text.paused = true
			helpers.assert_eq(bindings.pause(), false)
		end)
	end)

	helpers.it("stays owed after a pause the child did not confirm", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.answers["pixel.is_paused"] = false
			helpers.assert_eq(bindings.pause(), false)
			desk.answers["pixel.is_paused"] = nil
			helpers.assert_eq(bindings.has_pause_debt(), true)
			helpers.assert_eq(bindings.pause(), true)
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("owes nothing once a refused resume was parked again", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.state.apps.paused = true
			desk.answers["apps.resume"] = false
			helpers.assert_eq(bindings.start(), false)
			desk.answers["apps.resume"] = nil
			desk.state.text.paused, desk.state.mouse.paused = true, true
			desk.state.pixel.paused, desk.state.screenshot.paused = true, true
			helpers.assert_eq(bindings.has_pause_debt(), false)
		end)
	end)

	helpers.it("stays owed when an overtaken start cannot confirm its rollback", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.enable(WRAP)
			desk.state.text.paused = true
			desk.hooks[FACTORY] = function()
				desk.answers["text.is_paused"] = false
				bindings.release_pause_admission()
			end
			helpers.assert_eq(bindings.start(), false)
			desk.answers["text.is_paused"] = nil
			for _, state in pairs(desk.state) do state.paused = true end
			helpers.assert_eq(bindings.has_pause_debt(), true)
		end)
	end)
end)

helpers.describe("bindings: what counts as a hotkey", function()
	for _, path in ipairs({ "a start", "an enable" }) do
		helpers.it("owns a native (userdata) handle taken by " .. path, function()
			Desk.with_bindings(nil, function(bindings, desk)
				local native = assert(io.tmpfile())
				debug.setmetatable(native, { __index = { delete = function() return true end } })
				if path == "a start" then
					bindings.pause()
					bindings.enable(WRAP)
					desk.answers[FACTORY] = native
					bindings.resume_after_pause(true)
				else
					desk.answers[FACTORY] = native
					helpers.assert_eq(bindings.enable(WRAP), true)
				end
				helpers.assert_eq(bindings.is_bound(WRAP), true)
				helpers.assert_eq(bindings.disable(WRAP), true)
			end)
		end)
	end

	helpers.it("keeps a handle that offers no way to release it", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.answers[FACTORY] = {}
			helpers.assert_eq(bindings.enable(WRAP), true)
			helpers.assert_eq(bindings.disable(WRAP), false)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
		end)
	end)
end)

helpers.describe("bindings: the listing order", function()
	helpers.it("lists the same order however the registry table iterates", function()
		Desk.with_bindings(nil, function(bindings)
			local iterate = pairs
			local listed
			-- Walks string keys from last to first, the worst order for the listing.
			_G.pairs = function(source)
				local keys = {}
				for key in iterate(source) do keys[#keys + 1] = key end
				table.sort(keys, function(x, y) return tostring(x) > tostring(y) end)
				local index = 0
				return function()
					index = index + 1
					if keys[index] ~= nil then return keys[index], source[keys[index]] end
				end
			end
			local ok, detail = pcall(function() listed = bindings.list_shortcuts() end)
			_G.pairs = iterate
			helpers.assert_true(ok, tostring(detail))
			helpers.assert_eq(listed[1].id, "tap_keys")
			helpers.assert_eq(listed[2].id, WRAP)
		end)
	end)
end)

helpers.describe("bindings: preferences and the conversation address", function()
	helpers.it("records a disable of a hotkey it does not hold", function()
		Desk.with_bindings(nil, function(bindings)
			bindings.pause()
			bindings.enable(WRAP)
			helpers.assert_eq(bindings.disable(WRAP), true)
			helpers.assert_eq(bindings.is_enabled(WRAP), false)
		end)
	end)

	helpers.it("forgets a refusal once the shortcut is disabled", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.pause()
			bindings.enable(WRAP)
			desk.answers[FACTORY] = "nil"
			bindings.resume_after_pause(true)
			desk.answers[FACTORY] = nil
			bindings.enable(WRAP)
			helpers.assert_eq(bindings.disable(WRAP), true)
			helpers.assert_nil(bindings.pending_bindings()[WRAP])
		end)
	end)

	helpers.it("reconciles unassigned tap keys off on a stopped layer", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(bindings.is_enabled("tap_keys"), true)
			desk.assigned = false
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(bindings.is_enabled("tap_keys"), false)
		end)
	end)

	helpers.it("takes an empty address as the default and names a refused one", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.set_chatgpt_url(""), true)
			helpers.assert_eq(bindings.get_chatgpt_url(), bindings.DEFAULT_CHATGPT_URL)
			helpers.assert_eq(bindings.set_chatgpt_url("ftp://example.invalid/"), false)
			helpers.assert_true(Desk.logged(desk.errors, "ChatGPT URL refused by its value schema declaration"))
			helpers.assert_eq(#desk.errors, 1)
		end)
	end)
end)

return true
