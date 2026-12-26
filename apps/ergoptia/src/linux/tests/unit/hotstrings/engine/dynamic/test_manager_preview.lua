--- tests/unit/hotstrings/engine/dynamic/test_manager_preview.lua

--- ==============================================================================
--- MODULE: Dynamic Preview Rows (Linux)
--- DESCRIPTION:
--- The rows the bubble shows before the magic key: a registered rule, the
--- user's own rule, several fields of one tag, and every case that offers
--- nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")
local Engine = require("hotstrings.engine.dynamic.core")

local FAMILY = "hotstrings.dynamic.text_expansion_personal_information.enabled"
local USER = { suffix = "@np", preview = "mine" }
local USER_ROW = { trigger = "@np*", replacement = "mine", group = "dynamichotstrings", section = "user_code",
	fires = true }
local COMBO_ROW = { trigger = "@np*", replacement = "Byron \226\135\165 Ada", parts = { "Byron", "Ada" },
	fields = { "last_name", "first_name" }, group = "personal", section = "personal_info", fires = true }

helpers.describe("dynamic preview rows", function()
	helpers.it("offers a single-letter tag with the field its value is masked against", function()
		World.ready({ user_preview = USER }, function(manager, world)
			helpers.assert_eq(manager.preview_candidates("see @p", true), { {
				trigger = "@p*", replacement = "Ada", field = "first_name", group = "personal",
				section = "personal_info", fires = true } })
			helpers.assert_eq(World.user_calls(world, "preview"), {})
		end)
	end)

	helpers.it("offers a date under its family, only where it would fire", function()
		World.ready({}, function(manager)
			helpers.assert_eq(manager.preview_candidates("dt", true), { {
				trigger = "dt*", replacement = os.date("%d/%m/%Y"), group = "dynamichotstrings",
				section = "datefr", fires = true } })
			helpers.assert_eq(manager.preview_candidates("dt", false), {})
		end)
	end)

	helpers.it("withholds a personal row whose field it cannot name", function()
		World.ready({}, function(manager)
			Engine.add_rule("@zz", "personal_info", function() return "secret" end)
			local rows
			local lines = Seams.logs(function() rows = manager.preview_candidates("@zz", true) end)
			helpers.assert_eq(rows, {})
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "Personal preview withheld: a registered @-tag names no field." })
		end)
	end)

	helpers.it("offers the user's own rule where no built-in one answers", function()
		World.ready({ user_preview = { suffix = "zz", preview = "mine" } }, function(manager, world)
			helpers.assert_eq(manager.preview_candidates("a zz", true), { { trigger = "zz*", replacement = "mine",
				group = "dynamichotstrings", section = "user_code", fires = true } })
			helpers.assert_eq(World.user_calls(world, "preview"), { { "a zz" } })
		end)
	end)

	helpers.it("offers several fields instead of the user's rule on the same tag", function()
		World.ready({ user_preview = USER }, function(manager)
			helpers.assert_eq(manager.preview_candidates("@np", true), { COMBO_ROW })
		end)
		World.ready({}, function(manager)
			helpers.assert_eq(manager.preview_candidates("@np", true), { COMBO_ROW })
		end)
	end)

	helpers.it("keeps the user's row alone when the tags add nothing", function()
		World.ready({ user_preview = USER, prefs = { [FAMILY] = false } }, function(manager)
			helpers.assert_eq(manager.preview_candidates("@np", true), { USER_ROW })
		end)
		World.ready({ user_preview = USER }, function(manager)
			helpers.assert_eq(manager.preview_candidates("plain", true), { USER_ROW })
			helpers.assert_eq(manager.preview_candidates("@nz", true), { USER_ROW })
			helpers.assert_eq(manager.preview_candidates("@tel", true), { USER_ROW }, "its field is not stored")
			Engine.reset_rules()
			helpers.assert_eq(manager.preview_candidates("@p", true), { USER_ROW })
		end)
	end)

	helpers.it("offers a named tag's one field though no rule holds it", function()
		World.ready({}, function(manager)
			helpers.assert_eq(manager.preview_candidates("@iban", true), { { trigger = "@iban*",
				replacement = "FR76 1234", parts = { "FR76 1234" }, fields = { "iban" }, group = "personal",
				section = "personal_info", fires = true } })
		end)
	end)

	helpers.it("offers nothing while the module is off", function()
		World.ready({ prefs = { [World.MASTER] = false }, user_preview = USER }, function(manager)
			helpers.assert_eq(manager.preview_candidates("@np", true), {})
		end)
	end)
end)
