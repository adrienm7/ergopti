--- tests/unit/layouts/ui/test_layout_rows_edges.lua

--- ==============================================================================
--- MODULE: Layout Menu Row Edges (Linux)
--- DESCRIPTION:
--- What layouts/ui/menu/active_layout_rows.lua and pause_layout_rows.lua do on
--- an empty layout list, a refused or raising settings read, a switch that
--- succeeds and a choice the desktop no longer offers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Active = require("layouts.ui.menu.active_layout_rows")
local Pause = require("layouts.ui.menu.pause_layout_rows")

--- A switcher recording its refreshes and selections.
--- @param world table
--- @return table
local function switcher(world)
	return {
		backend = function() return world.backend end,
		choices = function() return world.choices end,
		refresh = function(done)
			world.refreshes = world.refreshes + 1
			done(world.changed)
		end,
		select = function(id, done)
			world.selected[#world.selected + 1] = id
			done(world.refused ~= true, "detail")
		end,
	}
end

--- A menu context over a recording world.
--- @param settings table|nil World fields.
--- @return table ctx
--- @return table world
local function context(settings)
	local world = { backend = "gnome", choices = { { id = "xkb:fr", label = "French" } }, refreshes = 0,
		selected = {}, changes = 0, shown = {}, ran = {}, probed = {}, writes = {},
		saved = { enabled = true, on_pause = "", on_resume = "" } }
	for key, value in pairs(settings or {}) do world[key] = value end
	local ctx = {
		t = function(key) return key end,
		on_changed = function() world.changes = world.changes + 1 end,
		show_error = function(message, title) world.shown[#world.shown + 1] = { message, title } end,
		switch = { switcher = function() return switcher(world) end },
		shell = {
			has_command = function(name) world.probed[#world.probed + 1] = name; return true end,
			run = function(line) world.ran[#world.ran + 1] = line; return world.started end,
		},
		preferences = {
			settings = function()
				if world.saved == false then error("torn file") end
				return world.saved
			end,
			set = function(role, value)
				world.writes[#world.writes + 1] = { role, value }
				return true
			end,
		},
	}
	return ctx, world
end

helpers.describe("active layout rows: switching and settings", function()
	helpers.it("switches without complaint and redraws from a fresh reading", function()
		local ctx, world = context()
		local row = Active.rows(ctx)[1]
		helpers.assert_eq({ row.radio, row.checked, row.disabled }, { true, false, false })
		row.action()
		helpers.assert_eq(world.selected, { "xkb:fr" })
		helpers.assert_eq(world.shown, {})
		helpers.assert_eq({ world.refreshes, world.changes }, { 2, 1 }, "the switch redraws, the build did not")
	end)

	helpers.it("redraws after a refused switch with its error title", function()
		local ctx, world = context({ refused = true, changed = true })
		Active.rows(ctx)[1].action()
		helpers.assert_eq(world.shown, { { "menu.layout.select_failed", "common.error_title" } })
		helpers.assert_eq(world.changes, 2)
	end)

	helpers.it("offers the keyboard settings of the backend on an empty list", function()
		for _, case in ipairs({ { "gnome", "gnome-control-center" }, { "kde", "systemsettings" } }) do
			local ctx, world = context({ backend = case[1], choices = {}, started = true })
			local rows = Active.rows(ctx)
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].action(), true)
			helpers.assert_eq(world.probed, { case[2] })
			helpers.assert_eq(#world.ran, 1)
		end
	end)

	helpers.it("answers false when the settings process did not start", function()
		for index, started in ipairs({ false, "pid" }) do
			local ctx = context({ started = started })
			helpers.assert_eq(Active.open_settings("kde", ctx.shell), false, "case " .. index)
		end
		local ctx = context()
		helpers.assert_eq(Active.open_settings(nil, ctx.shell), false)
	end)
end)

helpers.describe("pause layout rows: unreadable settings and unknown choices", function()
	helpers.it("draws nothing over settings it cannot read, and reads no desktop", function()
		local ctx, world = context({ saved = false })
		helpers.assert_eq(Pause.rows(ctx), {})
		helpers.assert_eq(world.refreshes, 0)
	end)

	helpers.it("captions a stored layout the desktop no longer lists by its id", function()
		local ctx = context({ saved = { enabled = "yes", on_pause = "xkb:gone", on_resume = "xkb:fr" } })
		local rows = Pause.rows(ctx)
		helpers.assert_contains(rows[2].label, "xkb:gone")
		helpers.assert_contains(rows[3].label, "French")
		helpers.assert_eq(rows[1].checked, false, "only true turns switching on")
	end)

	helpers.it("writes each picker's own event", function()
		local ctx, world = context()
		local rows = Pause.rows(ctx)
		rows[2].items[1].action()
		rows[3].items[1].action()
		rows[3].items[3].action()
		helpers.assert_eq(world.writes, { { "on_pause", "" }, { "on_resume", "" }, { "on_resume", "xkb:fr" } })
	end)

	helpers.it("draws the pickers with no layout to offer", function()
		local ctx = context({ choices = {} })
		local rows = Pause.rows(ctx)
		helpers.assert_eq(#rows[2].items, 1)
		helpers.assert_eq(rows[2].items[1].checked, true)
	end)
end)

return true
