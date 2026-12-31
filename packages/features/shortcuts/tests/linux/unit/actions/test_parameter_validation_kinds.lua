--- tests/unit/shortcuts/actions/test_parameter_validation_kinds.lua

--- ==============================================================================
--- MODULE: Action Parameter Validation Kinds Tests
--- DESCRIPTION:
--- Which stored values a binding accepts, kind by kind, and which driver port
--- is asked for the kinds the driver owns.
--- ==============================================================================

local helpers = require("tests.helpers")

local Validation = require("shortcuts.engine.actions.parameter_validation")

--- Ports answering fixed verdicts and recording what they were asked.
local function ports(answers)
	answers = answers or {}
	local asked = {}
	local function port(name)
		return function(...)
			asked[#asked + 1] = { name, ... }
			return answers[name]
		end
	end
	return { wrap_pair = port("wrap_pair"), send_input = port("send_input"),
		translation_valid = port("translation_valid"), menu_item = port("menu_item"),
		unknown = port("unknown") }, asked
end

local function valid(spec, value, answers)
	local driver = ports(answers)
	return Validation.validate(spec, value, driver)
end

helpers.describe("action parameter validation", function()

	helpers.it("parameter-validation: an action without a kind accepts anything", function()
		local driver, asked = ports()
		helpers.assert_eq(Validation.validate(nil, 42, driver), true)
		helpers.assert_eq(Validation.validate(nil, nil, driver), true)
		helpers.assert_eq(asked, {})
	end)

	helpers.it("parameter-validation: the driver judges wrap pairs and send-input kinds", function()
		for _, verdict in ipairs({ true, false }) do
			local driver, asked = ports({ wrap_pair = verdict, send_input = not verdict })
			helpers.assert_eq(Validation.validate("wrap_pair", "()", driver), verdict)
			helpers.assert_eq(asked, { { "wrap_pair", "()" } })
			driver, asked = ports({ send_input = verdict })
			helpers.assert_eq(Validation.validate("text", "hi", driver), verdict)
			helpers.assert_eq(asked, { { "send_input", "text", "hi" } })
		end
	end)

	helpers.it("parameter-validation: a prompt names a well-formed profile and a valid target", function()
		helpers.assert_eq(valid("llm_prompt", "advanced"), true)
		helpers.assert_eq(valid("llm_prompt", "not valid!"), false)
		helpers.assert_eq(valid("llm_prompt", 3), false)
		local driver, asked = ports({ translation_valid = false })
		helpers.assert_eq(Validation.validate("llm_prompt", "translate|1|French", driver), false)
		helpers.assert_eq(asked[2], { "translation_valid", "French" })
		helpers.assert_eq(valid("llm_prompt", "translate|1|French", { translation_valid = true }), true)
	end)

	helpers.it("parameter-validation: vision, language, application and menu item", function()
		helpers.assert_eq(valid("llm_vision", "local|llava"), true)
		helpers.assert_eq(valid("llm_vision", "Not A Backend"), false)
		helpers.assert_eq(valid("llm_language", "fr", { translation_valid = true }), true)
		helpers.assert_eq(valid("llm_language", "fr", { translation_valid = false }), false)
		helpers.assert_eq(valid("app", "firefox"), true)
		helpers.assert_eq(valid("app", " firefox"), false)
		local driver, asked = ports({ menu_item = true })
		helpers.assert_eq(Validation.validate("menu_item", "row:on", driver), true)
		helpers.assert_eq(asked[2], { "menu_item", "row:on" })
		helpers.assert_eq(valid("menu_item", "https://not.a.row", { menu_item = false }), false)
	end)

	helpers.it("parameter-validation: a program is a POSIX program value", function()
		local posix = '{"version":1,"executable":"/usr/bin/env","arguments":[]}'
		helpers.assert_eq(valid("program", posix), true)
		helpers.assert_eq(valid("program", '{"version":1,"executable":"C:\\\\x.exe","arguments":[]}'), false)
		helpers.assert_eq(valid("program", "https://example.com"), false)
	end)

	helpers.it("parameter-validation: a user action value is judged by its own parser", function()
		helpers.assert_eq(valid("path", "/home/me/file"), true)
		helpers.assert_eq(valid("path", "relative/file"), false)
		helpers.assert_eq(valid("path", "https://example.com"), false)
	end)

	helpers.it("parameter-validation: web addresses and search addresses", function()
		helpers.assert_eq(valid("url", "https://example.com"), true)
		helpers.assert_eq(valid("url", "http://example.com/%s%s"), true)
		for _, value in ipairs({ "ftp://example.com", "https://", "https://a b", "see https://x", 4, false }) do
			helpers.assert_eq(valid("url", value), false, tostring(value))
		end
		helpers.assert_eq(valid("search_url", "https://x/?q=%s"), true)
		helpers.assert_eq(valid("search_url", "https://x/"), false, "no placeholder")
		helpers.assert_eq(valid("search_url", "https://x/?q=%s&r=%s"), false, "two placeholders")
		helpers.assert_eq(valid("search_url", "ftp://x/?q=%s"), false)
	end)

	helpers.it("parameter-validation: an unknown kind is handed to the driver to raise", function()
		local driver, asked = ports({ unknown = "raised" })
		helpers.assert_eq(Validation.validate("mystery", "https://x", driver), "raised")
		helpers.assert_eq(asked[2], { "unknown", "mystery" })
		helpers.assert_eq(valid("mystery", "not a url"), false)
	end)

end)

helpers.describe("action parameter validation: layouts", function()
	helpers.it("parameter-validation: an emulated layout is named by its id, None included", function()
		for value, verdict in pairs({ none = true, bepo = true, ergopti = true, ["Bépo"] = false, ["1a"] = false,
			["../x"] = false, [""] = false }) do
			helpers.assert_eq(valid("emulated_layout", value), verdict, value)
		end
		helpers.assert_eq(valid("emulated_layout", nil), false)
	end)
end)
