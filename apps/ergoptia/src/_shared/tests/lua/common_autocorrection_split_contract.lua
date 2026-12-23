--- _shared/tests/lua/common_autocorrection_split_contract.lua

--- ==============================================================================
--- MODULE: Common Autocorrection Taxonomy Reader Contract
--- DESCRIPTION:
--- Projects the immutable captured common rules through the reviewed assignment
--- of the 2026-12-04 taxonomy: every captured rule ships in exactly one neutral
--- section, or moved to its French section, with its captured output and flags.
--- The shipped files may hold rules added since the capture.
--- ==============================================================================

local M = {}

--- The category delay the shipped file declares. The capture keeps the
--- historical 1.0 s; the maintainer's decision of 3 November 2026 has every
--- section wait its declared 0.5 s, and the file names that delay. Written here,
--- never read from the file or the manifest under test.
M.SHIPPED_DELAY = 0.5

--- One captured rule per neutral section, typed whole by the engine tests.
M.SAMPLES = {
	{ section = "brands_consumer", trigger = "chatgpt", output = "ChatGPT" },
	{ section = "brands_dev", trigger = "github", output = "GitHub" },
	{ section = "brands_risky", trigger = "windows", output = "Windows" },
	{ section = "acronyms_tech", trigger = "api", output = "API" },
	{ section = "acronyms_general", trigger = "nasa", output = "NASA" },
	{ section = "media", trigger = "bbc", output = "BBC" },
	{ section = "data_science", trigger = "adaboost", output = "AdaBoost" },
	{ section = "typesetting", trigger = "latex", output = "LaTeX" },
}

local Json = require("core.text.engine.json")
local Reader = require("core.text.engine.toml_codec.reader")
local Codec = require("core.text.engine.toml_codec")

local FIELDS = { "output", "is_word", "auto_expand", "is_case_sensitive", "final_result" }

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local content = assert(handle:read("*a")); assert(handle:close())
	return content
end

--- Immutable source expectations and the reviewed assignment.
--- @param shared function Shared-tree resolver.
--- @return table reference
--- @return table assignment Trigger to its neutral section, for the rules kept neutral.
--- @return table classification
function M.reference(shared)
	local reference = Json.decode(read(shared("tests/corpus/hotstrings/common_autocorrection_entries.json")))
	local classification = Json.decode(read(shared("hotstrings/data/autocorrection/common_autocorrection_sections.json")))
	local assignment, seen = {}, {}
	for _, section in ipairs(classification.sections) do
		for _, trigger in ipairs(section.triggers) do
			assert(not seen[trigger], "the classification must assign each trigger once")
			seen[trigger] = true
			assignment[trigger] = section.id
		end
	end
	for _, move in ipairs(classification.moved) do
		for _, trigger in ipairs(move.triggers) do
			assert(not seen[trigger], "the classification must assign each trigger once")
			seen[trigger] = true
		end
	end
	return reference, assignment, classification
end

--- The neutral section ids, in the shipped menu order.
--- @param shared function Shared-tree resolver.
--- @return table ids
function M.sections(shared)
	local _, _, classification = M.reference(shared)
	local ids = {}
	for _, section in ipairs(classification.sections) do ids[#ids + 1] = section.id end
	return ids
end

--- The shipped neutral entries of each section, read through the real parser.
--- @param shared function Shared-tree resolver.
--- @return table counts Section id to its entry count.
--- @return number total
function M.shipped_counts(shared)
	local parsed = assert(Reader.parse(shared("hotstrings/data/catalogue/autocorrection.toml")))
	local counts, total = {}, 0
	for _, id in ipairs(M.sections(shared)) do
		counts[id] = #parsed.sections[id].entries
		total = total + counts[id]
	end
	return counts, total
end

--- Finds one entry of a parsed section by trigger.
local function entry_of(parsed, section, trigger)
	for _, entry in ipairs(((parsed.sections[section] or {}).entries) or {}) do
		if entry.trigger == trigger then return entry end
	end
end

--- Register real source-reader assertions in each driver suite.
--- @param helpers table Native test harness.
--- @param shared function Shared-tree resolver.
function M.register(helpers, shared)
	helpers.describe("common autocorrection shipped taxonomy reader", function()
		helpers.it("(common-autocorrection-split) ships every captured rule once, unchanged, in its reviewed section", function()
			local reference, assignment, classification = M.reference(shared)
			local path = shared("hotstrings/data/catalogue/autocorrection.toml")
			local parsed, committed = Reader.parse(path)
			helpers.assert_true(committed)
			-- A "-" in sections_order is a menu separator, not a section.
			local order = {}
			for _, id in ipairs(parsed.sections_order) do
				if id ~= "-" then order[#order + 1] = id end
			end
			helpers.assert_eq(order, M.sections(shared))
			helpers.assert_nil(parsed.sections.caps)
			local french = assert(Reader.parse(shared("hotstrings/data/catalogue/french/autocorrection.toml")))
			local moved = {}
			for _, move in ipairs(classification.moved) do
				local group, section = move.to:match("^([%w_]+)%.([%w_]+)$")
				helpers.assert_eq(group, "french_autocorrection")
				for _, trigger in ipairs(move.triggers) do moved[trigger] = section end
			end
			helpers.assert_eq(#reference.entries, 140)
			for _, row in ipairs(reference.entries) do
				local actual
				if assignment[row.trigger] then
					actual = entry_of(parsed, assignment[row.trigger], row.trigger)
				else
					actual = entry_of(french, assert(moved[row.trigger], row.trigger), row.trigger)
				end
				helpers.assert_true(actual ~= nil, row.trigger .. " ships in its reviewed section")
				for _, key in ipairs(FIELDS) do
					helpers.assert_eq(actual[key], row[key], row.trigger .. "/" .. key)
				end
				helpers.assert_nil(actual.priority)
			end
			local meta = Codec.decode(read(path))._meta
			for _, key in ipairs({ "color", "show_tooltip", "description" }) do
				helpers.assert_eq(meta[key], reference.meta[key])
			end
			helpers.assert_eq(reference.meta.delay, 1.0, "the capture keeps its historical delay")
			helpers.assert_eq(meta.delay, M.SHIPPED_DELAY, "the file names its sections' declared delay")
			for _, section in ipairs(classification.sections) do
				local languages = 0
				for locale, label in pairs(meta.sections[section.id]) do
					helpers.assert_true(reference.meta.sections.caps[locale] ~= nil)
					helpers.assert_true(type(label) == "string" and label ~= "")
					languages = languages + 1
				end
				helpers.assert_eq(languages, 21)
			end
			for _, sample in ipairs(M.SAMPLES) do
				local actual = entry_of(parsed, sample.section, sample.trigger)
				helpers.assert_true(actual ~= nil, sample.trigger)
				helpers.assert_eq(actual.output, sample.output)
			end
		end)
	end)
end

return M
