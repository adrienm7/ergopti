--- tests/unit/ai/ui/menu/startup/test_startup_resume_unsettled.lua

--- ==============================================================================
--- MODULE: Startup Resume Over Unsettled Cleanup
--- DESCRIPTION:
--- Resumes the real startup controller while its switch-off is still refused, with
--- an interrupted download to carry on: the resume must not hide the refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup

--- Fails the check with a refused save, then pauses.
local function pause_with_refused_save(f)
	f.answers.save = false
	helpers.assert_eq(f.arguments.check[3]("exit 3"), false)
	f.pause()
	f.forget()
end

helpers.describe("startup resume: a switch-off that is still refused", function()
	helpers.it("refuses the resume beside an active download, and saves at the next one", function()
		with_startup(function(f)
			f.state.llm_backend = "ollama"
			f.boot()
			f.fire(0.5)
			f.fire(1)
			pause_with_refused_save(f)
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "save", "pause_reattached" },
				"the download is not resumed below an unsettled switch-off")
			f.answers.save = nil
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(),
				{ "pause_requirements", "save", "disarm", "menu", "resume_reattached" })
		end)
	end)

	helpers.it("refuses the resume beside a reattachment that has not run", function()
		with_startup(function(f)
			f.state.llm_backend = "ollama"
			f.boot()
			f.fire(1)
			f.answers["timer.cancel"] = function(handle)
				if handle.delay == 0.5 then return false end
				handle.timer = nil
				return true
			end
			pause_with_refused_save(f)
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.owner.pause(), true)
			f.forget()
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.live(), {}, "no reattachment is armed below an unsettled switch-off")
			f.answers.save = nil
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5 })
		end)
	end)
end)
