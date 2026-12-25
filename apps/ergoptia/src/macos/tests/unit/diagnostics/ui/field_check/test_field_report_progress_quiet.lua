--- tests/unit/diagnostics/ui/field_check/test_field_report_progress_quiet.lua

--- ==============================================================================
--- MODULE: Field Report Progress Quiet Paths (macOS)
--- DESCRIPTION:
--- A cancelled run warns of nothing, a page loaded before the end is told of it
--- once, and closing a finished controller that has no window is harmless.
--- ==============================================================================

local helpers = require("tests.helpers")
local Progress = require("diagnostics.ui.field_check.field_report_progress")

--- A controller over recording ports, its run attached.
local function controller()
	local world = { pushed = {}, warnings = {}, reopens = 0 }
	local noop = function() end
	local progress = Progress.new({
		open_key = "k",
		title_of = function() return nil end,
		cancel = function() return true end,
		confirm_stop = noop,
		reopen = function()
			world.reopens = world.reopens + 1
			return true
		end,
		effects = { open_folder = noop, copy = noop, issue = noop },
		logger = { info = noop, success = noop,
			error = function(_, message) world.warnings[#world.warnings + 1] = message end,
			warn = function(_, message) world.warnings[#world.warnings + 1] = message end },
		log = "tag",
	})
	progress.attach({ steps = {} })
	world.window = { push = function(message) world.pushed[#world.pushed + 1] = message; return true end,
		close = noop }
	return progress, world
end

local SUMMARY = { interrupted = false, passed = true, dir = "/d", counts = {}, steps = {}, not_run = {},
	separate = {}, coverage = {} }

helpers.describe("field report progress: nothing to say", function()
	helpers.it("warns of nothing when the run is cancelled", function()
		local progress, world = controller()
		progress.bind(world.window)
		progress.on_closed()
		helpers.assert_eq(world.warnings, {})
	end)

	helpers.it("tells a page of no end before there is one", function()
		local progress, world = controller()
		progress.bind(world.window)
		progress.on_ready()
		helpers.assert_eq(#world.pushed, 1)
	end)

	helpers.it("closes a finished controller that never had a window", function()
		local progress, world = controller()
		local done = Progress.done_message
		Progress.done_message = function() return { type = "done" } end
		local ok, err = pcall(function()
			progress.finished(SUMMARY, "text", nil, nil)
			progress.on_action("close")
		end)
		Progress.done_message = done
		helpers.assert_eq({ ok, err }, { true })
		helpers.assert_eq(world.warnings, {})
	end)
end)
