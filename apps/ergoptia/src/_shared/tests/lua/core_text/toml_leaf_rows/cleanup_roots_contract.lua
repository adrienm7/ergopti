--- _shared/tests/lua/core_text/toml_leaf_rows/cleanup_roots_contract.lua

--- ==============================================================================
--- MODULE: TOML Cleanup Roots Contract
--- DESCRIPTION:
--- Pins _shared/core/text/engine/toml_codec/cleanup_roots.lua: which roots a
--- scan names, the exact bytes a whole-root removal leaves, and every refusal.
---
--- HOW THE PROOF REFUSALS ARE REACHED:
--- The decoder ignores the text before a lone carriage return, while the
--- physical scanner counts it as a line. Such a file is where a removal can
--- bring hidden text to life, which the proof of the candidate has to refuse.
--- ==============================================================================

local M = {}

local BOM = string.char(0xEF, 0xBB, 0xBF)
local CHANGED = "the cleanup candidate changes an unselected typed root"

-- Spellings of one typed value, then pairs of values that differ.
local SAME = {
	{ "1", "0x1" }, { "1.5", "15e-1" }, { "nan", "nan" }, { "inf", "+inf" }, { "false", "false" },
	{ '"t"', "'t'" }, { "[]", "[ ]" }, { "{}", "{ }" }, { "[1, [nan], {}]", "[1,[nan],{}]" },
	{ "{x=1, y=[], z=false}", "{z=false, y=[], x=1}" },
}
local DIFFERENT = {
	{ "1", "2" }, { "1", '"1"' }, { '"t"', '"u"' }, { "true", "false" }, { "nan", "1" }, { "1", "nan" },
	{ "nan", "1.5" }, { "1.5", "nan" }, { "inf", "-inf" }, { "1", "[1]" }, { "[1]", "1" },
	{ "{}", "1" }, { "{x=1}", "1" }, { "1", "{}" }, { "{}", "''" },
	{ "[]", "{}" }, { "{}", "[]" }, { "[1]", "[1, 2]" }, { "[1, 2]", "[1]" }, { "[1, 2]", "[2, 1]" },
	{ "{x=1}", "{x=2}" }, { "{x=1}", "{y=1}" }, { "{x=1}", "{x=1, y=false}" }, { "{x=1, y=false}", "{x=1}" },
	{ "{x=[]}", "{x={}}" }, { "{x={}}", "{x=[]}" }, { "[[], {}]", "[{}, []]" }, { "[nan]", "[1]" },
}

--- Runs one removal whose candidate the decoder reads as another text: the last
--- check of a removal is there for a decoder and a scanner that disagree.
--- @param after string Text decoded in place of the candidate.
--- @param run function
--- @param at_once boolean|nil Whether the source itself is misread too.
local function reading_candidate_as(after, run, at_once)
	local Codec = require("core.text.engine.toml_codec")
	local decode, calls = Codec.decode_with_shapes, 0
	Codec.decode_with_shapes = function(source)
		calls = calls + 1
		return decode((at_once or calls % 2 == 0) and after or source)
	end
	local ok, detail = pcall(run)
	Codec.decode_with_shapes = decode
	if not ok then error(detail, 0) end
end

--- Builds the two checks of a render on the modules the running suite has loaded.
--- @param helpers table Driver test helpers.
--- @return table tools
local function render_checks(helpers)
	local Roots = require("core.text.engine.toml_codec.cleanup_roots")
	local tools = { Roots = Roots }

	--- Asserts one refusal: no candidate, and the exact reason.
	--- @param source string TOML source.
	--- @param roots table Selected roots.
	--- @param reason string Expected refusal.
	--- @param label string What is promised.
	function tools.refuses(source, roots, reason, label)
		local candidate, detail = Roots.render(source, roots)
		helpers.assert_nil(candidate, label .. ": no candidate")
		helpers.assert_eq(detail, reason, label)
	end

	--- Asserts one accepted removal: exact bytes and count.
	--- @param source string TOML source.
	--- @param roots table Selected roots.
	--- @param expected string Exact remaining bytes.
	--- @param label string What is promised.
	function tools.leaves(source, roots, expected, label)
		local candidate, count = Roots.render(source, roots)
		helpers.assert_eq(candidate, expected, label)
		helpers.assert_eq(count, #roots, label .. ": every selected root is counted")
	end

	return tools
end

--- Pins the roots a scan names and the sources it refuses.
--- @param helpers table Driver test helpers.
--- @param tools table Checks of render_checks.
local function register_scan(helpers, tools)
	local Roots, refuses = tools.Roots, tools.refuses

	helpers.it("names each projected root once, arrays of tables before root assignments", function()
		local receipt = assert(Roots.scan(
			"b.x=1\nb.y=2\n\"a.q\"=3\n[plain]\nz=1\n[[list.rows]]\nk=1\n[[list.rows]]\n[[last]]\n"))
		helpers.assert_eq(receipt.order, { "list", "last", "b", "a.q" },
			"a plain table is no projection, and a repeated root is named once")
		helpers.assert_eq(receipt.projections, { list = true, last = true, b = true, ["a.q"] = true })
		local records, headers = {}, {}
		for index, record in ipairs(receipt.scan.records) do records[index] = receipt.record_roots[record] end
		for index, header in ipairs(receipt.scan.headers) do headers[index] = receipt.header_roots[header] end
		helpers.assert_eq(records, { "b", "b", "a.q", "plain", "list" }, "every record belongs to one root")
		helpers.assert_eq(headers, { "plain", "list", "list", "last" }, "every header belongs to one root")
		helpers.assert_eq(receipt.document.b, { x = 1, y = 2 })
		helpers.assert_eq(receipt.shapes.arrays[receipt.document.last], true,
			"the shapes describe the returned document")
	end)

	helpers.it("refuses a source whose roots cannot be proven", function()
		local cases = {
			{ "a=1\na=2\n", "the source is not valid TOML", "a duplicated key" },
			{ "junk [\na=1\n", "the source has an unproven root assignment", "a line without a key that holds a bracket" },
			{ "[bad\v]\na=1\n", "the source has an unproven table identity", "a header without a readable path" },
			{ "junk\na=1\n", "the source has an unproven root assignment", "a line without a key" },
		}
		for _, case in ipairs(cases) do
			local receipt, detail = Roots.scan(case[1])
			helpers.assert_nil(receipt, case[3] .. " yields no receipt")
			helpers.assert_eq(detail, case[2], case[3])
			refuses(case[1], { "a" }, case[2], case[3] .. ", through render")
		end
		-- No text the decoder reads leaves a value open to the scanner: a decoder that
		-- misread one must still not have its roots proven.
		reading_candidate_as("a=1\n", function()
			local receipt, detail = Roots.scan("a=[\n")
			helpers.assert_nil(receipt)
			helpers.assert_eq(detail, "unterminated TOML assignment")
		end, true)
	end)
end

--- Pins the refusals of a removal.
--- @param helpers table Driver test helpers.
--- @param tools table Checks of render_checks.
local function register_refusals(helpers, tools)
	local refuses = tools.refuses

	local Codec = require("core.text.engine.toml_codec")

	helpers.it("turns a decoder that raises into a refusal", function()
		local decode = Codec.decode_with_shapes
		local failing_call, calls = 1, 0
		Codec.decode_with_shapes = function(source)
			calls = calls + 1
			-- A raised table must not pass for a decoded document.
			if calls == failing_call then error({}) end
			return decode(source)
		end
		local ok, detail = pcall(function()
			refuses("a=1\nb=2\n", { "a" }, "the source is not valid TOML", "the source decode raised")
			failing_call, calls = 2, 0
			refuses("a=1\nb=2\n", { "a" }, "the cleanup candidate is not valid TOML", "the candidate decode raised")
		end)
		Codec.decode_with_shapes = decode
		if not ok then error(detail, 0) end
	end)

	helpers.it("refuses a selection that is not a set of existing root names", function()
		local source = "\"\"=1\na=1\nb.c=2\n"
		local reason = "the complete root selection is invalid"
		refuses(source, { "missing" }, reason, "an absent root")
		refuses(source, { "a", "missing" }, reason, "an absent root after a valid one")
		refuses(source, { "a", "a" }, reason, "a root selected twice")
		refuses(source, { "" }, reason, "an empty name, even when the file holds one")
		refuses(source, { "b.c" }, reason, "a path below a root")
		refuses(source, { 1 }, reason, "a number")
		refuses(source, { {} }, reason, "a table")
	end)

	helpers.it("refuses a candidate that brings hidden text to life", function()
		for _, case in ipairs({
			{ "x=\n", "the cleanup candidate is not valid TOML", "a broken line" },
			{ "k=1\nhidden=1\n", "the cleanup candidate invents a root", "a hidden root" },
			{ "k=1\nb=2\n", "the cleanup candidate retains a selected root", "a retained root" },
			{ "k=1\nb=false\n", "the cleanup candidate retains a selected root", "a retained false" },
			{ "k.x=1\n", CHANGED, "a surviving root of another kind" },
			{ "", CHANGED, "a surviving root disappears" },
		}) do
			reading_candidate_as(case[1], function() refuses("k=1\nb=2\n", { "b" }, case[2], case[3]) end)
		end
	end)
end

--- Pins the bytes a removal leaves.
--- @param helpers table Driver test helpers.
--- @param tools table Checks of render_checks.
local function register_bytes(helpers, tools)
	local leaves = tools.leaves

	helpers.it("removes exactly the selected roots and keeps every other byte", function()
		local source = "# top\r\na.x = [ # open\r\n  1,\r\n]\r\nkeep = 0x1F # hex\n\n[a.child]\ny=1\n# note\n[[a.rows]]\n[b]\nz = 1e2\n[c]\nflag=false"
		leaves(source, {}, source, "an empty selection changes nothing")
		leaves(source, { "a" },
			"# top\r\nkeep = 0x1F # hex\n\n# note\n[b]\nz = 1e2\n[c]\nflag=false",
			"a multiline value and every header of the root go, comments stay")
		leaves(source, { "a", "c" }, "# top\r\nkeep = 0x1F # hex\n\n# note\n[b]\nz = 1e2\n", "two roots")
		leaves("flag=false\nkeep=1\n", { "flag" }, "keep=1\n", "a root holding false is still a root")
		leaves("a=1", { "a" }, "", "the only root")
		leaves("[\"a.q\"]\nk=1\n[a]\nq=2\n", { "a.q" }, "[a]\nq=2\n", "a quoted header names one root, dot included")
	end)

	helpers.it("keeps one byte-order mark whichever line is removed", function()
		leaves(BOM .. "a=1\nb=2\n", { "a" }, BOM .. "b=2\n", "the marked line is removed")
		leaves(BOM .. "a=1\nb=2\n", { "b" }, BOM .. "a=1\n", "the marked line stays, the mark is not doubled")
		leaves(BOM .. "a=1\n", { "a" }, BOM, "the mark outlives the last root")
		leaves("a=1\nb=2\n", { "a" }, "b=2\n", "no mark is invented")
	end)
end

--- Pins when a surviving root counts as unchanged.
--- @param helpers table Driver test helpers.
--- @param tools table Checks of render_checks.
local function register_typed_values(helpers, tools)
	local refuses, leaves = tools.refuses, tools.leaves

	--- Removes b beside a k that the decoder reads as `after` in the candidate.
	local function reads_as(before, after, same, label)
		local kept = "k=" .. before .. "\n"
		reading_candidate_as("k=" .. after .. "\n", function()
			if same then leaves(kept .. "b=1\n", { "b" }, kept, label)
			else refuses(kept .. "b=1\n", { "b" }, CHANGED, label) end
		end)
	end

	helpers.it("accepts a surviving root only when its typed value is identical", function()
		for _, case in ipairs(SAME) do
			reads_as(case[1], case[2], true, case[1] .. " equals " .. case[2])
		end
		for _, case in ipairs(DIFFERENT) do
			reads_as(case[1], case[2], false, case[1] .. " differs from " .. case[2])
		end
	end)

	helpers.it("tells an integer from a float where the runtime can", function()
		for _, case in ipairs({ { "1", "1.0" }, { "1.0", "1" }, { "[2]", "[2.0]" }, { "0", "0.0" } }) do
			-- LuaJIT has one number type: both spellings are the same value.
			reads_as(case[1], case[2], math.type == nil, case[1] .. " against " .. case[2])
		end
	end)
end

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local tools = render_checks(helpers)
	helpers.describe("toml cleanup roots edges", function()
		register_scan(helpers, tools)
		register_refusals(helpers, tools)
		register_bytes(helpers, tools)
		register_typed_values(helpers, tools)
	end)
end

return M
