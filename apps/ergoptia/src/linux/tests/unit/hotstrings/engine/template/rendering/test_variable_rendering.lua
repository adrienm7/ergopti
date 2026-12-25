--- tests/unit/hotstrings/engine/template/rendering/test_variable_rendering.lua

--- ==============================================================================
--- MODULE: Hotstring Template Variable Rendering
--- DESCRIPTION:
--- What each variable and pipeline step types: the host of an address, drawn
--- and counted values, stored values, pasted and opened values.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local typed, of_clipboard = Probe.typed, Probe.of_clipboard

helpers.describe("template variables: values (hotstring-templates)", function()
	helpers.it("types the host of an address without user, password or port", function()
		helpers.assert_eq(of_clipboard("{domain}", "https://bob:pw@example.org:8080/x?y#z"), "example.org")
	end)

	helpers.it("asks for the clipboard history entry by its number", function()
		local asked = {}
		typed("{clipboard_history:3}", { provider = function(name, argument)
			asked[#asked + 1] = name .. "/" .. argument
			return "old"
		end })
		helpers.assert_eq(asked, { "clipboard_history/3" })
	end)

	helpers.it("draws the random texts and one of the listed options", function()
		local counting = 0
		local function ascending() counting = counting + 1; return counting end
		helpers.assert_eq(typed("{hex_id:4}", { secure_random = ascending }), "0123")
		counting = 0
		helpers.assert_eq(typed("{short_id:4}", { secure_random = ascending }), "2345")
		helpers.assert_eq(typed("{choose:a|b|c}"), "a")
		helpers.assert_eq(typed("{random_choice:a,b,c}", { random = function(_, high) return high end }), "c")
	end)

	helpers.it("shuffles a password so the guaranteed characters have no fixed place", function()
		helpers.assert_eq(typed("{password:8}"), "A2!aaaaa")
	end)

	helpers.it("writes the filler words, starting over past the last one", function()
		helpers.assert_eq(typed("{lorem:3}"), "Lorem ipsum dolor.")
		local text = typed("{lorem:36}")
		helpers.assert_eq(text:sub(-23), " consequat lorem ipsum.", text)
	end)

	helpers.it("reads a counter once and saves it once, however often it is typed", function()
		local reads = 0
		local result = Probe.render("{counter:n}-{counter:n}", { counter = function() reads = reads + 1; return reads end })
		helpers.assert_eq(result.ops[1].text, "1-1")
		helpers.assert_eq(reads, 1)
		helpers.assert_eq(#result.commits, 1)
	end)

	helpers.it("refuses a calculation that fails and a name never set", function()
		Probe.render_refused("{calc:1/0}", "calc_error")
		Probe.render_refused("{get:never}", "unset_variable")
	end)
end)

helpers.describe("template variables: pipelines (hotstring-templates)", function()
	helpers.it("reads a calculation with a dot until a filter rewrites it", function()
		helpers.assert_eq(typed("{calc:1234/1000|number:fr}"), "1,234")
		Probe.render_refused("{calc:1234/1000|replace:.,\\,|number}", "ambiguous_number")
	end)

	helpers.it("keeps a value a default would replace, and stores it for later", function()
		helpers.assert_eq(of_clipboard("{clipboard|default:x}", "c"), "c")
		helpers.assert_eq(of_clipboard("{clipboard|store:kept}{get:kept}", "v"), "vv")
	end)

	helpers.it("pastes a value, and nothing when it is empty", function()
		helpers.assert_eq(of_clipboard("{clipboard|paste}", "v"), "[paste v]")
		helpers.assert_eq(of_clipboard("a{clipboard|hide|paste}", "v"), "a")
	end)

	helpers.it("opens a value only when it is an http address", function()
		helpers.assert_eq(of_clipboard("{clipboard|open}", "https://example.org/"), "[open https://example.org/]")
		Probe.render_refused("{clipboard|open}", "bad_url", { provider = function() return "file:///etc" end })
	end)
end)
