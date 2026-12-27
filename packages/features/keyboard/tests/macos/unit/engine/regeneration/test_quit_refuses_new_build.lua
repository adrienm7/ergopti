--- tests/unit/keyboard/engine/regeneration/test_quit_refuses_new_build.lua

--- ==============================================================================
--- MODULE: A Quit Refuses A New Build
--- DESCRIPTION:
--- A build kept for a layout change is still in its slot when a quit answers the
--- callers of a disable that was waiting. One of them may ask for a new build
--- there: it must hear at once that the quit is under way, not be joined to the
--- kept build the quit is about to cancel.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local World = require("tests.support.keyboard.enabled_state_world")
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder

local ONBOARDING = "keyboard.engine.runtime.onboarding"

helpers.describe("a build asked for while a quit answers its callers", function()
	helpers.it("is refused, not joined to the build the quit cancels", function()
		Fixture.with_remap(nil, function(remap, calls)
			local installer = World.deferred_onboarding()
			local loaded = package.loaded[ONBOARDING]
			package.loaded[ONBOARDING] = installer
			local ok, err = pcall(function()
				local kept, kept_answers = recorder()
				local asked, asked_answers = recorder()
				local accepted = nil
				calls.change_layout("layout-b")
				helpers.assert_eq(remap.regenerate(kept), true)
				helpers.assert_eq(calls.log_count("info", "retained until layout event 1 settles before build"), 1)
				remap.set_enabled(false, function() accepted = remap.regenerate(asked) end)
				helpers.assert_eq(#installer.pending, 1, "the disable waits for the installer")

				remap.revoke("quit")
				helpers.assert_eq(accepted, false)
				assert_answered(asked_answers, false, "shutdown-in-progress", "the new build")
				assert_answered(kept_answers, false, "lease-revocation-requested", "the kept build")
				helpers.assert_eq(calls.log_count("info", "joined the public regeneration retained"), 0)
				helpers.assert_eq(#calls.builds, 0)
			end)
			package.loaded[ONBOARDING] = loaded
			if not ok then error(err, 0) end
		end)
	end)
end)
