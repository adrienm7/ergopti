--- tests/unit/hotstrings/engine/expander/output/test_longer_over_output.lua

--- ==============================================================================
--- MODULE: A Longer Hotstring Over a Shorter One, Its Output
--- DESCRIPTION:
--- How much a longer hotstring erases over the text of a shorter one, on an end
--- character or in an ignored window, which outputs it may not rewrite, and what
--- a template tells the statistics about the end character it types back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")
local Fixture = require("tests.support.template_fixture")

--- A world where « ab » fired while a longer hotstring was still possible.
local function over(trigger, output, flags, body)
	World.with(nil, function(w)
		w.add("ab", "X", { auto_expand = true })
		w.add(trigger, output, flags)
		body(w)
	end)
end

helpers.describe("a longer hotstring over a shorter one", function()
	helpers.it("erases what the shorter one wrote, and the held key in an ignored window", function()
		for ignored, erased in pairs({ [false] = 1, [true] = 2 }) do
			over("abc", "long", { auto_expand = true }, function(w)
				w.type("abc", ignored)
				helpers.assert_eq(w.typed[#w.typed], "long")
				helpers.assert_eq(w.erased[#w.erased], erased, tostring(ignored))
			end)
		end
	end)

	helpers.it("erases exactly what is on screen on an end character", function()
		over("abc", "long", {}, function(w)
			w.type("abc ")
			helpers.assert_eq(w.typed[#w.typed], "long")
			helpers.assert_eq(w.erased[#w.erased], 2)
		end)
	end)

	helpers.it("types a key output that starts where the shorter one did", function()
		over("abc", "L{Left}", {}, function(w)
			helpers.assert_eq(w.type("abc "), true)
			helpers.assert_eq(w.tokens, 1)
		end)
	end)

	helpers.it("never rewrites earlier letters in front of a key output", function()
		over("abcd", "L{Left}", { auto_expand = true }, function(w)
			w.add("qXc", "Z", { auto_expand = true, is_case_sensitive = true })
			w.type("qabc")
			helpers.assert_eq(w.state.buffer, "Z")
			local replacements = #w.typed
			helpers.assert_eq(w.type("d"), false)
			helpers.assert_eq(#w.typed, replacements)
			helpers.assert_eq(w.tokens, 0)
		end)
	end)

	helpers.it("gives a protected word its letters back in an ignored window", function()
		for ignored, erased in pairs({ [false] = 1, [true] = 2 }) do
			over("abc", "abc", { auto_expand = true, final_result = true }, function(w)
				w.type("abc", ignored)
				helpers.assert_eq(w.typed[#w.typed], "abc", tostring(ignored))
				helpers.assert_eq(w.erased[#w.erased], erased, tostring(ignored))
			end)
		end
	end)
end)

helpers.describe("a protected word whose letters come back", function()
	helpers.it("forgets the context the prediction read before them", function()
		Ledger.with(function(w)
			w.add("ab", "X", { auto_expand = true })
			w.add("abc", "abc", { auto_expand = true, final_result = true })
			helpers.assert_eq(w.type("ab"), true)
			local before = Ledger.count(w, "context_reset")
			helpers.assert_eq(w.type("c"), true)
			helpers.assert_eq(w.typed[#w.typed], "abc")
			helpers.assert_eq(Ledger.count(w, "context_reset"), before + 1)
		end)
	end)
end)

helpers.describe("expansion records", function()
	helpers.it("keeps no Backspace record once a final output emptied the text", function()
		World.with(nil, function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "xyz", { final_result = true })
			helpers.assert_eq(w.type("ab "), true)
			helpers.assert_eq(w.state.buffer, "")
			helpers.assert_nil(w.state.undoable)
		end)
	end)

	helpers.it("records the end character a template types back", function()
		World.with(nil, function(w)
			local Runtime = require("hotstrings.engine.template.runtime")
			local fixture = Fixture.build(helpers, {})
			Runtime.install(fixture.executor)
			local admitted = require("hotstrings.engine.template.entry").admit(fixture.engine,
				{ output = "{date:YYYY}", template = true }, { os = "macos", executor = true })
			w.add("td", "{date:YYYY}", { template = admitted.template })
			w.state.buffer = "td "
			helpers.assert_eq(w.expander.try_terminator_expand(w.state.mappings[1], " ", 1, false), true)
			local recorded = w.metrics[1]
			helpers.assert_eq(recorded[1], "synthetic")
			helpers.assert_eq(recorded[2], " ")
		end)
	end)
end)
