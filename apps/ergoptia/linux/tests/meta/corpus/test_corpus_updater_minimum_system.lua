--- tests/meta/corpus/test_corpus_updater_minimum_system.lua

--- ==============================================================================
--- MODULE: Updater Minimum System (Linux)
--- DESCRIPTION:
--- Replays the shared contract of the minimum system a release states, then how
--- this driver reads the version of its own system.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("updater minimum system (Linux)", function()
	require("tests.lua.minimum_system_contract")(helpers)

	helpers.it("the running WebKitGTK is read from its namespace, and a missing one is no version", function()
		local GuiStack = require("core.ui.engine.gui_stack")
		local function lgi(namespace)
			return function() return true, { require = function() return namespace or error("absent") end } end
		end
		local function answer(value) return function() return value end end
		helpers.assert_eq(GuiStack.webkit_version(lgi({ get_major_version = answer(2), get_minor_version = answer(34),
			get_micro_version = answer(6) })), "2.34.6")
		helpers.assert_nil(GuiStack.webkit_version(lgi(nil)))
		helpers.assert_nil(GuiStack.webkit_version(function() return false end))
	end)
end)
