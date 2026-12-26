--- tests/unit/hotstrings/engine/common/personal/test_metadata_owners.lua

--- ==============================================================================
--- MODULE: Personal Metadata Source Owners
--- DESCRIPTION:
--- Which spellings of a source count as the same owner as a control, what a
--- section inherits from the file and legacy values, and the edits refused
--- without a reason or with the writer's own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Metadata = require("hotstrings.engine.catalogue.personal_metadata")

local WORDS = '[[words]]\n"a" = { output = "b" }\n'
local DELAY = { { section = "_meta", key = "delay", value = 1 } }

local function available(content, rows) return Metadata.exact_rows_available(content, rows or DELAY) end

helpers.describe("common personal metadata: owners in the source", function()
	helpers.it("sees an alias written with quoted names", function()
		helpers.assert_eq(available('["_Meta"]\ndelay = 1\n'), false)
		helpers.assert_eq(available('["_meta"]\n"Delay" = 1\n'), false)
		helpers.assert_eq(available('["_meta"]\n"delay" = 1\n'), true)
	end)

	helpers.it("passes over a header and dotted keys that own nothing it writes", function()
		helpers.assert_eq(available("[a b]\n"), true)
		helpers.assert_eq(available("x = 1\n[_meta]\nfuture = 1\n"), true)
		helpers.assert_eq(available("[_meta]\nX.delay = 1\n", { { section = "_meta", key = "x.delay" } }), true)
	end)

	helpers.it("accepts a native row whose owner has unquoted colons", function()
		helpers.assert_eq(available(WORDS, { { section = "_meta.sections.a:b", key = "delay" } }), true)
	end)

	helpers.it("never takes one table name for another that holds digits and a NUL", function()
		helpers.assert_eq(available("[1.abcdefghi]\n",
			{ { section = '"\\u00009abcdefghi"', key = "delay" } }), true)
	end)
end)

helpers.describe("common personal metadata: what a section inherits", function()
	local function readonly(content, section, legacy) return Metadata.readonly_fields(content, section, legacy) end
	local OWN = "[_meta]\n%s\n[_meta.sections.words]\n%s\n" .. WORDS

	helpers.it("grays out a section without settings whose inherited file value is invalid", function()
		helpers.assert_eq(readonly('[_meta]\ndelay = -1\n' .. WORDS, "words").delay, true)
	end)

	helpers.it("keeps a section's own valid value over an invalid file value", function()
		local fields = readonly(OWN:format('delay = -1', "delay = 1"), "words")
		helpers.assert_eq(fields.delay, false)
		helpers.assert_eq(readonly(OWN:format('priority = 101', "priority = 1"), "words").priority, false)
	end)

	helpers.it("needs the file owner too when a legacy file value must first move there", function()
		local content = OWN:format('priority = 101', "priority = 1")
		local legacy = { priority = 5, sections = { words = { priority = 2 } } }
		helpers.assert_eq(readonly(content, "words", legacy).priority, true)
		helpers.assert_eq(readonly(OWN:format("", ""), "words",
			{ delay = "x", sections = { words = { delay = 1 } } }).delay, true)
	end)

	helpers.it("grays out what a source declaring a table twice cannot be trusted for", function()
		helpers.assert_eq(readonly(WORDS .. "[_meta]\nfuture = 1\n[_meta]\nfuture = 2\n").priority, true)
	end)
end)

helpers.describe("common personal metadata: refused edits", function()
	local function refused(...) helpers.assert_eq({ Metadata.prepare(...) }, {}) end

	helpers.it("gives no reason for a request it cannot even read", function()
		refused("[[words\n", nil, "delay", 5)
		refused(WORDS, "words", "delay", 2, { delay = -1 })
		refused('[[]]\n"a" = { output = "b" }\n', "", "delay", 1)
	end)

	helpers.it("passes the writer's reason on", function()
		local candidate, reason = Metadata.prepare("_meta = {}\n" .. WORDS, "words", "delay", 5)
		helpers.assert_nil(candidate)
		helpers.assert_contains(reason, "ambiguous TOML keys")
	end)
end)
