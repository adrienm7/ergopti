--- tests/unit/menu/engine/test_wrap_preferences_mut.lua

--- ==============================================================================
--- MODULE: Wrap Preference Projection And Planning
--- DESCRIPTION:
--- What a source document projects, which keys are taken or reported outdated,
--- and the exact writer operations planned for a new snapshot.
--- ==============================================================================

local helpers = require("tests.helpers")
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")

--- The module over a leaf-row writer whose prepare records its operations.
local Wrap = require("menu.engine.wrap_preferences")

--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end


--- Runs Wrap.prepare and answers the operations it planned.
local function plan(content, flat)
	local real, seen = LeafRows.prepare, nil
	LeafRows.prepare = function(source, operations)
		helpers.assert_eq(source, content)
		seen = operations
		return "rows"
	end
	local ok, result = pcall(Wrap.prepare, content, flat)
	LeafRows.prepare = real
	if not ok then error(result, 0) end
	if seen then helpers.assert_eq(result, "rows") else helpers.assert_eq(result, {}) end
	return seen
end

local function refused(content, flat, text)
	local ok, err = pcall(plan, content, flat)
	helpers.assert_eq(ok, false, text)
	assert_message(err, text)
end

--- Projects a source and records the take and outdated calls.
local function project(content)
	local document, shapes = LeafRows.decode_source(content)
	local taken, stale = {}, {}
	local flat = Wrap.project(document, shapes, function(...) taken[#taken + 1] = table.concat({ ... }, ".") end,
		function(path, reason) stale[#stale + 1] = { table.concat(path, "."), reason } end)
	local function sorted(list, key)
		table.sort(list, function(a, b) return (key and a[1] or a) < (key and b[1] or b) end)
		return list
	end
	return flat, sorted(taken), sorted(stale, true)
end

local function states_op(symbol, value)
	return { path = { "shortcuts", "wrap_symbols", "states", symbol }, value = value }
end

local function pair_list(list)
	local out = {}
	for index, pair in ipairs(list) do out[index] = { pair.left, pair.right, pair.note } end
	return out
end

local CUSTOM_OP_PATH = { "shortcuts", "wrap_symbols", "custom" }





-- =================================
-- =================================
-- ======= 1/ Projection ===========
-- =================================
-- =================================

helpers.describe("wrap preferences: projection", function()
	helpers.it("names its two publication locations", function()
		helpers.assert_eq(Wrap.locations, {
			wrap_symbol_states = { sec = "shortcuts", key = "wrap_symbols.states" },
			custom_wrap_symbols = { sec = "shortcuts", key = "wrap_symbols.custom" },
		})
	end)

	helpers.it("projects nothing from an absent section", function()
		for _, content in ipairs({ "", "[shortcuts]\nother = 1\n" }) do
			local flat, taken, stale = project(content)
			helpers.assert_eq({ flat, taken, stale }, { {}, {}, {} })
		end
		helpers.assert_eq(Wrap.project(LeafRows.decode_source("")), {})
	end)

	helpers.it("requires the receipt of the same document", function()
		local document = LeafRows.decode_source("")
		local _, shapes = LeafRows.decode_source("")
		local ok, err = pcall(Wrap.project, document, shapes)
		helpers.assert_eq(ok, false)
		assert_message(err, "Wrap preferences need their exact source receipt")
		ok = pcall(Wrap.project, document, nil)
		helpers.assert_eq(ok, false)
	end)

	helpers.it("reports a container that is not a dictionary", function()
		for _, content in ipairs({ "shortcuts = 3\n", "shortcuts = []\n", "[shortcuts]\nwrap_symbols = []\n",
			"[shortcuts]\nwrap_symbols = \"x\"\n" }) do
			local flat, taken, stale = project(content)
			helpers.assert_eq(flat, {}, content)
			helpers.assert_eq(taken, {}, content)
			helpers.assert_eq(stale, { { "shortcuts.wrap_symbols", "Wrap preferences require a dictionary" } }, content)
		end
	end)

	helpers.it("takes typed choices and reports the others", function()
		local flat, taken, stale = project(
			"[shortcuts.wrap_symbols.states]\n\"(\" = true\n\"[\" = false\n\"{\" = 1\n\"\" = true\n")
		helpers.assert_eq(flat, { wrap_symbol_states = { ["("] = true, ["["] = false } })
		helpers.assert_eq(taken, { "shortcuts.wrap_symbols.states.(", "shortcuts.wrap_symbols.states.[" })
		helpers.assert_eq(stale, {
			{ "shortcuts.wrap_symbols.states.", "Wrap symbol choices require strict booleans" },
			{ "shortcuts.wrap_symbols.states.{", "Wrap symbol choices require strict booleans" },
		})
	end)

	helpers.it("takes an empty choice table itself", function()
		local flat, taken = project("[shortcuts.wrap_symbols.states]\n")
		helpers.assert_eq(flat, { wrap_symbol_states = {} })
		helpers.assert_eq(taken, { "shortcuts.wrap_symbols.states" })
		local _, filled = project("[shortcuts.wrap_symbols.states]\na = true\n")
		helpers.assert_eq(filled, { "shortcuts.wrap_symbols.states.a" })
	end)

	helpers.it("reports wrong choice or custom shapes and unknown fields", function()
		local flat, taken, stale = project("[shortcuts.wrap_symbols]\nstates = [1]\ncustom = 2\nfuture = 1\n")
		helpers.assert_eq(flat, {})
		helpers.assert_eq(taken, {})
		helpers.assert_eq(stale, {
			{ "shortcuts.wrap_symbols.custom", "Custom Wrap symbols require an ordered pair array" },
			{ "shortcuts.wrap_symbols.future", "No Wrap preference of this build declares this field" },
			{ "shortcuts.wrap_symbols.states", "Wrap symbol choices require a dictionary" },
		})
	end)

	helpers.it("takes a detached custom pair array", function()
		local content = "[shortcuts.wrap_symbols]\ncustom = [ { left = \"(\", right = \")\", note = 1 } ]\n"
		local document, shapes = LeafRows.decode_source(content)
		local taken = {}
		local flat = Wrap.project(document, shapes, function(...) taken[#taken + 1] = table.concat({ ... }, ".") end)
		helpers.assert_eq(taken, { "shortcuts.wrap_symbols.custom" })
		helpers.assert_eq(pair_list(flat.custom_wrap_symbols), { { "(", ")", 1 } })
		helpers.assert_true(flat.custom_wrap_symbols ~= document.shortcuts.wrap_symbols.custom)
		helpers.assert_eq(Wrap.project(LeafRows.decode_source("[shortcuts.wrap_symbols]\ncustom = []\n")),
			{ custom_wrap_symbols = {} })
	end)
end)

helpers.describe("wrap preferences: projection", function()
	helpers.it("refuses custom arrays with a malformed pair", function()
		for _, custom in ipairs({ "[1]", "[[\"a\", \"b\"]]", "[{ left = \"ab\", right = \")\" }]",
			"[{ left = \"(\", right = \"\" }]", "[{ right = \")\" }]", "[{ left = \"(\" }]", "{}" }) do
			local flat, taken, stale = project("[shortcuts.wrap_symbols]\ncustom = " .. custom .. "\n")
			helpers.assert_eq(flat, {}, custom)
			helpers.assert_eq(taken, {}, custom)
			helpers.assert_eq(#stale, 1, custom)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Planning =============
-- =================================
-- =================================

local HEAD = "[shortcuts.wrap_symbols]\n"
local PAIRS = HEAD .. "custom = [ { left = \"(\", right = \")\", note = 1 }, { left = \"<\", right = \">\", note = 2 } ]\n"

helpers.describe("wrap preferences: planning choices", function()

	helpers.it("plans nothing when the snapshot holds no wrap field", function()
		helpers.assert_nil(plan(PAIRS, {}))
	end)

	helpers.it("validates the desired values", function()
		refused("", { wrap_symbol_states = 3 }, "Wrap symbol choices must be a dictionary")
		for _, states in ipairs({ { a = 1 }, { [""] = true }, { true } }) do
			refused("", { wrap_symbol_states = states }, "Wrap symbol choices need strict booleans")
		end
		refused("", { custom_wrap_symbols = "x" }, "Custom Wrap symbols must be an ordered array")
		for _, custom in ipairs({ { 1 }, { { left = "ab", right = ")" } }, { { left = "(", right = "" } },
			{ x = { left = "(", right = ")" } }, { [0] = { left = "(", right = ")" } },
			{ [1.5] = { left = "(", right = ")" } } }) do
			refused("", { custom_wrap_symbols = custom }, "Custom Wrap symbols require ordered pairs of single characters")
		end
		refused("", { custom_wrap_symbols = { [2] = { left = "(", right = ")" } } }, "Custom Wrap symbols require dense slots")
	end)

	helpers.it("refuses a source that does not decode", function()
		refused("[shortcuts\n", { wrap_symbol_states = { a = true } }, "Wrap preference source must decode")
	end)

	helpers.it("sets every desired choice and deletes dropped typed ones only", function()
		local content = HEAD .. "states = { a = true, b = false, c = 3 }\n"
		local operations = plan(content, { wrap_symbol_states = { a = false } })
		helpers.assert_eq(operations, {
			states_op("a", false),
			{ path = { "shortcuts", "wrap_symbols", "states", "b" }, delete = true },
		})
		helpers.assert_eq(plan("", { wrap_symbol_states = { z = true } }), { states_op("z", true) })
		helpers.assert_eq(plan(HEAD, { wrap_symbol_states = { z = false } }), { states_op("z", false) })
		helpers.assert_eq(plan("", { wrap_symbol_states = {} }), {})
	end)

	helpers.it("refuses to overwrite an obsolete leaf or container", function()
		refused(HEAD .. "states = { a = 3 }\n", { wrap_symbol_states = { a = true } },
			"Wrap state leaf is obsolete; explicit cleanup is required")
		refused(HEAD .. "states = 3\n", { wrap_symbol_states = { a = true } }, "Wrap state container is obsolete; explicit cleanup is required")
		helpers.assert_eq(plan(HEAD .. "states = 3\n", { wrap_symbol_states = {} }), {})
	end)

	helpers.it("keeps an obsolete section unless new choices collide with it", function()
		local content = "shortcuts = 3\n"
		helpers.assert_nil(plan(content, { wrap_symbol_states = {}, custom_wrap_symbols = {} }))
		helpers.assert_nil(plan(content, { wrap_symbol_states = {} }))
		helpers.assert_nil(plan(content, { custom_wrap_symbols = {} }))
		refused(content, { wrap_symbol_states = { a = true } }, "Wrap source container is obsolete; explicit cleanup is required")
		refused(content, { custom_wrap_symbols = { { left = "(", right = ")" } } }, "Wrap source container is obsolete; explicit cleanup is required")
		refused(content, { wrap_symbol_states = {}, custom_wrap_symbols = { { left = "(", right = ")" } } },
			"Wrap source container is obsolete; explicit cleanup is required")
	end)
end)

local function flat_of(content)
	return Wrap.project(LeafRows.decode_source(content))
end

helpers.describe("wrap preferences: planning custom pairs", function()
	helpers.it("plans nothing for the unchanged projected array", function()
		helpers.assert_eq(plan(PAIRS, { custom_wrap_symbols = flat_of(PAIRS).custom_wrap_symbols }), {})
		helpers.assert_eq(plan(PAIRS, { custom_wrap_symbols = { { left = "(", right = ")" }, { left = "<", right = ">" } } }), {})
	end)

	helpers.it("keeps source fields of reordered and removed pairs", function()
		local flat = flat_of(PAIRS)
		local first, second = flat.custom_wrap_symbols[1], flat.custom_wrap_symbols[2]
		local operations = plan(PAIRS, { custom_wrap_symbols = { second, first } })
		helpers.assert_eq(#operations, 1)
		helpers.assert_eq(operations[1].path, CUSTOM_OP_PATH)
		helpers.assert_eq(pair_list(operations[1].value), { { "<", ">", 2 }, { "(", ")", 1 } })
		operations = plan(PAIRS, { custom_wrap_symbols = { { left = "<", right = ">" }, { left = "a", right = "b", note = 9 } } })
		helpers.assert_eq(pair_list(operations[1].value), { { "<", ">", 2 }, { "a", "b", 9 } })
	end)

	helpers.it("deletes an emptied array and creates an absent one", function()
		helpers.assert_eq(plan(PAIRS, { custom_wrap_symbols = {} }), { { path = CUSTOM_OP_PATH, delete = true } })
		helpers.assert_eq(plan(HEAD, { custom_wrap_symbols = {} }), {})
		local operations = plan("", { custom_wrap_symbols = { { left = "a", right = "b" } } })
		helpers.assert_eq(operations, { { path = CUSTOM_OP_PATH, value = { { left = "a", right = "b" } } } })
	end)

	helpers.it("keeps an obsolete array unless new pairs collide", function()
		local content = HEAD .. "custom = 3\n"
		helpers.assert_eq(plan(content, { custom_wrap_symbols = {} }), {})
		refused(content, { custom_wrap_symbols = { { left = "a", right = "b" } } }, "Custom Wrap source is obsolete; explicit cleanup is required")
	end)

	helpers.it("treats equal left or right alone as another pair", function()
		local operations = plan(PAIRS, { custom_wrap_symbols = { { left = "(", right = "]" }, { left = "[", right = ">" } } })
		helpers.assert_eq(pair_list(operations[1].value), { { "(", "]" }, { "[", ">" } })
	end)

	helpers.it("matches duplicates once each and refuses an ambiguous new pair", function()
		local twins = HEAD .. "custom = [ { left = \"a\", right = \"b\", note = 1 }, { left = \"a\", right = \"b\", note = 2 } ]\n"
		refused(twins, { custom_wrap_symbols = { { left = "a", right = "b" } } }, "Custom Wrap pair has ambiguous source ownership")
		local flat = flat_of(twins)
		local operations = plan(twins, { custom_wrap_symbols = { flat.custom_wrap_symbols[2], { left = "a", right = "b" } } })
		helpers.assert_eq(pair_list(operations[1].value), { { "a", "b", 2 }, { "a", "b", 1 } })
		refused(twins, { custom_wrap_symbols = { flat.custom_wrap_symbols[1], flat.custom_wrap_symbols[1] } },
			"Custom Wrap source identity is no longer owned")
	end)

	helpers.it("refuses an origin pair whose identity was edited", function()
		for _, field in ipairs({ "left", "right" }) do
			local pair = flat_of(PAIRS).custom_wrap_symbols[1]
			pair[field] = "z"
			refused(PAIRS, { custom_wrap_symbols = { pair } }, "Custom Wrap source identity is no longer owned")
		end
	end)

	helpers.it("accepts origins from another snapshot whose identities are unchanged", function()
		local older = PAIRS .. "[other]\nx = 1\n"
		local flat = flat_of(older)
		local operations = plan(PAIRS, { custom_wrap_symbols = { flat.custom_wrap_symbols[2] } })
		helpers.assert_eq(pair_list(operations[1].value), { { "<", ">", 2 } })
	end)

	helpers.it("refuses origins from a snapshot whose pairs differ", function()
		local older = flat_of(PAIRS).custom_wrap_symbols
		for _, content in ipairs({
			HEAD .. "custom = [ { left = \"(\", right = \")\" } ]\n",
			HEAD .. "custom = [ { left = \"(\", right = \")\" }, { left = \"<\", right = \"]\" } ]\n",
			HEAD .. "custom = [ { left = \"(\", right = \")\" }, { left = \"[\", right = \">\" } ]\n",
		}) do
			local ok, err = pcall(plan, content, { custom_wrap_symbols = { older[1] } })
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:match(": Custom Wrap source changed; reload before retrying$") ~= nil
				or err:match(": Custom Wrap source identities changed; reload before retrying$") ~= nil, err)
		end
		refused(HEAD, { custom_wrap_symbols = { older[1] } }, "Custom Wrap source changed; reload before retrying")
		refused(HEAD .. "custom = [ { left = \"(\", right = \")\" } ]\n", { custom_wrap_symbols = { older[1] } },
			"Custom Wrap source changed; reload before retrying")
		refused(HEAD .. "custom = [ { left = \"(\", right = \")\" }, { left = \"[\", right = \">\" } ]\n",
			{ custom_wrap_symbols = { older[1] } }, "Custom Wrap source identities changed; reload before retrying")
	end)
end)

helpers.describe("wrap preferences: planning custom pairs", function()
	helpers.it("treats a pair read from another key as a new pair", function()
		local content = "[shortcuts.wrap_symbols]\nother = [ { left = \"q\", right = \"r\", note = 5 } ]\n"
		local document = LeafRows.decode_source(content)
		local foreign = LeafRows.clone_value(document.shortcuts.wrap_symbols.other[1])
		local operations = plan(content, { custom_wrap_symbols = { foreign } })
		helpers.assert_eq(pair_list(operations[1].value), { { "q", "r", 5 } })
	end)

	helpers.it("plans both fields together and returns the real writer rows", function()
		local rows = Wrap.prepare("", { wrap_symbol_states = { a = true } })
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq({ rows[1].section, rows[1].key, rows[1].value }, { "shortcuts.wrap_symbols.states", "a", true })
		local operations = plan("", { wrap_symbol_states = { a = true }, custom_wrap_symbols = { { left = "a", right = "b" } } })
		helpers.assert_eq(#operations, 2)
	end)
end)
