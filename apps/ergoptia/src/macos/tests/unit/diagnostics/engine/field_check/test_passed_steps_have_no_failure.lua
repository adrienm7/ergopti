--- tests/unit/diagnostics/engine/field_check/test_passed_steps_have_no_failure.lua

--- ==============================================================================
--- MODULE: Passed Steps Name No Failure
--- DESCRIPTION:
--- A step of a field check that passed must not print the word of its failure: the
--- line a user pastes back read « fifo_cleanup=pass:left_behind ».
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Session = require("diagnostics.engine.field_check.session")
local LayoutRows = require("diagnostics.engine.field_check.layout_rows")

local PASS, FAIL = Report.STATE_PASS, Report.STATE_FAIL

--- The recorded steps by id, each { state, value }.
local function steps_of(report)
	local steps = {}
	for _, step in ipairs(report.result().steps) do steps[step.id] = { state = step.state, value = step.value } end
	return steps
end

--- Runs the pipe check; the pipe is what `kept` says once it was written to.
--- @param kept table { status, mode }
--- @param rm_code integer Exit code of the folder's removal.
--- @return table steps
local function fifo(kept, rm_code)
	local report, reads = Report.new_report("fifo_safety"), 0
	Session.fifo_safety({
		exec = function(executable, _, _, callback) callback(executable:find("/rm$") and rm_code or 0, "") end,
		after = function(_, callback) callback() end,
		fifo = function()
			return {
				dir = "/tmp/f",
				mode = function()
					reads = reads + 1
					if reads == 1 then return "present", "named pipe" end
					return kept.status, kept.mode
				end,
				exists = function() return true end,
				append = function() return false end,
				write = function() return false end,
			}
		end,
	}, report, function() end)
	return steps_of(report)
end

--- Runs the layout rows check up to the removal of its builds.
--- @param retired boolean
--- @param left integer|nil Builds left behind.
--- @return table steps
local function layout_rows(retired, left)
	local report = Report.new_report("layout_rows")
	LayoutRows.layout_rows({ layout_rows_env = function()
		return {
			source = {},
			sources_state = function(on_done) on_done(true, { selected = "a", enabled_json = "[]" }) end,
			select_id = function(_, on_done) on_done(true) end,
			retire_all = function(on_done) on_done(retired, left) end,
			replace = function(_, _, on_done) on_done(false, "refused", "no build") end,
		}
	end }, report, function() end)
	return steps_of(report)
end

helpers.describe("field check: a passed step names no failure", function()
	helpers.it("the pipe that stayed and its removed folder (lua-success-errors)", function()
		local steps = fifo({ status = "present", mode = "named pipe" }, 0)
		helpers.assert_eq(steps.fifo_kept, { state = PASS })
		helpers.assert_eq(steps.fifo_cleanup, { state = PASS })
	end)

	helpers.it("the pipe that went and the folder left behind are named (lua-success-errors)", function()
		local steps = fifo({ status = "absent" }, 1)
		helpers.assert_eq(steps.fifo_kept, { state = FAIL, value = "absent" })
		helpers.assert_eq(steps.fifo_cleanup, { state = FAIL, value = "left_behind" })
	end)

	helpers.it("a pipe replaced by a file fails (lua-success-errors)", function()
		helpers.assert_eq(fifo({ status = "present", mode = "file" }, 0).fifo_kept.state, FAIL)
	end)

	helpers.it("the layout builds that were removed (lua-success-errors)", function()
		helpers.assert_eq(layout_rows(true, nil).rows_retire, { state = PASS })
	end)

	helpers.it("the layout builds left behind are counted (lua-success-errors)", function()
		helpers.assert_eq(layout_rows(false, 2).rows_retire, { state = FAIL, value = "left_2" })
	end)
end)
