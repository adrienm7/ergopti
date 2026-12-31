--- tests/unit/ai/ui/test_ai_menu_exclusion_refusals.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu, Lists of Applications That Are Not Saved
--- DESCRIPTION:
--- Excluding an application, or choosing its prompt, tells the user when nothing
--- was saved, once per click.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr, must, with_menu = World.tr, World.must, World.with_menu

local UNREADABLE = "[llm]\nenabled = true\n[llm.trigger]\ndisabled_apps = [\"Firefox\", \"signal\"]\n"
local TWINS = "[llm]\nenabled = true\n[llm.trigger]\ndisabled_apps = [\"firefox\"]\nDisabled_Apps = [\"signal\"]\n"
local FAILED = { { message = tr("dialog.personal_info.save_failed_title"), level = "error" } }

--- The world of a user whose last application is gimp.
local function typing_in_gimp(config)
	return { config = config, llm = { get_agent_last_app = function() return "gimp" end } }
end

--- Clicks « exclude the current application ».
local function exclude(w)
	local title = string.format(tr("app_picker.agent_exclude_current_caption"), "gimp")
	return must(w.build(), title).fn()
end

helpers.describe("AI submenu (linux): an exclusion that is not saved", function()
	helpers.it("says so when the stored list cannot be read, and keeps it", function()
		with_menu(typing_in_gimp(UNREADABLE), function(w)
			exclude(w)
			helpers.assert_eq(w.notices, FAILED)
			helpers.assert_eq(w.text(), UNREADABLE)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("says so when the file refuses the write", function()
		with_menu(typing_in_gimp(), function(w)
			w.refuse_writes(function() return exclude(w) end)
			helpers.assert_eq(w.notices, FAILED)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("leaves it to the notice that already names a setting spelled twice", function()
		with_menu(typing_in_gimp(TWINS), function(w)
			local named = {}
			require("core.text.engine.toml_codec.writer").set_case_twin_reporter(function(message)
				named[#named + 1] = message
				return true
			end)
			exclude(w)
			helpers.assert_eq(#named, 1, "fixture: the writer names the setting")
			helpers.assert_eq(w.notices, {})
			helpers.assert_eq(w.text(), TWINS)
		end)
	end)

	helpers.it("is not silenced by the setting an earlier refusal named", function()
		with_menu(typing_in_gimp(TWINS), function(w)
			local writer = require("core.text.engine.toml_codec.writer")
			writer.set_case_twin_reporter(function() return true end)
			local triggers = w.settings("trigger_settings")
			helpers.assert_eq(triggers.set_disabled_apps({ "kate" }), false, "fixture: its notice is left unread")
			World.write_file(w.path, UNREADABLE)
			triggers._reset()
			exclude(w)
			helpers.assert_eq(w.notices, FAILED)
		end)
	end)

	helpers.it("says nothing when the exclusion is saved or the AI is off", function()
		with_menu(typing_in_gimp(), function(w)
			exclude(w)
			helpers.assert_eq(w.settings("trigger_settings").disabled_apps(), { "gimp" })
			helpers.assert_eq(w.changed, 1)
		end)
		with_menu(typing_in_gimp(), function(w)
			local row = must(w.build(), string.format(tr("app_picker.agent_exclude_current_caption"), "gimp"))
			w.enabled = false
			row.fn()
			helpers.assert_eq(w.notices, {})
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the prompt of an application that is not saved", function()
	local UNSAVED = { { tr("dialog.bulk_toggle.save_failed") } }

	--- The rows of the prompts per application; the last one maps the application typed in.
	local function rows(w)
		return must(w.build(), tr("menu.profiles.per_app_overrides")).menu
	end

	helpers.it("says so when it cannot be set or cleared, and only then", function()
		with_menu(typing_in_gimp(), function(w)
			local set = rows(w)
			helpers.assert_eq(w.refuse_writes(function() return set[#set].fn() end), false)
			helpers.assert_eq(w.errors, UNSAVED)
			helpers.assert_eq(set[#set].fn(), true)
			local cleared = must(rows(w), "gimp  →  ")
			helpers.assert_eq(w.errors, UNSAVED, "a saved prompt shows no error")
			helpers.assert_eq(w.refuse_writes(cleared.fn), false)
			helpers.assert_eq(w.errors, { UNSAVED[1], UNSAVED[1] })
		end)
	end)
end)
