--- tests/support/diagnostics/field_layout_rows_fixture.lua

--- ==============================================================================
--- MODULE: Field Check Layout Rows Fixture
--- DESCRIPTION:
--- Runs the layout rows check over a scripted environment and returns the steps it
--- recorded and the calls it made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Check = require("diagnostics.engine.field_check.layout_rows")

local M = {}

M.BEFORE = { selected = "id.user", enabled_json = "[1]" }

function M.build(name)
	return { build = { name = name, path = "/b/" .. name }, readback = { keys = 13, source_id = "x", detail = "d" },
		report = { edges = { applies = true } }, ghosts = 2 }
end

--- Runs the check. `script` overrides the answers of the environment.
function M.run(script)
	local calls, states = {}, 0
	local replaces = 0
	local env = {
		source = "SOURCE",
		sources_state = function(on_done)
			states = states + 1
			calls[#calls + 1] = "state"
			local answer = states == 1 and (script.before or { true, M.BEFORE }) or (script.after or { true, M.BEFORE })
			on_done(answer[1], answer[2], answer[3])
		end,
		replace = function(source, rows, on_done)
			replaces = replaces + 1
			calls[#calls + 1] = "replace " .. source .. " " .. rows.order .. " " .. tostring(rows.edges)
			local answer = replaces == 1 and (script.first or { true, M.build("one") })
				or (script.second or { true, M.build("two") })
			on_done(answer[1], answer[2], answer[3])
		end,
		select_id = function(id, on_done)
			calls[#calls + 1] = "select " .. id
			on_done(script.selects ~= false, "why")
		end,
		retire_all = function(on_done)
			calls[#calls + 1] = "retire"
			local answer = script.retire or { true, 0 }
			on_done(answer[1], answer[2])
		end,
		exists = function(path)
			calls[#calls + 1] = "exists " .. path
			return script.previous_left == true
		end,
	}
	local report, finished = Report.new_report("layout_rows"), 0
	Check.layout_rows({ layout_rows_env = function()
		if script.no_env then return nil, "boom" end
		return env
	end }, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	local by_id, ids = {}, {}
	for _, recorded in ipairs(report.result().steps) do
		by_id[recorded.id] = recorded
		ids[#ids + 1] = recorded.id
	end
	return by_id, calls, ids
end

return M
