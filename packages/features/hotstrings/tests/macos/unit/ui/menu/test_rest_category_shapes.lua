--- hotstrings/tests/macos/unit/ui/menu/test_rest_category_shapes.lua

--- ==============================================================================
--- MODULE: Hotstring Category Menu Shapes
--- DESCRIPTION:
--- A boundary or editor declaration answering another shape, stray entries in a
--- section list and the dividers around the rows a category appends.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.management")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local BOUNDARY = "hotstrings_parameter_boundary"

local function category(w, name, sections)
	w.km.add_group(name, sections)
	w.ctx.hotfiles = { name }
	return function()
		return require("hotstrings.ui.menu.hotstrings").build_groups(w.ctx, nil, nil)
	end
end

local function answering(key, answer)
	local Manifest = require("menu.engine.manifest_menu")
	local original = Manifest.template_rows
	Manifest.template_rows = function(name, ...)
		if name == key then return answer() end
		return original(name, ...)
	end
end

local function tail(rows, from)
	local titles, out = Rows.titles(rows), {}
	for index, title in ipairs(titles) do
		if title == from then
			for at = index, #titles do out[#out + 1] = titles[at] end
		end
	end
	return out
end

helpers.describe("hotstring category menu: dividers", function()
	helpers.it("draws nothing from a boundary of another shape, and says so", function()
		local separator = { separator = true }
		for label, answer in pairs({
			nothing = function() return nil end,
			guarded = function() return setmetatable({ separator }, {}) end,
			two = function() return { separator, separator } end,
			text = function() return { "-" } end,
			guarded_row = function() return { setmetatable({ separator = true }, {}) } end,
			untrue = function() return { { separator = "yes" } } end,
		}) do
			World.run(function(w)
				local build = category(w, "demo", { { name = "one" }, { name = "-" }, { name = "two" } })
				answering(BOUNDARY, answer)
				helpers.assert_eq(build(), {}, label)
				helpers.assert_true(w.text("error"):find("section boundary unavailable", 1, true) ~= nil, label)
			end)
		end
		World.run(function(w)
			local build = category(w, "demo", { { name = "one" }, { name = "-" } })
			answering(BOUNDARY, function() return { separator, extra = true } end)
			helpers.assert_eq(#build(), 1, "a trailing divider asks for no boundary")
		end)
	end)

	helpers.it("counts nothing without counts and tolerates a stray entry", function()
		World.run(function(w)
			local build = category(w, "demo", { { name = "one" }, { name = "-" }, 7 })
			local item = build()[1]
			helpers.assert_eq(item.label, "demo (0)")
			helpers.assert_eq(tail(item.submenu, "one"), { "one" })
		end)
	end)

	helpers.it("leaves no divider between the last section and the programmable rows", function()
		World.run(function(w)
			local build = category(w, "dynamichotstrings", { { name = "date" }, { name = "-" } })
			helpers.assert_eq(tail(build()[1].submenu, "date"), { "date", "menu.hotstrings.user_code.title" })
		end)
	end)

	helpers.it("divides the personal information rows from the section after them", function()
		World.run(function(w)
			local build = category(w, "demo", { { name = "pi", is_module_placeholder = true }, { name = "-" },
				{ name = "two" } })
			w.ctx.module_sections = { demo = { pi = { mod_id = "personal_info", description = "Details" } } }
			w.ctx.personal_info = {}
			local titles = tail(build()[1].submenu, "Details")
			helpers.assert_eq({ titles[#titles - 1], titles[#titles] }, { "-", "two" })
		end)
	end)
end)

helpers.describe("hotstring category menu: the editor row", function()
	local function drawn(w, rows_of)
		local build = category(w, "demo", { { name = "pi", is_module_placeholder = true } })
		w.ctx.module_sections = { demo = { pi = { mod_id = "personal_info", description = "Details" } } }
		w.ctx.personal_info = {}
		answering("personal_info_editor_frame", rows_of)
		return build()[1].submenu
	end

	helpers.it("keeps a plain command whatever its caption says", function()
		World.run(function(w)
			local rows = drawn(w, function() return { { label = "mutated", action = function() end } } end)
			helpers.assert_true(Rows.find(rows, "mutated") ~= nil)
		end)
	end)

	helpers.it("hands the renderer no row without a caption", function()
		World.run(function(w)
			drawn(w, function() return { { label = "", action = function() end } } end)
			helpers.assert_eq({ w.text("error"), w.text("warn") }, { "", "" })
		end)
	end)
end)
