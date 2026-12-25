--- tests/unit/ai/ui/test_ai_menu_click_answers.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu, What A Click Answers
--- DESCRIPTION:
--- A user profile row answers true only when the selection was committed, and every
--- refusal answers false and says why, so no caller redraws as if it had worked.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local with_menu, must, choice, head = World.with_menu, World.must, World.choice, World.head

--- The "use" click of a saved user profile, `user_b`.
local function use_row(world)
	local settings = world.settings("profile_settings")
	helpers.assert_eq(settings.save_user_profile({ id = "user_b", label = "Beta", batch = false, system_single = "B" },
		false, false), true)
	local group = must(world.build(), head("menu.profiles.profile_label_prefix"))
	return choice(choice(group, "Beta"), World.tr("menu.profiles.use_profile"))
end

local REFUSED = {
	["the override cannot be read"] = { get_live = function() error("unreadable") end, set_live = function() return true end },
	["the override refuses to retire"] = { get_live = function() return "tone" end, set_live = function() return false end },
	["the engine has no override owner"] = { get_live = function() return nil end },
}

helpers.describe("AI submenu (linux): what a profile click answers", function()
	helpers.it("answers true for a committed selection", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end } },
			function(world)
				helpers.assert_eq(use_row(world).fn(), true)
			end)
	end)

	for name, engine in pairs(REFUSED) do
		helpers.it("answers false when " .. name, function()
			with_menu({ llm = engine }, function(world)
				helpers.assert_eq(use_row(world).fn(), false)
				helpers.assert_eq(world.changed, 0)
			end)
		end)
	end

	helpers.it("answers false when the selection could not be written", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end } },
			function(world)
				local row = use_row(world)
				helpers.assert_eq(world.refuse_writes(function() return row.fn() end), false)
				helpers.assert_eq(world.changed, 0)
			end)
	end)

	helpers.it("writes nothing for a row clicked after the file became protected", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end } },
			function(world)
				local row = use_row(world)
				local before = world.text()
				require("settings.engine.migration.migrate").read_only_status = function() return "newer" end
				require("ai.engine.preferences").admit = function() return false end
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(world.text(), before)
				helpers.assert_eq(world.changed, 0)
			end)
	end)
end)
