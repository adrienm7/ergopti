--- tests/support/diagnostics/probe_driver.lua

--- ==============================================================================
--- MODULE: Field Probe Driver
--- DESCRIPTION:
--- Runs one field run probe over scripted ports and records its steps as
--- "id|state|value" lines.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probes = require("diagnostics.engine.field_check.probes")

local M = {}

local CHECKS = "diagnostics.engine.field_check.checks"

--- Runs one probe and records its steps and settlement.
--- @param name string Function name in the module.
--- @param ports table Scripted ports.
--- @return table lines "id|state|value" in report order.
--- @return table seen { finished, values } values by step id.
function M.probe(name, ports)
	local lines, seen = {}, { finished = 0, values = {} }
	local report = {
		step = function(id, state, value)
			assert(seen.finished == 0, "step " .. id .. " reported after finish")
			lines[#lines + 1] = id .. "|" .. state .. "|" .. tostring(value)
			seen.values[id] = state .. "|" .. tostring(value)
		end,
	}
	Probes[name](ports, report, function() seen.finished = seen.finished + 1 end)
	return lines, seen
end

--- Runs a probe and returns one step as "state|value".
--- @return string|nil
function M.step(name, ports, id)
	local _, seen = M.probe(name, ports)
	helpers.assert_eq(seen.finished, 1, name .. " must settle once")
	return seen.values[id]
end

--- Copies a table and applies the overrides.
--- @return table
function M.with(base, overrides)
	local copy = {}
	for key, value in pairs(base) do copy[key] = value end
	for key, value in pairs(overrides) do copy[key] = value end
	return copy
end

--- Probes with the Debug checks' cause reader replaced by a recorder.
--- @param name string Probe name.
--- @param ports table Ports.
--- @param cause string|nil Cause the reader answers.
--- @return table lines, table seen, table texts
function M.probe_signed(name, ports, cause)
	local lines, seen
	local texts = {}
	helpers.with_stub_scope({ CHECKS }, function()
		package.loaded[CHECKS] = {
			signature_cause = function(text)
				texts[#texts + 1] = text
				return cause
			end,
		}
		lines, seen = M.probe(name, ports)
	end)
	return lines, seen, texts
end

return M
