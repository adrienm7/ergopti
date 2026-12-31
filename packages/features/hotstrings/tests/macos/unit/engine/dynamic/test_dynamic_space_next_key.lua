--- tests/unit/hotstrings/engine/dynamic/test_dynamic_space_next_key.lua

--- ==============================================================================
--- MODULE: The Key After A Date's Space (macOS)
--- DESCRIPTION:
--- Types a date rule through the real keymap, then the next character: the space
--- the driver put after the date gives way to a punctuation mark that takes none,
--- as it does after an ordinary hotstring (hotstrings.magic_key_space_enabled).
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")

local MAGIC = utf8.char(0x2605)
local DATE = "2026-12-27"

--- What the application shows once `text` was typed with a date rule on « qzd★ ».
--- @param text string
--- @param enabled boolean Whether the space is on.
--- @return string shown
local function shown_after(text, enabled)
	local shown
	KeymapWorld.with({}, function(world)
		-- The stubbed ledger keeps ordinary hotstrings alone; a date is a dynamic one.
		local ledger = package.loaded["metrics.engine"]
		local record = ledger.notify_synthetic
		function ledger.notify_synthetic(typed, source, deletes, variant)
			return record(typed, source == "dynamic" and "hotstring" or source, deletes, variant)
		end
		helpers.assert_eq(world.keymap.set_magic_key_space_enabled(enabled), true)
		package.loaded["hotstrings.engine.dynamic.rules_engine"] = nil
		local engine = require("hotstrings.engine.dynamic.rules_engine")
		helpers.assert_true(engine.start(world.keymap))
		helpers.assert_true(engine.add_rule("qzd", "date", function() return DATE end))
		shown = KeymapWorld.screen(world).type(text)
		engine.stop()
	end)
	return shown
end

helpers.describe("the key after a date's space (macOS)", function()
	helpers.it("keeps the space before a word", function()
		helpers.assert_eq(shown_after("qzd" .. MAGIC .. "a", true), DATE .. " a")
	end)

	helpers.it("takes the space back before a comma", function()
		helpers.assert_eq(shown_after("qzd" .. MAGIC .. ",", true), DATE .. ",")
	end)

	helpers.it("adds and takes back nothing when the setting is off", function()
		helpers.assert_eq(shown_after("qzd" .. MAGIC .. ",", false), DATE .. ",")
		helpers.assert_eq(shown_after("qzd" .. MAGIC .. "a", false), DATE .. "a")
	end)
end)
