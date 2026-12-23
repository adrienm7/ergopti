--- tests/unit/hotstrings/engine/template/test_choices.lua

--- ==============================================================================
--- MODULE: Template Choices And Category Draws (macOS)
--- DESCRIPTION:
--- An entry with several results in choose mode, `{random:#category}` and
--- `{palette:#category}` through the real registry and expander, with a palette that
--- records what it was asked to show: the trigger stays until a text is chosen, the
--- held key comes back when none is, and an empty category opens nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.template_world")

local ENTRIES = {
	{ id = "h1", trigger = "bjr", output = "Bonjour", category = "personal", category_label = "Yours" },
	{ id = "h2", trigger = "iban", output = "••••••", category = "personal", category_label = "Yours" },
}
local RECORDS = {
	h1 = { trigger = "bjr", output = "Bonjour", kind = "text" },
	h2 = { trigger = "iban", output = "FR76", kind = "text", is_private = true },
}

--- Runs a case with a palette that records what it was asked to show.
--- @param case function (world, asked)
--- @param opens boolean|nil False when the window cannot open.
local function with_palette(case, opens)
	local asked = {}
	local function ask(request) asked[#asked + 1] = request; return opens ~= false end
	local w = World.new()
	require("hotstrings.engine.template.runtime").set_palette(function()
		return { choose = ask, open = ask, catalogue = function() return ENTRIES, RECORDS end }
	end)
	case(w, asked)
end

helpers.describe("macOS template expansion: a choice and a category draw (template-choices)", function()
	helpers.it("(template-choices) the list opens with the trigger on screen, and the choice replaces it", function()
		with_palette(function(w, asked)
			w.add("hey", "Hello", { auto = true, alternatives = { "Hi {date:YYYY}", "Bye" } })
			w.type_text("x hey")
			helpers.assert_eq(w.view.screen, "x he", "the key that fired the entry is held")
			helpers.assert_eq(#w.view.replacements, 0)
			helpers.assert_eq(asked[1].lines, { "Hello", "Hi 2026", "Bye" })
			helpers.assert_eq(w.state.buffer, "", "what is typed next is another word")
			asked[1].chosen(2)
			helpers.assert_eq(w.view.screen, "x Hi 2026")
		end)
	end)

	helpers.it("(template-choices) closing the list types the held key back", function()
		with_palette(function(w, asked)
			w.add("hey", "Hello", { alternatives = { "Bye" } })
			w.type_text("x hey ")
			helpers.assert_eq(w.view.screen, "x hey")
			asked[1].cancelled()
			helpers.assert_eq(w.view.screen, "x hey ", "the line is what the user typed")
		end)
	end)

	helpers.it("(template-choices) a list that cannot open lets the key through", function()
		with_palette(function(w)
			w.add("hey", "Hello", { auto = true, alternatives = { "Bye" } })
			w.type_text("hey")
			helpers.assert_eq(w.view.screen, "hey")
		end, false)
	end)

	helpers.it("(template-choices) a chosen result that is refused leaves the trigger and types the held key", function()
		with_palette(function(w, asked)
			w.add("hey", "Hello", { auto = true, alternatives = { "{url}" } })
			w.fixture.desktop.run_osascript = function(_, done) done(false, "", "-1743") return function() end end
			w.type_text("hey")
			asked[1].chosen(2)
			w.fixture.timer.run_all()
			helpers.assert_eq(w.view.screen, "hey")
		end)
	end)
end)

helpers.describe("macOS template expansion: a hotstring of a category (template-choices)", function()
	helpers.it("(template-choices) a category draw types its hotstrings in turn, a private one as private", function()
		with_palette(function(w)
			w.add("rnd", "{random:#yours}", { auto = true })
			local seen = {}
			for _ = 1, 2 do
				w.type_text("rnd")
				seen[w.view.screen] = w.view.replacements[#w.view.replacements].private
				w.view.screen = ""
			end
			helpers.assert_eq(seen, { Bonjour = false, FR76 = true })
		end)
	end)

	helpers.it("(template-choices) the palette opens on the category, or says it holds nothing", function()
		with_palette(function(w, asked)
			w.add("pal", "{palette:#personal}", { auto = true })
			w.add("nop", "{palette:#nowhere}", { auto = true })
			w.type_text("pal")
			helpers.assert_eq(#asked[1].catalogue.entries, 2)
			asked[1].chosen(RECORDS.h1)
			helpers.assert_eq(w.view.screen, "Bonjour")
			w.view.screen = ""
			w.type_text("nop")
			helpers.assert_eq(w.view.screen, "nop")
			helpers.assert_eq(#asked, 1, "no empty window opens")
			helpers.assert_true(w.fixture.lines[#w.fixture.lines].text:find("empty_category", 1, true) ~= nil)
		end)
	end)
end)
