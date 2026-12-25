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

--- Counts the shim lines of each level a body emits.
--- @param body function
--- @return table counts
local function levels(body)
	local Logger = require("core.logger.engine.shim")
	local counts, saved = {}, {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		saved[level] = Logger[level]
		Logger[level] = function() counts[level] = (counts[level] or 0) + 1 end
	end
	local ok, err = pcall(body)
	for level, real in pairs(saved) do Logger[level] = real end
	assert(ok, err)
	return counts
end

helpers.describe("layout rows: log lines and defaults", function()
	helpers.it("logs why the keyboard settings did not open, and nothing when they did", function()
		local absent = { has_command = function() return false end, run = function() return true end }
		local failing = { has_command = function() return true end, run = function() return false end }
		local working = { has_command = function() return true end, run = function() return true end }
		for index, case in ipairs({ { nil, working, { warn = 1 } }, { "kde", absent, { error = 1 } },
			{ "kde", failing, { error = 1 } }, { "kde", working, {} } }) do
			helpers.assert_eq(levels(function() Active.open_settings(case[1], case[2]) end), case[3], "case " .. index)
		end
	end)

	helpers.it("opens and closes a switch's lines", function()
		for _, case in ipairs({ { false, { start = 1, success = 1 } }, { true, { start = 1, error = 1 } } }) do
			local ctx = context({ refused = case[1] })
			local row = Active.rows(ctx)[1]
			helpers.assert_eq(levels(row.action), case[2])
		end
		local ctx = context({ saved = false })
		helpers.assert_eq(levels(function() Pause.rows(ctx) end), { error = 1 })
	end)

	helpers.it("runs the settings through the daemon's shell when the menu gives none", function()
		local name, ran = "core.process.adapters.shell_runner", {}
		local saved = package.loaded[name]
		package.loaded[name] = { has_command = function() return true end,
			run = function(line) ran[#ran + 1] = line; return true end }
		local ok, started = pcall(function()
			return helpers.load_module("layouts.ui.menu.active_layout_rows").open_settings("kde")
		end)
		package.loaded[name] = saved
		package.loaded["layouts.ui.menu.active_layout_rows"] = nil
		helpers.assert_eq({ ok, started, #ran }, { true, true, 1 })
	end)

	helpers.it("shows a refused settings write under the error title", function()
		local ctx, world = context()
		ctx.preferences.set = function() return false end
		Pause.rows(ctx)[1].action()
		helpers.assert_eq(#world.shown, 1)
		helpers.assert_eq(world.shown[1][2], "common.error_title")
		helpers.assert_eq(world.changes, 0)
	end)
end)

return true
