--- tests/unit/core/ui/webview/test_presentation_utf8_choice.lua

--- ==============================================================================
--- MODULE: Presentation UTF-8 Library Choice (Linux)
--- DESCRIPTION:
--- The suffix check uses the host's UTF-8 library only when it has both
--- functions, else the shared compatibility one.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "core.ui.engine.webview.presentation"

--- Loads the module afresh while the global utf8 is the given value.
local function prepare_with(host, suffix)
	local saved_module, saved_utf8 = package.loaded[NAME], rawget(_G, "utf8")
	package.loaded[NAME] = nil
	rawset(_G, "utf8", host)
	local ok, result = pcall(function()
		local declaration = { title_key = "a.title", kind = "contextual_title", platforms = { "hs" } }
		return require(NAME).prepare_contextual_title(
			{ presentation_for_app = function() return declaration end, compose = function(text) return text end },
			{ get = function() return "Prefix " end },
			{ get = function() end, current_locale = function() return "fr" end },
			"app", "view", "hs", suffix, function() return true end)
	end)
	rawset(_G, "utf8", saved_utf8)
	package.loaded[NAME] = saved_module
	if not ok then error(result, 0) end
	return result
end

helpers.describe("presentation utf8 library", function()
	helpers.it("works without a host library or with a partial one", function()
		local hosts = { {}, { len = function() return nil end }, { offset = function() end } }
		helpers.assert_eq(prepare_with(nil, "é").title, "Prefix é")
		helpers.assert_nil(prepare_with(nil, "\255"))
		for _, host in ipairs(hosts) do
			helpers.assert_eq(prepare_with(host, "é").title, "Prefix é")
		end
	end)

	helpers.it("asks a complete host library", function()
		local asked
		local host = { offset = function() end, len = function(text) asked = text; return nil end }
		helpers.assert_nil(prepare_with(host, "text"))
		helpers.assert_eq(asked, "text")
	end)
end)
