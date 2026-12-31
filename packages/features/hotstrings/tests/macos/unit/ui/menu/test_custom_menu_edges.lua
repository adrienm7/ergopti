--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_edges.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — Refusals and Edges
--- DESCRIPTION:
--- A declaration the renderer refuses, a row the engine or a file cannot fill,
--- and the parent row's own « all » commands: none may draw a partial menu,
--- lose a saved choice or stay silent about a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")
local Rows = require("tests.support.hotstrings.menu_world.rows")

--- Makes one renderer entry point refuse `name`, from its `from`-th call on.
local function refuse(method, name, from)
	local Manifest = require("menu.engine.manifest_menu")
	local original, seen = Manifest[method], 0
	Manifest[method] = function(key, ...)
		if key == name then
			seen = seen + 1
			if seen >= (from or 1) and seen <= (from or math.huge) then return nil end
		end
		return original(key, ...)
	end
	return function() Manifest[method] = original end
end

local function standard(w)
	w.group("personal", { { name = "a" }, { name = "-" }, { name = "b" } })
	w.group("custom", { { name = "c" } })
	w.group("personal_ext_dir__f", { { name = "d" } })
end

local function logged(method, run)
	local Logger = require("core.logger.engine.logger")
	local original, lines = Logger[method], {}
	Logger[method] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
	local ok, err = pcall(run)
	Logger[method] = original
	assert(ok, err)
	return lines
end

local function names_of(w)
	local call = w.km.log[#w.km.log]
	helpers.assert_eq(call[1], "set_category_scope_enabled")
	return call[2], call[3]
end

helpers.describe("personal hotstrings menu: refused declarations", function()
	helpers.it("draws no menu when any of its frames or rows is refused", function()
		for _, case in ipairs({
			{ "check_row", "hotstring_personal_default_choice" }, { "check_row", "hotstring_personal_section_choice" },
			{ "template_rows", "hotstring_personal_default_frame" }, { "template_rows", "hotstring_personal_default_parent" },
			{ "template_rows", "hotstring_personal_controls_frame" }, { "template_rows", "hotstrings_parameter_boundary" },
			{ "template_rows", "hotstring_personal_file_frame" }, { "template_rows", "hotstring_personal_directory_frame" },
			{ "template_rows", "hotstring_personal_directory_frame", 1 },
			{ "template_rows", "hotstring_personal_content_frame" },
		}) do
			World.run(function(w)
				standard(w)
				refuse(case[1], case[2], case[3])
				helpers.assert_nil(w.build(nil), case[2])
			end)
		end
	end)

	helpers.it("draws no menu when only the dynamic sections are refused", function()
		World.run(function(w)
			w.group("custom", { { name = "c" } })
			refuse("check_row", "hotstring_personal_section_choice")
			helpers.assert_nil(w.build(nil))
		end)
	end)

	helpers.it("keeps the menu without the editor rows it cannot draw", function()
		World.run(function(w)
			refuse("command_row", "personal_hotstring_commands")
			local titles = Rows.titles(w.build(nil).submenu)
			helpers.assert_eq(titles[4], "menu.hotstrings.open_file")
		end)
	end)

	helpers.it("needs no folder frame without extra files", function()
		World.run(function(w)
			w.group("personal", { { name = "a" } })
			refuse("template_rows", "hotstring_personal_directory_frame")
			helpers.assert_type(w.build(nil), "table")
		end)
	end)

	helpers.it("refuses a picker declared as two rows", function()
		World.run(function(w)
			local root = require("menu.engine.manifest_menu").get_root()
			local declaration = root.hotstring_personal_default_parent
			declaration[2] = declaration[1]
			helpers.assert_nil(w.build(nil))
		end)
	end)

	helpers.it("warns of nothing while drawing a complete menu", function()
		World.run(function(w)
			standard(w)
			helpers.assert_eq(logged("warn", function() w.build(nil) end), {})
		end)
	end)

	helpers.it("logs no error while drawing a complete menu", function()
		World.run(function(w)
			standard(w)
			w.file({ "work.toml" }, { { name = "one" } })
			w.blocked = { { label = "linked" } }
			helpers.assert_eq(logged("error", function() w.build(nil) end), {})
		end)
	end)
end)

helpers.describe("personal hotstrings menu: the parent's own commands", function()
	helpers.it("switches personal first, the extra groups sorted, then the dynamic group", function()
		World.run(function(w)
			for _, name in ipairs({ "personal_ext_z", "personal_ext_a", "personal", "personal_ext_m" }) do
				w.group(name, { { name = "s" } })
			end
			w.group("custom", { { name = "s" } })
			local expected = { "personal", "personal_ext_a", "personal_ext_m", "personal_ext_z", "custom" }
			local rows = w.build(nil).submenu
			Rows.click(rows[1])
			helpers.assert_eq({ names_of(w) }, { expected, true })
			Rows.click(rows[2])
			helpers.assert_eq({ names_of(w) }, { expected, false })
		end)
	end)

	helpers.it("names neither an absent personal file nor an unregistered dynamic group", function()
		World.run(function(w)
			w.group("other", { { name = "s" } })
			w.group("personal_ext_a", { { name = "s" } })
			Rows.click(w.build(nil).submenu[2])
			helpers.assert_eq((names_of(w)), { "personal_ext_a" })
		end)
	end)

	helpers.it("switches one extra group from its own menu", function()
		World.run(function(w)
			w.group("personal_ext_a", { { name = "s" } })
			local function command(title) return Rows.path(w.build(nil).submenu, "a", title) end
			Rows.click(command("menu.hotstrings.scope_enable_all"))
			helpers.assert_eq({ names_of(w) }, { { "personal_ext_a" }, true })
			Rows.click(command("menu.hotstrings.scope_disable_all"))
			helpers.assert_eq({ names_of(w) }, { { "personal_ext_a" }, false })
			helpers.assert_eq(w.ctx.state.hotstrings.personal_ext_a, false)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: names and layout", function()
	helpers.it("keys every section row by its section", function()
		World.run(function(w)
			w.group("personal", { { name = "a_b" } })
			local RowEntries = require("menu.engine.rows.row_entries")
			local rows = w.build(nil).submenu
			local row = rows[#rows]
			helpers.assert_eq(Rows.title(row), "a b")
			helpers.assert_eq(RowEntries.of(row), "a_b")
		end)
	end)

	helpers.it("keeps a group alive over a saved refusal when the engine does not know it", function()
		World.run(function(w)
			w.group("personal", { { name = "a" } })
			w.km.is_group_enabled = function() return nil end
			local rows = w.build(nil).submenu
			helpers.assert_eq({ Rows.title(rows[#rows]), rows[#rows].disabled }, { "a" })
		end)
	end)

	helpers.it("names a file or folder exactly, whatever it is called", function()
		World.run(function(w)
			w.group("personal_ext_mutated", { { name = "s" } })
			w.group("personal_ext___deep", { { name = "s" } })
			w.file({ "mutated.toml" }, { { name = "s" } })
			w.file({ ".toml" }, { { name = "s" } })
			local rows = w.build(nil).submenu
			for _, title in ipairs({ "mutated", "deep", ".toml" }) do Rows.get(rows, title) end
		end)
	end)

	helpers.it("keeps a legacy group called like any other word", function()
		World.run(function(w)
			w.group("personal_ext_mutated", { { name = "s" } })
			Rows.get(w.build(nil).submenu, "mutated")
		end)
	end)

	helpers.it("lists only the groups that have something to show", function()
		World.run(function(w)
			w.group("personal_ext_empty", { { name = "-" } })
			w.group("personal_ext_none", {})
			local titles = Rows.titles(w.build(nil).submenu)
			helpers.assert_eq(titles[#titles], "menu.hotstrings.close_on_add")
		end)
	end)

	helpers.it("draws a registered file whose sections are unknown, never counting separators", function()
		World.run(function(w)
			local id = w.file({ "work.toml" }, { { name = "-", count = 40 }, { name = "s", count = 2 } })
			helpers.assert_type(Rows.get(w.build(nil).submenu, "work (2)"), "table")
			w.km.sections[id] = nil
			helpers.assert_type(Rows.get(w.build(nil).submenu, "work"), "table")
		end)
	end)
end)

helpers.describe("personal hotstrings menu: files and folders", function()
	helpers.it("orders a folder by the captions it shows", function()
		World.run(function(w)
			w.file({ "d", "a b.toml" }, { { name = "s", count = 1 } })
			w.file({ "d", "a.toml" }, { { name = "s", count = 1 } })
			local folder = Rows.get(w.build(nil).submenu, "d (2)")
			helpers.assert_eq(Rows.titles(Rows.children(folder)), { "a (1)", "a b (1)" })
		end)
	end)

	helpers.it("survives several files showing one caption", function()
		World.run(function(w)
			local stem = "personal_ext_"
			for _ = 1, 12 do
				w.group(stem .. "same", { { name = "s" } })
				stem = stem .. "__"
			end
			local count = 0
			for _, title in ipairs(Rows.titles(w.build(nil).submenu)) do
				if title == "same" then count = count + 1 end
			end
			helpers.assert_eq(count, 12)
		end)
	end)

	helpers.it("pairs each listed group with its own source record", function()
		World.run(function(w)
			local first = w.file({ "a.toml" }, {}, { admitted = false })
			local second = w.file({ "b.toml" }, {})
			local rows = w.build(nil).submenu
			Rows.get(rows, "a — menu.hotstrings.personal_source_unavailable")
			Rows.get(rows, "b")
			helpers.assert_nil(Rows.find(rows, "b —"))
			helpers.assert_true(first ~= second)
		end)
	end)

	helpers.it("uses a second record for a group listed twice", function()
		World.run(function(w)
			local id = w.file({ "a.toml" }, {})
			w.ctx.hotfiles[#w.ctx.hotfiles + 1] = id
			w.ctx.personal_files[2] = { name = id, admitted = false }
			local titles = {}
			for _, row in ipairs(w.build(nil).submenu) do titles[#titles + 1] = Rows.title(row) end
			local marked = 0
			for _, title in ipairs(titles) do
				if title:find("personal_source_unavailable", 1, true) then marked = marked + 1 end
			end
			helpers.assert_eq(marked, 1)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: rows and openings", function()
	helpers.it("separates the unreadable directories only from main sections", function()
		World.run(function(w)
			w.blocked = { { label = "linked" } }
			local titles = Rows.titles(w.build(nil).submenu)
			helpers.assert_eq({ titles[#titles - 1], titles[#titles] }, { "menu.hotstrings.close_on_add", "linked" })
		end)
	end)

	helpers.it("labels each deferred opening for its log", function()
		World.run(function(w)
			local labels = {}
			package.loaded["core.timing.engine.deferred_work"].after = function(_, _, label)
				labels[#labels + 1] = label
				return true
			end
			w.group("personal", {}, true, "/p/personal.toml")
			local rows = w.build(nil).submenu
			for _, title in ipairs({ "open_editor", "import", "open_file" }) do
				Rows.click(Rows.get(rows, "menu.hotstrings." .. title))
			end
			helpers.assert_eq(labels, { "menu_hotstrings_custom.open_editor", "menu_hotstrings_custom.open_import",
				"menu_hotstrings_custom.open_toml" })
		end)
	end)

	helpers.it("opens nothing when the editor left before the menu closed", function()
		World.run(function(w)
			local Desk = require("tests.support.hotstrings.menu_world.desk")
			local rows = w.build(nil).submenu
			for _, title in ipairs({ "open_editor", "import" }) do
				Rows.click(Rows.get(rows, "menu.hotstrings." .. title))
			end
			w.ctx.hotstring_editor = nil
			Desk.drain(w.desk)
			helpers.assert_eq(w.editor_calls, {})
		end)
	end)

	helpers.it("draws no open row for a file registered with an empty path", function()
		World.run(function(w)
			local id = w.file({ "a.toml" }, { { name = "s" } })
			w.ctx.hotfile_paths[id] = ""
			helpers.assert_nil(Rows.find(Rows.children(Rows.get(w.build(nil).submenu, "a")), "menu.hotstrings.open_file"))
		end)
	end)

	helpers.it("gives a legacy group the unavailable file rows of no source", function()
		World.run(function(w)
			w.group("personal_ext_a", { { name = "s" } }, true, "/p/a.toml")
			local children = Rows.titles(Rows.children(Rows.get(w.build(nil).submenu, "a")))
			helpers.assert_eq(children[1], "menu.hotstrings.scope_enable_all")
			helpers.assert_eq(children[3], "menu.hotstrings.open_file")
		end)
	end)
end)
