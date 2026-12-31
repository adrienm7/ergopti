--- tests/unit/hotstrings/ui/test_hotstring_editor_document.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Document Tests
--- DESCRIPTION:
--- What the editor page receives when it opens (the personal hotstrings, the
--- preferences, the pickers) and what happens to the personal file when it
--- cannot be created, read or parsed.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.editor_fixture").with_editor

local FILES = "core.fs.adapters.file_system"
local WRITER = "core.text.engine.toml.writer"
local READER = "core.text.engine.toml.reader"





-- ===============================
-- ===============================
-- ======= 1/ Harness ============
-- ===============================
-- ===============================

--- Runs the real editor with its page open; `world` scripts the disk.
local function with_page(run)
	with_editor(function(editor, state)
		local world = { editor = editor, state = state, reads = {}, creations = 0, parses = 0 }
		local logger = package.loaded["core.logger.engine.logger"]
		logger.warn = function() end
		local files = package.loaded[FILES]
		files.read_with_status = function()
			local next_read = table.remove(world.reads, 1)
			if next_read == "raise" then error("private bytes") end
			if next_read then return next_read[1], next_read[2] end
			return "source", "ok"
		end
		package.loaded[WRITER].create_if_absent = function(path, data)
			world.creations = world.creations + 1
			world.created = { path = path, data = data }
			if world.create_answer == "raise" then error("private bytes") end
			return world.create_answer ~= false
		end
		local parse = package.loaded[READER].parse
		package.loaded[READER].parse = function(path)
			world.parses = world.parses + 1
			if world.parse_answer then return world.parse_answer() end
			return parse(path)
		end
		helpers.assert_eq(editor.open(), true)
		--- The page announces itself; returns what it is sent.
		function world.ready(open_mode)
			state.encoded = nil
			state.callbacks[#state.callbacks]({ body = { action = "ready", open_mode = open_mode } })
			return state.encoded
		end
		function world.save()
			state.callbacks[#state.callbacks]({ body = { action = "save",
				data = { sections_order = {}, sections = {} } } })
		end
		run(world)
	end)
end

--- A personal file holding one section with these entries.
local function library(entries, description)
	return { sections_order = { "main" }, sections = { main = { description = description, entries = entries } } }
end





-- =====================================
-- =====================================
-- ======= 2/ What The Page Gets =======
-- =====================================
-- =====================================

helpers.describe("hotstring editor: the document the page receives", function()
	helpers.it("sends every field of an entry, flags and action included", function()
		with_page(function(world)
			world.state.parsed = library({
				{ trigger = "a", output = "x", is_word = true, auto_expand = false, is_case_sensitive = false,
					final_result = false, is_case_sensitive_strict = false, priority = 7,
					alternatives = { "y" }, pick = "first" },
				{ trigger = "b", output = "y", is_word = false, auto_expand = true, is_case_sensitive = true,
					final_result = true, is_case_sensitive_strict = true, enabled = false, template = true,
					action = "workflow", workflow = "wf_1", erase_trigger = false },
				{ trigger = 3, priority = "9", is_word = "yes", action = "select_all" },
			}, "Mine")
			local section = world.ready().sections[1]
			helpers.assert_eq(section.name, "main")
			helpers.assert_eq(section.description, "Mine")
			helpers.assert_eq(section.entries[1], { trigger = "a", output = "x", is_word = true,
				auto_expand = false, is_case_sensitive = false, final_result = false,
				is_case_sensitive_strict = false, template = false, alternatives = { "y" }, pick = "first",
				priority = 7, enabled = true })
			helpers.assert_eq(section.entries[2], { trigger = "b", output = "y", is_word = false,
				auto_expand = true, is_case_sensitive = true, final_result = true,
				is_case_sensitive_strict = true, template = true, action = "workflow", workflow = "wf_1",
				erase_trigger = false, enabled = false })
			helpers.assert_eq(section.entries[3], { trigger = "", output = "", is_word = false,
				auto_expand = false, is_case_sensitive = false, final_result = false,
				is_case_sensitive_strict = false, template = false, action = "select_all",
				erase_trigger = true, enabled = true })
		end)
	end)

	helpers.it("lists sections in file order, skipping separators and unknown names", function()
		with_page(function(world)
			world.state.parsed = { sections_order = { "-", "b", "ghost", "a" }, sections = {
				["-"] = { entries = {} }, a = { description = 4 }, b = { description = "B", entries = {} } } }
			helpers.assert_eq(world.ready().sections, {
				{ name = "b", description = "B", entries = {} }, { name = "a", description = "a", entries = {} } })
		end)
		for _, parsed in ipairs({ { sections = {} }, { sections_order = { "a" } } }) do
			with_page(function(world)
				world.state.parsed = parsed
				helpers.assert_eq(world.ready().sections, {})
			end)
		end
	end)

	helpers.it("writes line breaks, tabs and key aliases as the tokens the page shows", function()
		with_page(function(world)
			local names = { esc = "Escape", ESCAPE = "Escape", bs = "BackSpace", Backspace = "BackSpace",
				del = "Delete", delete = "Delete", ["return"] = "Enter", enter = "Enter", left = "Left",
				right = "Right", up = "Up", down = "Down", home = "Home", ["end"] = "End", tab = "Tab",
				Custom = "Custom" }
			local entries, expected = {}, {}
			for name, token in pairs(names) do
				entries[#entries + 1] = { trigger = name, output = "{" .. name .. "}" }
				expected[#expected + 1] = "{" .. token .. "}"
			end
			entries[#entries + 1] = { output = "1\r\n2\r3\n4\t5" }
			expected[#expected + 1] = "1{Enter}2{Enter}3{Enter}4{Tab}5"
			entries[#entries + 1] = { output = "1\r\n2\r3\n4\t5 {enter}{esc}", template = true }
			expected[#expected + 1] = "1{enter}2{enter}3{enter}4{tab}5 {enter}{esc}"
			world.state.parsed = library(entries)
			for index, entry in ipairs(world.ready().sections[1].entries) do
				helpers.assert_eq(entry.output, expected[index])
			end
		end)
	end)
end)

helpers.describe("hotstring editor: the document the page receives (2)", function()
	helpers.it("sends the preferences, the pickers and the host's abilities", function()
		with_page(function(world)
			local data = world.ready()
			helpers.assert_eq(data.trigger_char, "★")
			helpers.assert_eq(data.star, "★")
			helpers.assert_eq({ data.view, data.side_form }, { "", true })
			helpers.assert_eq(data.auto_close, false)
			helpers.assert_eq(data.default_section, nil)
			helpers.assert_eq(data.open_mode, "menu")
			helpers.assert_eq(data.intent, nil)
			helpers.assert_eq(data.platform, "macos")
			helpers.assert_eq(data.file_picker, true)
			helpers.assert_eq(data.actions, { { value = "select_all", label = "Select all" } })
			helpers.assert_eq(data.workflows, { { value = "wf_1", label = "Morning" } })
			helpers.assert_eq(data.import_detected, { { id = "espanso", path = "/virtual/espanso/match" } })
		end)
	end)

	helpers.it("has no picker without the shortcut engine, and an empty workflow list without workflows", function()
		with_page(function(world)
			world.editor.init("/virtual/source.toml", {}, nil, nil, nil)
			local data = world.ready()
			helpers.assert_eq(data.actions, nil)
			helpers.assert_eq(data.workflows, nil)
			world.editor.init("/virtual/source.toml", {}, nil, nil,
				{ actions = function() return {} end, workflows = function() return nil end })
			helpers.assert_eq(world.ready().workflows, {})
		end)
	end)

	helpers.it("refuses choice sources that are not both functions", function()
		with_page(function(world)
			local fn = function() return {} end
			for _, sources in ipairs({ { actions = fn }, { workflows = fn }, { actions = {}, workflows = fn } }) do
				local ok, err = pcall(world.editor.init, "/virtual/source.toml", {}, nil, nil, sources)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "invalid choice sources")
			end
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Default Priority ========
-- ====================================
-- ====================================

helpers.describe("hotstring editor: the priority placeholder", function()
	--- @return number|nil The placeholder the page is sent.
	local function placeholder(world, keymap, given)
		world.editor.init("/virtual/source.toml", keymap, nil, given)
		return world.ready().default_priority
	end

	helpers.it("asks the engine for the personal tier, unless the caller read one", function()
		with_page(function(world)
			local asked = {}
			local keymap = { source_priority = function(source) asked[#asked + 1] = source; return 50 end }
			helpers.assert_eq(placeholder(world, keymap, nil), 50)
			helpers.assert_eq(asked, { "personal" })
			helpers.assert_eq(placeholder(world, keymap, "12"), 50, "a text is not a priority")
			helpers.assert_eq(placeholder(world, keymap, 12), 12)
			helpers.assert_eq(placeholder(world, keymap, nil), 12, "a later init keeps the value read")
		end)
	end)

	helpers.it("sends none when the engine cannot tell", function()
		with_page(function(world)
			helpers.assert_eq(placeholder(world, nil, nil), nil)
			helpers.assert_eq(placeholder(world, {}, nil), nil)
			helpers.assert_eq(placeholder(world, { source_priority = function() return "50" end }, nil), nil)
			helpers.assert_eq(placeholder(world, { source_priority = function() error("x") end }, nil), nil)
		end)
	end)

	helpers.it("names the boot loader's group, or the fallback when the keymap has none", function()
		with_page(function(world)
			for _, case in ipairs({ { nil, "personal" }, { {}, "personal" },
				{ { PERSONAL_GROUP_NAME = 4 }, "personal" }, { { PERSONAL_GROUP_NAME = "mine" }, "mine" } }) do
				world.editor.init("/virtual/source.toml", case[1])
				helpers.assert_eq(world.editor.get_reload_group_name(), case[2])
			end
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ The Source File =======
-- ==================================
-- ==================================

--- The page is sent no section and its save is refused without a write.
local function assert_read_only(world, data)
	helpers.assert_eq(data.sections, {})
	if not world.parse_answer and not world.changes_during_load then
		helpers.assert_eq(world.parses, 0, "a source that cannot be vouched for is not parsed")
	end
	world.save()
	helpers.assert_eq(world.state.writes, 0, "a file never read is never overwritten")
	helpers.assert_eq(world.state.notifications, 1, "the user hears that nothing was saved")
end

helpers.describe("hotstring editor: a source it cannot vouch for", function()
	--- Opens the page with these successive reads and returns the world.
	local function refused(reads, options)
		with_page(function(world)
			world.state.parsed = library({ { trigger = "a", output = "b" } })
			for key, value in pairs(options or {}) do world[key] = value end
			world.reads = reads
			assert_read_only(world, world.ready())
			if world.logged then
				helpers.assert_contains(table.concat(world.state.errors, "\n"), world.logged)
			end
			helpers.assert_contains(world.state.errors[#world.state.errors], "not readable")
			if world.expect then helpers.assert_eq(world.creations, world.expect) end
		end)
	end

	helpers.it("stays read-only when the file cannot be read", function()
		refused({ "raise" }, { expect = 0 })
		refused({ { nil, "error" } }, { expect = 0 })
		refused({ { nil, "ok" } }, { expect = 0 })
	end)

	helpers.it("stays read-only when a missing file cannot be created", function()
		refused({ { nil, "absent" } }, { create_answer = false, expect = 1,
			logged = "did not commit" })
		refused({ { nil, "absent" } }, { create_answer = "raise", expect = 1 })
	end)

	helpers.it("stays read-only when the created file cannot be read back", function()
		refused({ { nil, "absent" }, "raise" }, { logged = "could not be read back" })
		refused({ { nil, "absent" }, { "new", "error" } })
		refused({ { nil, "absent" }, { nil, "ok" } })
	end)

	helpers.it("creates a missing file with an empty library and then saves over it", function()
		with_page(function(world)
			world.reads = { { nil, "absent" }, { "new", "ok" }, { "new", "ok" } }
			world.ready()
			helpers.assert_eq(world.created.path, "/virtual/source.toml")
			helpers.assert_eq(world.created.data, {
				meta = { description = "editor.hotstrings.meta_desc" }, sections_order = {}, sections = {} })
			world.save()
			helpers.assert_eq(world.state.last_snapshot, { status = "ok", content = "new" })
		end)
	end)

	helpers.it("stays read-only when the file does not parse", function()
		refused({}, { parse_answer = function() error("private bytes") end })
		refused({}, { parse_answer = function() return nil, true end })
		refused({}, { parse_answer = function() return { sections_order = { "main" },
			sections = { main = { entries = {} } } }, false end })
	end)

	helpers.it("stays read-only when the file changes while it is loaded", function()
		local changes = { changes_during_load = true, logged = "changed while" }
		refused({ { "source", "ok" }, { "other", "ok" } }, changes)
		refused({ { "source", "ok" }, { "source", "error" } }, changes)
		refused({ { "source", "ok" }, "raise" }, changes)
	end)

	helpers.it("with no file configured reads nothing and writes nothing", function()
		for _, path in ipairs({ "", false }) do
			with_page(function(world)
				world.state.parsed = library({ { trigger = "a", output = "b" } })
				world.editor.init(path or nil, {})
				helpers.assert_eq(world.ready().sections, {})
				world.save()
				helpers.assert_eq(world.parses, 0)
				helpers.assert_eq(world.creations, 0)
				helpers.assert_eq(world.state.writes, 0)
				helpers.assert_eq(world.state.notifications, 0, "there is no file to fail to save")
			end)
		end
	end)
end)
