--- tests/unit/hotstrings/engine/expander/catalogue_index/test_field_run_listing.lua

--- ==============================================================================
--- MODULE: Field Run Candidate Bounds
--- DESCRIPTION:
--- The edges of the list the field run types from: trigger length, what the
--- replacement may hold, and which section switches it off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local STAR = World.STAR

--- A shipped, enabled file group and the context to register into it.
local function shipped(w, name, order)
	w.state.groups[name] = { enabled = true, kind = "toml", path = "/bundle/" .. name .. ".toml",
		group_order = order }
	w.registry.set_group_context(name)
end

local function candidates(w)
	w.registry.sort_mappings()
	local out = {}
	for _, row in ipairs(w.registry.field_run_candidates()) do out[#out + 1] = row.trigger end
	table.sort(out)
	return out
end

local function add(w, trigger, output, section)
	w.registry.add(trigger, output, { is_word = true, is_case_sensitive = true,
		is_case_sensitive_strict = true, section = section })
end

helpers.describe("field run candidates", function()
	helpers.it("takes triggers of up to twelve letters", function()
		World.with(nil, function(w)
			shipped(w, "a", 1)
			add(w, "abcdefghijkl", "twelve")
			add(w, "abcdefghijklm", "thirteen")
			helpers.assert_eq(candidates(w), { "abcdefghijkl" })
		end)
	end)

	helpers.it("leaves out an empty replacement and one holding the magic key anywhere", function()
		World.with(nil, function(w)
			shipped(w, "a", 1)
			add(w, "empty", "")
			add(w, "first", STAR .. "x")
			add(w, "last", "x" .. STAR)
			add(w, "fine", "text")
			helpers.assert_eq(candidates(w), { "fine" })
		end)
	end)

	helpers.it("reads a punctuation magic key as that character, not as a pattern", function()
		World.with(nil, function(w)
			w.state.magic_key = "."
			shipped(w, "a", 1)
			add(w, "fine", "text")
			add(w, "dotted", "a.b")
			helpers.assert_eq(candidates(w), { "fine" })
		end)
	end)

	helpers.it("keeps the sections of two groups apart when their names run together", function()
		World.with(nil, function(w)
			w.registry.is_section_enabled = function(group, section)
				return not (group == "ab" and section == "c")
			end
			shipped(w, "a", 1)
			add(w, "one", "kept", "bc")
			shipped(w, "ab", 2)
			add(w, "two", "off", "c")
			helpers.assert_eq(candidates(w), { "one" })
		end)
	end)

	helpers.it("lists nothing for an ungrouped mapping", function()
		World.with(nil, function(w)
			add(w, "loose", "text")
			helpers.assert_eq(candidates(w), {})
		end)
	end)
end)

helpers.describe("registry terminator surface", function()
	helpers.it("offers the terminator calls under the registry's own name", function()
		World.with(nil, function(w)
			local Terminators = require("hotstrings.engine.expander.terminators")
			for _, name in ipairs({ "TERMINATOR_DEFS", "is_terminator", "terminator_is_consumed",
				"set_terminator_enabled", "set_terminators_enabled", "is_terminator_enabled",
				"set_terminators_consume", "is_terminator_consume", "get_terminator_defs",
				"validate_custom_terminator", "add_custom_terminator", "remove_custom_terminator" }) do
				helpers.assert_true(w.registry[name] ~= nil and w.registry[name] == Terminators[name], name)
			end
		end)
	end)
end)
