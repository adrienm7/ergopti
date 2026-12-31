--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_refusals.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — What a Refusal Leaves
--- DESCRIPTION:
--- The saved gate, the module snapshot and the source binding after a click the
--- engine, the save or a late ownership check refused, and what the log says.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local function errors_of(run)
	local Logger = require("core.logger.engine.logger")
	local original, lines = Logger.error, {}
	Logger.error = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
	local ok, err = pcall(run)
	Logger.error = original
	assert(ok, err)
	return table.concat(lines, "\n")
end

local function module_world(w, id)
	w.group("alpha", { { name = "info", is_module_placeholder = true } })
	w.group("beta", { { name = "info", is_module_placeholder = true } })
	w.ctx.module_sections = { alpha = { info = id or "personal_info" }, beta = { info = "personal_info" } }
	local owner = { enabled = true, reads = 0 }
	function owner.is_enabled() owner.reads = owner.reads + 1 return owner.enabled end
	function owner.set_enabled(value) owner.enabled = value return true end
	w.ctx[id or "personal_info"] = owner
	return owner
end

local function file_row(w, key)
	return Rows.get(Rows.children(Rows.get(w.build(nil).submenu, "work")), key)
end

helpers.describe("personal hotstrings menu: scope refusals", function()
	helpers.it("refuses a module it has no owner contract for, even when one is offered", function()
		World.run(function(w)
			local owner = module_world(w, "another_module")
			helpers.assert_eq(w.custom().category_scope_fn(w.ctx, { "alpha" }, false)(), false)
			helpers.assert_eq({ owner.enabled, w.km.count("set_category_scope_enabled") }, { true, 0 })
		end)
	end)

	helpers.it("captures a module shared by two categories once", function()
		World.run(function(w)
			local owner = module_world(w)
			w.km.set_category_scope_enabled = function() return false end
			w.custom().category_scope_fn(w.ctx, { "alpha", "beta" }, false)()
			helpers.assert_eq(owner.reads, 1)
		end)
	end)

	helpers.it("restores the choices when the engine raises after publishing", function()
		World.run(function(w)
			local owner = module_world(w)
			w.km.set_category_scope_enabled = function(_, _, publish)
				publish()
				error("index rebuild failed", 0)
			end
			helpers.assert_eq(w.custom().category_scope_fn(w.ctx, { "alpha" }, false)(), false)
			helpers.assert_eq({ owner.enabled, w.ctx.state.hotstrings }, { true, {} })
		end)
	end)

	helpers.it("refuses an engine without the writer without raising", function()
		World.run(function(w)
			module_world(w)
			w.km.set_category_scope_enabled = nil
			for _, keymap in ipairs({ w.km, false }) do
				w.ctx.keymap = keymap or nil
				local text = errors_of(function() w.custom().category_scope_fn(w.ctx, { "alpha" }, false)() end)
				helpers.assert_true(text:find("did not commit (false)", 1, true) ~= nil, text)
			end
		end)
	end)

	helpers.it("captures the record of each named file", function()
		World.run(function(w)
			w.file({ "a.toml" }, {})
			local second = w.file({ "b.toml" }, {})
			w.custom().category_scope_fn(w.ctx, { second }, false)
			helpers.assert_eq(w.bound, { second })
			w.ctx.personal_files = nil
			w.custom().category_scope_fn(w.ctx, { second, "alpha" }, false)
			helpers.assert_eq(w.bound, { second, false })
		end)
	end)
end)

helpers.describe("personal hotstrings menu: click refusals", function()
	helpers.it("refuses a section without a writer without raising", function()
		World.run(function(w)
			w.group("personal", { { name = "a" } })
			w.km.disable_section = nil
			local rows = w.build(nil).submenu
			local row = rows[#rows]
			local text = errors_of(function() Rows.click(row) end)
			helpers.assert_true(text:find("did not commit (false)", 1, true) ~= nil, text)
		end)
	end)

	helpers.it("tells the user a section choice was not saved", function()
		World.run(function(w)
			w.group("personal", { { name = "a" } })
			w.desk.save_answer = false
			local rows = w.build(nil).submenu
			Rows.click(rows[#rows])
			helpers.assert_eq(#w.desk.notices, 1)
		end)
	end)

	helpers.it("passes the file's stored override to the metadata check", function()
		World.run(function(w)
			w.file({ "work.toml" }, {})
			w.desk.store.get_user_override = function() return { delay = 2 } end
			w.build(nil)
			helpers.assert_eq(w.metadata_reads[1][3], { delay = 2 })
		end)
	end)

	helpers.it("writes nothing when ownership is lost between the row and the commit", function()
		World.run(function(w)
			local id = w.file({ "work.toml" }, {})
			local row = file_row(w, "menu.common.enabled")
			local checks = 0
			package.loaded["settings.engine.preferences.preferences"].personal_choices_available = function()
				w.admitted, checks = false, checks + 1
				return true
			end
			local text = errors_of(function() helpers.assert_eq(Rows.click(row), false) end)
			helpers.assert_eq({ checks, w.km.count("set_groups_sections_enabled"), w.desk.redraws }, { 1, 0, 0 })
			helpers.assert_true(text:find("set personal file gate", 1, true) ~= nil, text)
			helpers.assert_true(text:find("did not commit (false)", 1, true) ~= nil, text)
			helpers.assert_nil(w.ctx.state.hotstrings[id])
		end)
	end)
end)

helpers.describe("personal hotstrings menu: file gate refusals", function()
	helpers.it("switches the gate alone, leaving the sections", function()
		World.run(function(w)
			w.file({ "work.toml" }, { { name = "one" } })
			Rows.click(file_row(w, "menu.common.enabled"))
			local call = w.km.log[#w.km.log]
			helpers.assert_eq({ call[1], call[3], call[2][1].sections }, { "set_groups_sections_enabled", false, {} })
		end)
	end)

	helpers.it("restores the gate when the engine raises after a refused save", function()
		World.run(function(w)
			local id = w.file({ "work.toml" }, {})
			w.desk.save_answer = false
			w.km.set_groups_sections_enabled = function(_, _, publish)
				publish()
				error("index rebuild failed", 0)
			end
			Rows.click(file_row(w, "menu.common.enabled"))
			helpers.assert_nil(w.ctx.state.hotstrings[id])
		end)
	end)

	helpers.it("switches every section and the file from its own « all » commands", function()
		World.run(function(w)
			local id = w.file({ "work.toml" }, { { name = "one" } })
			Rows.click(file_row(w, "menu.hotstrings.scope_disable_all"))
			helpers.assert_eq({ w.km.groups[id], w.km.is_section_enabled(id, "one") }, { false, false })
			Rows.click(file_row(w, "menu.hotstrings.scope_enable_all"))
			helpers.assert_eq({ w.km.groups[id], w.km.is_section_enabled(id, "one") }, { true, true })
		end)
	end)
end)
