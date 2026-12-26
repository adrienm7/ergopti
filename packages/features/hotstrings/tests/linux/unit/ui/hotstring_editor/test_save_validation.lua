--- tests/unit/hotstrings/ui/hotstring_editor/test_save_validation.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Save Validation (Linux)
--- DESCRIPTION:
--- The page is the least trusted input: a model with any part out of shape
--- leaves the personal file exactly as it was, and a sound one reaches the
--- writer field for field.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

local entry, model = World.entry, World.model

local function with_order(order)
	local m = model()
	m.sections_order = order
	return m
end

local function with_entries(entries)
	local m = model()
	m.sections.english.entries = entries
	return m
end

local function with_section(section)
	local m = model()
	m.sections.english = section
	return m
end

--- Each model out of shape, by what is wrong with it.
local function invalid_models()
	local cases = {
		["no sections"] = { sections_order = {} },
		["no order"] = { sections = {} },
		["a named order key"] = with_order({ "english", x = "english" }),
		["a fractional order key"] = with_order({ "english", [1.5] = "english" }),
		["an order key zero"] = with_order({ [0] = "english", "english" }),
		["a gap in the order"] = with_order({ "english", [5] = "english" }),
		["a section listed twice"] = with_order({ "english", "english" }),
		["a name that is no text"] = { sections_order = { 4 }, sections = { [4] = model().sections.english } },
		["an empty name"] = { sections_order = { "" }, sections = { [""] = model().sections.english } },
		["a listed section missing"] = with_order({ "english", "ghost" }),
		["a section that is no table"] = with_section("x"),
		["a description that is no text"] = with_section({ description = 1, entries = {} }),
		["entries that are no list"] = with_section({ description = "d", entries = "x" }),
		["a named entry key"] = with_entries({ entry(), x = entry() }),
		["a fractional entry key"] = with_entries({ entry(), [1.5] = entry() }),
		["an entry key zero"] = with_entries({ [0] = entry(), entry() }),
		["a gap in the entries"] = with_entries({ entry(), [5] = entry() }),
		["an entry that is no table"] = with_entries({ "x" }),
		["an entry that is a number"] = with_entries({ 5 }),
		["a trigger that is no text"] = with_entries({ entry({ trigger = 3 }) }),
		["an empty trigger"] = with_entries({ entry({ trigger = "" }) }),
		["an output that is no text"] = with_entries({ entry({ output = 3 }) }),
		["a template that is no switch"] = with_entries({ entry({ template = "yes" }) }),
		["a priority out of range"] = with_entries({ entry({ priority = 101 }) }),
		["a priority that is a text"] = with_entries({ entry({ priority = "5" }) }),
		["a section that is not listed"] = { sections_order = {}, sections = model().sections },
		["an identity that is no text"] = with_entries({ entry({ origin_id = 4 }) }),
		["an identity used twice"] = with_entries({ entry({ origin_id = "new:1" }), entry({ origin_id = "new:1" }) }),
		["an unknown row identity"] = with_entries({ entry({ origin_id = "row:9" }) }),
		["a new identity with a prefix"] = with_entries({ entry({ origin_id = "xnew:1" }) }),
		["a new identity with a suffix"] = with_entries({ entry({ origin_id = "new:1x" }) }),
		["a new identity without a number"] = with_entries({ entry({ origin_id = "new:" }) }),
	}
	for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "final_result", "is_case_sensitive_strict" }) do
		cases[flag .. " that is no switch"] = with_entries({ entry({ [flag] = "true" }) })
	end
	return cases
end

helpers.describe("hotstring editor refuses a model out of shape", function()
	helpers.it("writes nothing and says so for each of them", function()
		for label, data in pairs(invalid_models()) do
			World.with(function(w)
				helpers.assert_true(w.ready())
				helpers.assert_eq(w.save(data), { saved = false }, label)
				helpers.assert_eq(w.writes, {}, label)
				helpers.assert_eq(w.read(), World.SOURCE, label)
				helpers.assert_eq(w.reloads, 0, label)
			end)
		end
	end)

	helpers.it("names an incomplete model", function()
		World.with(function(w)
			helpers.assert_true(w.ready())
			w.send("save", "not a model")
			helpers.assert_true(w.logged("error bridge.hsEditor Save rejected: the section model is incomplete."))
		end)
	end)
end)

helpers.describe("hotstring editor hands a sound model to the writer", function()
	helpers.it("keeps every field and the identity of its rows", function()
		World.with(function(w)
			w.on_write = function() return true, nil, "committed" end
			helpers.assert_true(w.ready())
			local row = entry({ origin_id = "row:1", trigger = "new", template = true, alternatives = { "b" },
				pick = "random", priority = 0, action = "select_all", workflow = "w", erase_trigger = false,
				enabled = false, auto_expand = true, is_case_sensitive = true, final_result = true,
				is_case_sensitive_strict = true })
			local fresh = entry({ origin_id = "new:12", priority = 100, template = false, is_word = false })
			helpers.assert_eq(w.save(model({ row, fresh, entry({ trigger = "mutated" }) })), { saved = true })
			local entries = w.writes[1].sections.english.entries
			helpers.assert_eq(entries[1], { _origin = { section = "english", trigger = "old" }, _identity_new = false,
				trigger = "new", output = "alphabet", is_word = true, auto_expand = true, is_case_sensitive = true,
				final_result = true, is_case_sensitive_strict = true, template = true, alternatives = { "b" },
				pick = "random", priority = 0, action = "select_all", workflow = "w", erase_trigger = false,
				enabled = false })
			helpers.assert_eq(entries[2], { _identity_new = true, trigger = "abc", output = "alphabet",
				is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false,
				is_case_sensitive_strict = false, template = false, priority = 100, enabled = true })
			helpers.assert_eq(entries[3].trigger, "mutated", "no word is reserved")
			helpers.assert_eq(entries[3]._origin, nil)
			helpers.assert_eq(entries[3]._identity_new, false)
			helpers.assert_eq(w.writes[1].sections.english.description, "English")
			helpers.assert_eq(w.writes[1].meta, { description = "Personal" })
		end)
	end)
end)

--- Saves over a projection whose file-level tuning is `meta`.
--- @return table The meta handed to the writer.
local function saved_meta(meta)
	local seen
	World.with(function(w)
		local parse = w.reader.parse_text
		w.reader.parse_text = function(content)
			local projection = parse(content)
			projection.meta = meta
			return projection, true
		end
		w.on_write = function() return true, nil, "committed" end
		helpers.assert_true(w.ready())
		helpers.assert_eq(w.save(), { saved = true })
		seen = w.writes[1].meta
	end)
	return seen
end

helpers.describe("hotstring editor keeps the file's own tuning", function()
	helpers.it("carries the typed values over a save", function()
		helpers.assert_eq(saved_meta({ delay = 0.5, color = "#fff", show_tooltip = false, priority = 7,
			section_delays = { a = 1, b = "x" } }), { description = "Personal", delay = 0.5, color = "#fff",
			show_tooltip = false, priority = 7, section_delays = { a = 1 } })
	end)

	helpers.it("drops values of another type", function()
		helpers.assert_eq(saved_meta({ delay = "1", color = 2, show_tooltip = "no", priority = "3",
			section_delays = "x" }), { description = "Personal" })
		helpers.assert_eq(saved_meta({ section_delays = { a = "x" } }), { description = "Personal" })
	end)
end)
