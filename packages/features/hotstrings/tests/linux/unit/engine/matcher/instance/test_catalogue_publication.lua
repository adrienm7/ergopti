--- tests/unit/hotstrings/engine/matcher/instance/test_catalogue_publication.lua

--- ==============================================================================
--- MODULE: Publishing a Catalogue (shared)
--- DESCRIPTION:
--- What a loaded catalogue holds: the entries refused, the casings and spacings
--- generated, their priority, and what the other features read about them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("hotstrings.engine.matcher")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, NBSP, NNBSP = Drive.auto, Drive.NBSP, Drive.NNBSP

local function types(catalogue, text)
	local result = Drive.type(Drive.engine(catalogue), text)
	return result and result.replacement or "nothing"
end

helpers.describe("shared.matcher: what a catalogue publishes", function()
	helpers.it("starts empty, with nothing typed", function()
		local engine = Engine.new()
		local state = engine:mapping_state()
		for _, name in ipairs({ "generation", "mappings", "entries", "buckets" }) do
			helpers.assert_eq(state[name], 0)
		end
		helpers.assert_eq(engine:hand_typed(), 0)
		helpers.assert_nil(engine:is_known_trigger("ab"))
	end)

	helpers.it("skips an entry without a trigger or a replacement text", function()
		local engine = Drive.engine({ auto("", "x"), auto(nil, "x"), auto("ab", nil), auto(7, "x"), auto("cd", "x") })
		helpers.assert_eq(engine:mapping_state().mappings, 1)
		helpers.assert_eq(engine:mapping_state().entries, 1)
	end)

	helpers.it("knows its triggers once loaded", function()
		local engine = Drive.engine({ auto("abc", "x"), auto("def", "y") })
		helpers.assert_eq(engine:is_known_trigger("abc"), true)
		helpers.assert_eq(engine:is_known_trigger("def"), true)
		helpers.assert_eq(engine:is_known_trigger("zzz"), false)
	end)

	helpers.it("gives an entry without a priority or a group the lowest and none", function()
		local strict = { is_case_sensitive_strict = true }
		local engine = Drive.engine({ auto("ab", "plain", strict),
			auto("ab", "ranked", { is_case_sensitive_strict = true, priority = 1 }) })
		helpers.assert_eq(Drive.type(engine, "ab").replacement, "ranked")
		local lone = Drive.engine({ auto("cd", "x", strict) })
		helpers.assert_eq(lone:opportunity_entries()[1].priority, 0)
		helpers.assert_eq(Drive.type(lone, "cd").group, "")
	end)

	helpers.it("marks as opaque an entry that does more than write text", function()
		local function opaque(fields)
			return Drive.engine({ auto("ab", "x", fields) }):opportunity_entries()[1].opaque
		end
		helpers.assert_eq(opaque({ is_case_sensitive = true }), false)
		helpers.assert_eq(opaque({ is_case_sensitive = true, has_key_tokens = true }), true)
		helpers.assert_eq(opaque({ is_case_sensitive = true, action = "open" }), true)
		helpers.assert_eq(opaque({ is_case_sensitive = true, template = {} }), true)
	end)
end)

helpers.describe("shared.matcher: the spellings a trigger is registered under", function()
	local literal = { is_case_sensitive = true }

	helpers.it("accepts a no-break space for a space inside a trigger", function()
		for _, space in ipairs({ NBSP, NNBSP }) do
			helpers.assert_eq(types({ auto("a b", "X", literal) }, "a" .. space .. "b"), "X")
		end
	end)

	helpers.it("keeps the leading space of a word guard as written", function()
		for _, lead in ipairs({ " ", NBSP, NNBSP }) do
			local engine = Drive.engine({ auto(lead .. "a b", "X", literal) })
			helpers.assert_eq(engine:mapping_state().entries, 1)
		end
	end)

	helpers.it("registers the shifted punctuation of a trigger whose title keeps it", function()
		helpers.assert_eq(types({ auto("a,", "x") }, "A" .. NNBSP .. ";"), "X")
	end)

	helpers.it("registers a caseless start once", function()
		local engine = Drive.engine({ auto("1,", "x") })
		local seen = {}
		for _, entry in ipairs(engine:opportunity_entries()) do
			helpers.assert_nil(seen[entry.trigger], "registered twice: " .. entry.trigger)
			seen[entry.trigger] = true
		end
		helpers.assert_true(seen["1,"])
	end)
end)
