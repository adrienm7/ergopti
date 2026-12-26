--- tests/unit/keyboard/engine/settings_edit/test_edit_failures.lua

--- ==============================================================================
--- MODULE: Remap Edits That Fail
--- DESCRIPTION:
--- One command of the keyboard menus changes several settings at once. When its
--- save or its deploy fails, the user's settings come back exactly, on disk and
--- in force, and the caller learns the reason once: the deployed rules are
--- redeployed only when the refused settings may have reached them.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

local LABEL = "Clear-all bindings"
-- The bindings the user has: two keys and one combination.
local BOUND = 3

--- Accepts a regeneration and answers its terminal at once.
local function deploys(on_done)
	on_done(true, "ready")
	return true
end

--- Clears every binding of the desk's user.
--- @return any accepted, table received
local function clear(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.clear_all_bindings(on_done), received
end

--- Asserts the user's settings are the last ones written and those in force.
local function assert_restored(desk, name)
	helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
	helpers.assert_eq(desk.saves[#desk.saves].settings, Fixture.user_settings(), name)
end





helpers.describe("a remap edit whose save fails", function()
	helpers.it("leaves the settings in force and deploys nothing", function()
		local answers = { refused = { false }, silent = { nil }, unclear = { 1 }, raised = "raise" }
		for name, answer in pairs(answers) do
			Fixture.with_desk(function(desk)
				desk.save_answers = { answer }
				local accepted, received = clear(desk)
				helpers.assert_eq(accepted, false, name)
				Fixture.assert_outcome(received, { false, "candidate-persistence-failed", BOUND }, name)
				helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
				helpers.assert_eq(#desk.saves, 1, name)
				helpers.assert_eq(desk.regenerations, 0, name)
				helpers.assert_eq(desk.remap.settings_pending(), false, name)
				helpers.assert_eq(desk.logged("error", LABEL .. " did not persist"), 1, name)
				if answer == "raise" then helpers.assert_eq(desk.logged("error", "the disk went away"), 1) end
			end)
		end
	end)

	helpers.it("puts back the file when the refused save had written it", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { Fixture.published(desk, false) }
			local accepted, received = clear(desk)
			helpers.assert_eq(accepted, false)
			Fixture.assert_outcome(received, { false, "candidate-persistence-failed", BOUND })
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(desk.regenerations, 0)
		end)
	end)

	helpers.it("owes the file until its cleanup answers, and refuses other edits meanwhile", function()
		Fixture.with_desk(function(desk)
			local free = false
			desk.save_answers = { Fixture.published(desk, false, function()
				if free then return true, nil, true end
				return false, "still locked"
			end) }
			local _, received = clear(desk)
			Fixture.assert_outcome(received, { false, "candidate-persistence-failed", BOUND })
			helpers.assert_eq(desk.remap.settings_pending(), true)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.CANDIDATE, "nothing is written over a held file")
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			local _, second = clear(desk)
			Fixture.assert_outcome(second, { false, "bulk-settings-busy", 0 })
			helpers.assert_eq(desk.logged("error", LABEL, "'rollback-persistence'"), 1)
			helpers.assert_eq(#desk.saves, 1)

			free = true
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(desk.regenerations, 0, "the refused settings never reached the rules")
			helpers.assert_eq(#received, 1, "the caller is not told twice")
		end)
	end)
end)

helpers.describe("a remap edit whose deploy fails", function()
	helpers.it("learns success only from a literal acceptance and a literal success", function()
		local answers = {
			ready = { function(on_done) on_done(true, "ready"); return true end, true, "ready" },
			wordless = { function(on_done) on_done(true); return true end, true, "ready" },
			truthy_success = { function(on_done) on_done("yes", "odd"); return true end, false, "odd" },
			unnamed = { function(on_done) on_done(false); return true end, false, "candidate-regeneration-failed" },
			refused = { function() return false end, false, "regeneration-request-refused" },
			truthy_acceptance = { function() return 1 end, false, "regeneration-request-refused" },
			refused_with_reason = { function(on_done) on_done(false, "no-room"); return false end, false, "no-room" },
			refused_after_success = { function(on_done) on_done(true, "ready"); return false end, false,
				"regeneration-request-refused" },
			refused_oddly = { function(on_done) on_done(false, 42); return false end, false, "regeneration-request-refused" },
			raised = { function() error("no generator") end, false, "regeneration-request-raised" },
			raised_after_refusal = { function(on_done) on_done(false, "script-paused"); error("no generator") end, false,
				"regeneration-request-raised" },
		}
		for name, case in pairs(answers) do
			Fixture.with_desk(function(desk)
				desk.regenerate_answers = { case[1], deploys }
				local _, received = clear(desk)
				Fixture.assert_outcome(received, { case[2], case[3], BOUND }, name)
				helpers.assert_eq(desk.remap.settings_pending(), false, name)
				if case[2] then return helpers.assert_eq(desk.regenerations, 1, name) end
				assert_restored(desk, name)
				helpers.assert_eq(desk.regenerations, 2, name .. ": the user's rules are deployed again")
				helpers.assert_eq(desk.logged("error", LABEL .. " failed after settings commit"), 1, name)
			end)
		end
	end)

	helpers.it("names the refusal or the error in the log", function()
		local cases = {
			["no-room"] = function(on_done) on_done(false, "no-room"); return false end,
			["no generator"] = function() error("no generator") end,
		}
		for fact, answer in pairs(cases) do
			Fixture.with_desk(function(desk)
				desk.regenerate_answers = { answer, deploys }
				local accepted = clear(desk)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(desk.logged("error", LABEL .. " regeneration failed", fact), 1)
			end)
		end
	end)

	helpers.it("deploys nothing more when the refusal came before any deploy", function()
		local before_deploy = { "script-paused", "lease-transition-in-progress", "pause-intent-pending",
			"token-unavailable", "layout-refresh-exhausted", "owned-runtime-not-admitted" }
		for _, reason in ipairs(before_deploy) do
			Fixture.with_desk(function(desk)
				desk.regenerate_answers = { function(on_done) on_done(false, reason); return false end }
				local _, received = clear(desk)
				Fixture.assert_outcome(received, { false, reason, BOUND }, reason)
				assert_restored(desk, reason)
				helpers.assert_eq(#desk.saves, 2, reason)
				helpers.assert_eq(desk.regenerations, 1, reason)
				helpers.assert_eq(desk.remap.settings_pending(), false, reason)
				helpers.assert_eq(desk.logged("info", LABEL, "never deployed", reason), 1, reason)
			end)
		end
	end)

	helpers.it("ignores terminals that come late or twice", function()
		Fixture.with_desk(function(desk)
			desk.regenerate_answers = { function() return false end }
			local _, received = clear(desk)
			helpers.assert_eq(#received, 0, "the user's rules are still being deployed")
			desk.terminals[1](true, "late")
			helpers.assert_eq(desk.logged("warn", "Duplicate " .. LABEL .. " regeneration"), 1)
			helpers.assert_eq(desk.remap.settings_pending(), true)
			desk.terminals[2](true, "ready")
			desk.terminals[2](false, "late")
			Fixture.assert_outcome(received, { false, "regeneration-request-refused", BOUND })
			helpers.assert_eq(desk.logged("warn", "Duplicate " .. LABEL .. " inverse regeneration"), 1)
			assert_restored(desk)
			helpers.assert_eq(desk.logged("info", LABEL, "restored successfully"), 1)
		end)
	end)

	helpers.it("puts back the exact file the edit replaced", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { Fixture.published(desk, true) }
			desk.regenerate_answers = { function(on_done) on_done(false, "worker-lost"); return true end, deploys }
			local accepted, received = clear(desk)
			helpers.assert_eq(accepted, true)
			Fixture.assert_outcome(received, { false, "worker-lost", BOUND })
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(#desk.saves, 1, "the bytes come back, not a rewrite of the settings")
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
			helpers.assert_eq(desk.regenerations, 2)
		end)
	end)

	helpers.it("never replaces a file someone changed since, and keeps the debt", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { Fixture.published(desk, true) }
			local _, received = clear(desk)
			desk.files[Fixture.SETTINGS] = "# edited by hand\n"
			desk.terminals[1](false, "worker-lost")
			Fixture.assert_outcome(received, { false, "worker-lost", BOUND })
			helpers.assert_eq(desk.files[Fixture.SETTINGS], "# edited by hand\n")
			helpers.assert_eq(desk.remap.settings_pending(), true)
			helpers.assert_eq(desk.regenerations, 1)
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_true(desk.logged("warn", "Retrying", LABEL .. " inverse persistence") >= 1)
		end)
	end)
end)
