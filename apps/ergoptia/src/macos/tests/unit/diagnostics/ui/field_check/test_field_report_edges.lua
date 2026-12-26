--- tests/unit/diagnostics/ui/field_check/test_field_report_edges.lua

--- ==============================================================================
--- MODULE: Field Report Edges (macOS)
--- DESCRIPTION:
--- A cancel that succeeds warns of nothing, a page loaded before the end gets
--- one message only, and the rows a person runs alone are listed in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.field_check.field_check_fixture")
local Progress = require("diagnostics.ui.field_check.field_report_progress")

--- A controller whose window counts pushes and whose person confirms the stop.
local function controller()
	local world = { pushes = 0, warnings = {}, cancels = 0 }
	local noop = function() end
	local progress = Progress.new({
		open_key = "k",
		title_of = function() return nil end,
		cancel = function()
			world.cancels = world.cancels + 1
			return true
		end,
		confirm_stop = function(done) done(true) end,
		reopen = function() return true end,
		effects = { open_folder = noop, copy = noop, issue = noop },
		logger = { info = noop, success = noop, error = noop,
			warn = function(_, message) world.warnings[#world.warnings + 1] = message end },
		log = "tag",
	})
	progress.attach({ steps = {} })
	progress.bind({ push = function() world.pushes = world.pushes + 1 return true end, close = noop })
	return progress, world
end

helpers.describe("field report progress: stop and load", function()
	helpers.it("cancels the confirmed run without a warning", function()
		local progress, world = controller()
		progress.on_closed()
		helpers.assert_eq(world.cancels, 1)
		helpers.assert_eq(world.warnings, {})
	end)

	helpers.it("sends a page loaded mid-run its state and nothing else", function()
		local progress, world = controller()
		progress.on_ready()
		helpers.assert_eq(world.pushes, 1)
	end)
end)

helpers.describe("field report run: rows run alone", function()
	helpers.it("lists them sorted by row id", function()
		Fixture.with_window(function(Window, world, services)
			services.session = function() return Fixture.session_of(world, {}) end
			world.window_answer = true
			Window.run_field_report(services)
			world.observer.finished({ passed = true }, "/dir")
			local ids, total = {}, 0
			for _, row in ipairs(world.summary_opts.separate) do ids[#ids + 1] = row.row end
			for _ in pairs(Window.ROWS) do total = total + 1 end
			local sorted = { table.unpack(ids) }
			table.sort(sorted)
			helpers.assert_eq(#ids, total)
			helpers.assert_eq(ids, sorted)
		end)
	end)
end)
