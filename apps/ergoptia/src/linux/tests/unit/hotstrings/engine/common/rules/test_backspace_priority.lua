--- tests/unit/hotstrings/engine/common/rules/test_backspace_priority.lua

--- What a Backspace gives back after an expansion, and which of two colliding
--- hotstrings wins: the edges of both shared rules.
local helpers = require("tests.helpers")
local Restore = require("hotstrings.engine.backspace_restore")
local Priority = require("hotstrings.engine.priority")

helpers.describe("common backspace restore: the text given back", function()
	helpers.it("drops a final magic key and appends the replayed terminator", function()
		helpers.assert_eq(Restore.restored_text("td★", "★", nil), "td")
		helpers.assert_eq(Restore.restored_text("adn", "★", " "), "adn ")
		helpers.assert_eq(Restore.restored_text("td★", "★", "."), "td.")
		helpers.assert_eq(Restore.restored_text("★", "★", nil), "", "the repeat key alone gives nothing back")
		helpers.assert_eq(Restore.restored_text("t★d", "★", nil), "t★d", "only a final key is dropped")
	end)

	helpers.it("keeps the trigger when no magic key is in effect", function()
		helpers.assert_eq(Restore.restored_text("abc", nil, nil), "abc")
		helpers.assert_eq(Restore.restored_text("abc", "", nil), "abc")
		helpers.assert_eq(Restore.restored_text("abc", 3, nil), "abc")
		helpers.assert_eq(Restore.restored_text("a", "★", nil), "a")
	end)

	helpers.it("refuses a trigger or terminator that is not text", function()
		helpers.assert_contains(helpers.assert_throws(function() Restore.restored_text(nil, "★") end), "trigger")
		helpers.assert_contains(helpers.assert_throws(function() Restore.restored_text("a", "★", 1) end), "terminator")
	end)
end)

helpers.describe("common backspace restore: the window", function()
	helpers.it("admits whole positive finite milliseconds only", function()
		helpers.assert_eq(Restore.valid_window_ms(1), true)
		helpers.assert_eq(Restore.valid_window_ms(800), true)
		for _, value in ipairs({ 0, -1, 0.5, 1.5, math.huge, "800" }) do
			helpers.assert_eq(Restore.valid_window_ms(value), false, tostring(value))
		end
	end)

	helpers.it("undoes from the commit to the last millisecond of the window", function()
		helpers.assert_eq(Restore.within_window(1000, 1000, 500), true)
		helpers.assert_eq(Restore.within_window(1000, 1500, 500), true)
		helpers.assert_eq(Restore.within_window(1000, 1501, 500), false)
		helpers.assert_eq(Restore.within_window(1000, 999, 500), false)
	end)

	helpers.it("refuses an invalid window or time", function()
		helpers.assert_contains(helpers.assert_throws(function() Restore.within_window(1, 2, 0) end), "window")
		helpers.assert_contains(helpers.assert_throws(function() Restore.within_window("1", 2, 5) end), "times")
		helpers.assert_contains(helpers.assert_throws(function() Restore.within_window(1, "2", 5) end), "times")
	end)
end)

helpers.describe("common priority: the tier of a source", function()
	helpers.it("ranks personal, package and common groups", function()
		local tiers = { common = 1, package = 2, personal = 3 }
		local expected = { personal = 3, Personal = 3, custom = 3, personal_ext_work = 2, personal_extra = 1,
			["ext.demo"] = 2, ["ext:demo:phrases"] = 2, ["EXT.demo"] = 2, extra = 1, ["my.ext."] = 1,
			["personal-file:612e746f6d6c"] = 2, rolls = 1, ext = 1 }
		for category, tier in pairs(expected) do
			helpers.assert_eq(Priority.source_priority(category, tiers), tier, category)
		end
		helpers.assert_eq(Priority.source_priority(nil, tiers), 1)
	end)

	helpers.it("uses the shipped tiers when none are injected", function()
		helpers.assert_eq(Priority.source_priority("rolls"), 10)
		helpers.assert_eq(Priority.source_priority("ext.demo", "nope"), 30)
		helpers.assert_eq(Priority.source_priority("personal"), 50)
	end)

	helpers.it("takes the entry, then the section, then the file, then the tier", function()
		helpers.assert_eq(Priority.resolve(0, 2, 3, "personal"), 0)
		helpers.assert_eq(Priority.resolve(nil, 2, 3, "personal"), 2)
		helpers.assert_eq(Priority.resolve(nil, nil, 3, "personal"), 3)
		helpers.assert_eq(Priority.resolve(nil, nil, nil, "personal"), 50)
		helpers.assert_eq(Priority.resolve("9", "8", "7", "personal", { common = 1, personal = 4 }), 4)
	end)
end)
