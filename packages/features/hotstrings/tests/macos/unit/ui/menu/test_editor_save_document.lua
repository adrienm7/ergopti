--- hotstrings/tests/macos/unit/ui/menu/test_editor_save_document.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Saved Document
--- DESCRIPTION:
--- Which documents the editor accepts, why it refuses the others, and which
--- drafts survive a save that was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Validation = require("hotstrings.ui.hotstring_editor.save_validation")

local function document(entry)
	return { sections_order = { "-", "one", "-" },
		sections = { one = { entries = { entry or { trigger = "a", output = "b" } } } } }
end

local function assert_refused(data, reason, label)
	local valid, why = Validation.validate(data)
	helpers.assert_eq({ valid, why }, { false, reason }, label)
end

local function sectioned(change)
	local data = document()
	change(data, data.sections.one)
	return data
end

local function entry_with(field, value)
	local entry = { trigger = "a", output = "b" }
	entry[field] = value
	return document(entry)
end

helpers.describe("hotstring editor: saved document shape", function()
	helpers.it("accepts repeated separators, every flag and a finite priority", function()
		local data = document({ trigger = "a", output = "b", is_word = true, auto_expand = false,
			is_case_sensitive = true, final_result = false, is_case_sensitive_strict = true, template = false,
			enabled = false, priority = -3.5 })
		data.sections.one.description = "Text"
		helpers.assert_eq({ Validation.validate(data) }, { true })
	end)

	helpers.it("refuses a document of another shape", function()
		assert_refused(nil, "document")
		assert_refused("x", "document")
		for label, order in pairs({ text = "one", hole = { [1] = "one", [3] = "one" }, zero = { [0] = "one" },
			half = { "one", [1.5] = "one" }, named = { "one", extra = "one" }, negative = { [-1] = "one" },
			leading = { [2] = "one" } }) do
			assert_refused(sectioned(function(d) d.sections_order = order end), "section order", label)
		end
		-- A hole with as many keys as the length still is no sequence.
		for label, extra in pairs({ named = "extra", half = 1.5, zero = 0, negative = -1, past = 9 }) do
			-- Built in one constructor, so the length operator answers 3.
			local order = { "one", nil, "-", [extra] = "one" }
			assert_refused(sectioned(function(d) d.sections_order = order end), "section order", label .. " key")
		end
		assert_refused(sectioned(function(d) d.sections = "one" end), "section map")
		assert_refused(sectioned(function(d) d.sections_order = { 4 } end), "section name")
		assert_refused(sectioned(function(d) d.sections_order = { "" } end), "section name")
		assert_refused(sectioned(function(d) d.sections_order = { "one", "one" } end), "duplicate section")
		assert_refused(sectioned(function(d) d.sections.one = "text" end), "section")
		assert_refused(sectioned(function(_, one) one.description = 4 end), "description")
		assert_refused(sectioned(function(_, one) one.entries = "a" end), "entry sequence")
		assert_refused(sectioned(function(d) d.sections.two = { entries = {} } end), "unlisted section")
	end)

	helpers.it("refuses a malformed entry", function()
		assert_refused(sectioned(function(_, one) one.entries = { "a" } end), "entry")
		assert_refused(entry_with("trigger", 1), "entry")
		assert_refused(entry_with("output", 1), "entry")
		for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "final_result",
			"is_case_sensitive_strict", "template", "enabled" }) do
			assert_refused(entry_with(flag, "true"), "entry flag", flag)
		end
		assert_refused(entry_with("priority", "1"), "priority")
		assert_refused(entry_with("priority", 0 / 0), "priority")
		assert_refused(entry_with("priority", math.huge), "priority")
		assert_refused(entry_with("priority", -math.huge), "priority")
		assert_refused(entry_with("action", "Bad id"), "action")
	end)
end)

helpers.describe("hotstring editor: drafts of a refused save", function()
	local before = '{"drafts":[{"at":1,"section":"one"}]}'
	local after = '{"drafts":[]}'

	--- A store holding `current`, answering `status` to the read and `wrote` to the write.
	local function store(status, wrote)
		local files = { reads = {}, writes = {} }
		function files.read_with_status(path)
			files.reads[#files.reads + 1] = path
			return before, status
		end
		function files.write(path, text)
			files.writes[#files.writes + 1] = { path, text }
			return wrote
		end
		return files
	end

	helpers.it("keeps the stored draft while the last save is refused", function()
		local files = store("ok", true)
		helpers.assert_eq(Validation.write_drafts(files, "/d", after, true), true)
		helpers.assert_eq(files.reads, { "/d" })
		helpers.assert_eq(files.writes[1][1], "/d")
		helpers.assert_true(files.writes[1][2]:find('"section":"one"', 1, true) ~= nil)
	end)

	helpers.it("writes the page's text after a committed save or over an unreadable store", function()
		local files = store("ok", true)
		Validation.write_drafts(files, "/d", after, false)
		helpers.assert_eq({ #files.reads, files.writes[1][2] }, { 0, after })
		files = store("absent", true)
		Validation.write_drafts(files, "/d", after, true)
		helpers.assert_eq(files.writes[1][2], after)
	end)

	helpers.it("reports a write that did not commit", function()
		for _, answer in ipairs({ false, "yes" }) do
			helpers.assert_eq(Validation.write_drafts(store("ok", answer), "/d", after, false), false)
		end
	end)
end)
