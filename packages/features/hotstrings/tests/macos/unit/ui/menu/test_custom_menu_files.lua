--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_files.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — Extra Files
--- DESCRIPTION:
--- The extra personal files drawn as a folder tree: their counts, their order,
--- the read-only and unreadable entries, and the controls of one file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local function file_row(w, title) return Rows.get({ w.build(nil) }, title) end

local function controls(w, id_title)
	return Rows.children(file_row(w, id_title or "work"))
end
local function control(w, key) return Rows.get(controls(w), key) end
local function filed(w, options)
	return w.file({ "work.toml" }, { { name = "one", count = 4 } }, options)
end

helpers.describe("personal hotstrings menu: extra file tree", function()
	helpers.it("nests files in counted folders, folders first, each level sorted", function()
		World.run(function(w)
			w.file({ "b", "z.toml" }, { { name = "s", count = 1200 } })
			w.file({ "b", "deep", "y.toml" }, { { name = "s", count = 3 } })
			w.file({ "a", "x.toml" }, { { name = "s", count = 0 } })
			w.file({ "m.toml" }, { { name = "s", count = 2 }, { name = "-" }, { name = "p", is_module_placeholder = true,
				count = 9 }, "stray", { name = "t" } })
			w.file({ "c.toml" }, { { name = "s", count = 5 }, { name = "off", count = 7 } })
			w.km.off[w.ctx.hotfiles[5] .. "/off"] = true
			local rows = w.build(nil).submenu
			local titles = {}
			local start
			for index, row in ipairs(rows) do
				if Rows.title(row) == "a" then start = index end
			end
			for index = start, #rows do titles[#titles + 1] = Rows.title(rows[index]) end
			helpers.assert_eq(titles, { "a", "b (1 203)", "c (5)", "m (2)" }, "no boundary between root folders and files")
			local b = Rows.titles(Rows.children(Rows.get(rows, "b (1 203)")))
			helpers.assert_eq(b, { "deep (3)", "-", "z (1 200)" })
			helpers.assert_eq(Rows.titles(Rows.children(Rows.get(rows, "a"))), { "x" })
		end)
	end)

	helpers.it("counts every section of a file the engine cannot report", function()
		World.run(function(w)
			w.file({ "c.toml" }, { { name = "s", count = "5" }, { name = "off", count = 7 } })
			w.km.off[w.ctx.hotfiles[1] .. "/off"] = true
			w.km.is_section_enabled = nil
			helpers.assert_true(Rows.find({ w.build(nil) }, "c (12)") ~= nil)
		end)
	end)

	helpers.it("splits a legacy extension group name into folders", function()
		World.run(function(w)
			w.group("personal_ext_work__mail", { { name = "q", count = 4 } }, true, "/p/mail.toml")
			w.group("personal_ext_", { { name = "q", count = 4 } }, true)
			local rows = w.build(nil).submenu
			helpers.assert_eq(Rows.titles(Rows.children(Rows.get(rows, "work (4)"))), { "mail (4)" })
			helpers.assert_eq(Rows.titles(rows)[#rows], "work (4)", "a group naming no file is left out")
		end)
	end)

	helpers.it("marks a read-only source and closes its category commands", function()
		World.run(function(w)
			w.file({ "ro.toml" }, {}, { admitted = false })
			local row = file_row(w, "ro — menu.hotstrings.personal_source_unavailable")
			local enable = Rows.get(Rows.children(row), "menu.hotstrings.scope_enable_all")
			helpers.assert_eq({ enable.disabled, enable.fn }, { true, nil })
			helpers.assert_eq(Rows.get(Rows.children(row), "menu.common.enabled").disabled, true)
		end)
	end)

	helpers.it("lists the directories it could not read", function()
		World.run(function(w)
			w.blocked = { { label = "linked/sub.toml" } }
			local row = Rows.get(w.build(nil).submenu, "linked/sub.toml")
			local child = Rows.children(row)[1]
			helpers.assert_eq(child.disabled, true)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: one file's controls", function()
	helpers.it("draws the controls, the file row and the sections of a current source", function()
		World.run(function(w)
			local id = filed(w)
			w.desk.store.resolve = function() return { show_tooltip = true } end
			World.assert_tree(controls(w), {
				"menu.common.enabled [x] *",
				"hs_config.label_delay *",
				"hs_config.label_priority *",
				"hs_config.label_color *",
				"hs_config.label_tooltip [x] *",
				"menu.hotstrings.scope_enable_all *",
				"menu.hotstrings.scope_disable_all *",
				"menu.hotstrings.open_file *",
				"-",
				"one (4) [x] *",
			})
			helpers.assert_eq(w.metadata_reads[1], { "text of work.toml", nil, {} })
			Rows.click(control(w, "menu.hotstrings.open_file"))
			require("tests.support.hotstrings.menu_world.desk").drain(w.desk)
			helpers.assert_eq(w.desk.opened, { "/root/work.toml" })
			helpers.assert_true(id ~= nil)
		end)
	end)

	helpers.it("grays the fields the file's metadata cannot take", function()
		World.run(function(w)
			filed(w)
			w.readonly_fields = { delay = true }
			local row = control(w, "hs_config.label_delay")
			helpers.assert_eq(Rows.title(row),
				"hs_config.label_delay — menu.hotstrings.personal_metadata_unavailable")
			helpers.assert_eq(control(w, "hs_config.label_priority").disabled, nil)
		end)
	end)

	helpers.it("drops the open row of a file without a path", function()
		World.run(function(w)
			local id = filed(w)
			w.ctx.hotfile_paths[id] = nil
			helpers.assert_nil(Rows.find(controls(w), "menu.hotstrings.open_file"))
		end)
	end)

	helpers.it("closes the controls when the source is not the captured one", function()
		World.run(function(w)
			local id = filed(w)
			for _, case in ipairs({ { "admitted", false }, { "admitted", "yes" }, { "native_current", false } }) do
				local previous = w[case[1]]
				w[case[1]] = case[2]
				helpers.assert_eq(control(w, "menu.common.enabled").disabled, true, case[1])
				helpers.assert_eq(control(w, "menu.hotstrings.scope_enable_all").disabled, true, case[1])
				w[case[1]] = previous
			end
			helpers.assert_eq(control(w, "menu.common.enabled").disabled, nil)
			w.bindings[id] = nil
			helpers.assert_eq(control(w, "menu.common.enabled").disabled, true, "no binding")
		end)
	end)
end)

helpers.describe("personal hotstrings menu: one file's gate", function()
	helpers.it("switches the file gate off through the engine and the save", function()
		World.run(function(w)
			local id = filed(w)
			Rows.click(control(w, "menu.common.enabled"))
			helpers.assert_eq(w.km.groups[id], false)
			helpers.assert_eq(w.ctx.state.hotstrings[id], false)
			helpers.assert_eq(w.asked[1], { { group = id, enabled = false } })
			helpers.assert_eq(w.adoption_asked[1].name, id)
			helpers.assert_eq({ w.desk.saves, w.desk.redraws }, { 1, 1 })
			Rows.click(control(w, "menu.common.enabled"))
			helpers.assert_eq(w.km.groups[id], true)
			helpers.assert_eq(w.ctx.state.hotstrings[id], true)
		end)
	end)

	helpers.it("keeps the saved gate when any owner refuses the switch", function()
		World.run(function(w)
			local id = filed(w)
			local engine = w.km.set_groups_sections_enabled
			local cases = {
				choices = function() w.choices_available = false end,
				admission = function()
					local row = control(w, "menu.common.enabled")
					w.admitted = false
					return row
				end,
				adoption = function() w.adoption = false end,
				save = function() w.desk.save_answer = false end,
				engine_after_publish = function()
					w.km.set_groups_sections_enabled = function(changes, enabled, publish)
						publish()
						return false
					end
				end,
				late_choices = function()
					local asked = 0
					package.loaded["settings.engine.preferences.preferences"].personal_choices_available = function()
						asked = asked + 1
						return asked < 2
					end
				end,
			}
			local original = package.loaded["settings.engine.preferences.preferences"].personal_choices_available
			for name, arrange in pairs(cases) do
				local row = arrange() or control(w, "menu.common.enabled")
				helpers.assert_eq(Rows.click(row), false, name)
				helpers.assert_eq(w.ctx.state.hotstrings[id], nil, name)
				helpers.assert_eq(w.km.groups[id], true, name)
				helpers.assert_eq(w.desk.redraws, 0, name)
				w.choices_available, w.admitted, w.adoption, w.desk.save_answer = true, true, true, true
				w.km.set_groups_sections_enabled = engine
				package.loaded["settings.engine.preferences.preferences"].personal_choices_available = original
			end
		end)
	end)

	helpers.it("opens the settings window for a field and writes the tooltip choice", function()
		World.run(function(w)
			local id = filed(w)
			Rows.click(control(w, "hs_config.label_delay"))
			helpers.assert_eq({ w.windows, w.desk.redraws }, { 1, 1 })
			w.window_answer = false
			helpers.assert_eq(Rows.click(control(w, "hs_config.label_color")), false)
			helpers.assert_eq(w.desk.redraws, 1)
			Rows.click(control(w, "hs_config.label_tooltip"))
			local applied = w.applied[1]
			helpers.assert_eq({ applied.field, applied.value, applied.section }, { "show_tooltip", false })
			helpers.assert_eq(applied.binding.record.name, id)
		end)
	end)
end)
