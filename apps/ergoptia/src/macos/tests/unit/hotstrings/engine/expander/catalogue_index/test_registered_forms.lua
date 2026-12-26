--- tests/unit/hotstrings/engine/expander/catalogue_index/test_registered_forms.lua

--- ==============================================================================
--- MODULE: Registered Casing And Spacing Forms
--- DESCRIPTION:
--- The exact set of triggers one mapping registers: its casing family, the
--- non-breaking space forms and the semicolon aliases of a comma trigger.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local NBSP, NNBSP = "\u{00A0}", "\u{202F}"

--- Every registered "trigger>replacement", sorted.
local function forms(w)
	local out = {}
	for _, m in ipairs(w.state.mappings) do out[#out + 1] = m.trigger .. ">" .. m.repl end
	table.sort(out)
	return out
end

--- Asserts the exact forms one registration produces.
local function assert_forms(trigger, replacement, options, expected)
	World.with(nil, function(w)
		w.registry.add(trigger, replacement, options)
		table.sort(expected)
		helpers.assert_eq(forms(w), expected)
	end)
end

helpers.describe("casing forms", function()
	helpers.it("registers one entry that follows the typed casing for an instant trigger", function()
		World.with(nil, function(w)
			w.registry.add("Cd", "xyz", { auto_expand = true })
			helpers.assert_eq(forms(w), { "cd>xyz" })
			helpers.assert_eq(w.state.mappings[1].match_mode, "conform")
		end)
	end)

	helpers.it("registers lower, title and upper entries matched as written", function()
		World.with(nil, function(w)
			w.registry.add("cd", "xyz", {})
			helpers.assert_eq(forms(w), { "CD>XYZ", "Cd>Xyz", "cd>xyz" })
			for _, m in ipairs(w.state.mappings) do
				helpers.assert_eq(m.match_mode, "exact", m.trigger)
				helpers.assert_eq(m.plain_repl, m.repl, m.trigger)
			end
		end)
	end)

	helpers.it("types each casing of a key output with its own letters", function()
		World.with(nil, function(w)
			w.registry.add("cd", "xy{Left}", {})
			local plain = {}
			for _, m in ipairs(w.state.mappings) do plain[#plain + 1] = type(m.plain_repl) end
			helpers.assert_eq(plain, { "string", "string", "string" })
		end)
	end)

	helpers.it("keeps the written replacement for a trigger with no letters", function()
		assert_forms("12", "xyz", {}, { "12>xyz" })
	end)

	helpers.it("registers a strict or folding trigger once", function()
		assert_forms("Cd", "xyz", { is_case_sensitive = true }, { "Cd>xyz" })
		assert_forms("Cd", "xyz", { is_case_sensitive = true, is_case_sensitive_strict = true },
			{ "Cd>xyz" })
	end)
end)

helpers.describe("space forms", function()
	local strict = { is_case_sensitive = true, is_case_sensitive_strict = true }

	helpers.it("registers both non-breaking forms of an inner space", function()
		assert_forms("a b", "xyz", strict,
			{ "a b>xyz", "a" .. NBSP .. "b>xyz", "a" .. NNBSP .. "b>xyz" })
	end)

	for label, space in pairs({ plain = " ", ["non-breaking"] = NBSP, narrow = NNBSP }) do
		helpers.it("leaves a trigger that opens with a " .. label .. " space as written", function()
			local trigger = space .. "a b"
			assert_forms(trigger, "xyz", strict, { trigger .. ">xyz" })
		end)
	end
end)

helpers.describe("comma aliases", function()
	--- The aliases of ",a": ";" alone, then ";" and ":" after either shifted space.
	local function aliases_of(trigger_family, extra)
		local expected = {}
		for _, form in ipairs(trigger_family) do expected[#expected + 1] = form end
		for _, form in ipairs({ ";a>Xyz", ";A>XYZ" }) do expected[#expected + 1] = form end
		for _, space in ipairs({ NBSP, NNBSP }) do
			for _, mark in ipairs({ ";", ":" }) do
				expected[#expected + 1] = space .. mark .. "a>Xyz"
				expected[#expected + 1] = space .. mark .. "A>XYZ"
			end
		end
		for _, form in ipairs(extra or {}) do expected[#expected + 1] = form end
		return expected
	end

	helpers.it("registers every shifted form of a comma trigger", function()
		assert_forms(",a", "xyz", { is_case_sensitive = true }, aliases_of({ ",a>xyz" }))
	end)

	helpers.it("gives a comma trigger with no letters the title replacement only", function()
		World.with(nil, function(w)
			w.registry.add(",1", "xyz", {})
			local by = {}
			for _, m in ipairs(w.state.mappings) do by[m.trigger] = m.repl end
			helpers.assert_eq(by[";1"], "Xyz")
			helpers.assert_eq(by[NBSP .. ";1"], "Xyz")
			helpers.assert_eq(by[NNBSP .. ":1"], "Xyz")
		end)
	end)

	helpers.it("registers a lone comma without aliases", function()
		assert_forms(",", "xyz", { is_case_sensitive = true }, { ",>xyz" })
	end)
end)
