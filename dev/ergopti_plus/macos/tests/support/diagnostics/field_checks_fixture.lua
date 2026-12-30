--- tests/support/diagnostics/field_checks_fixture.lua

--- ==============================================================================
--- MODULE: Field Check Definitions Fixture
--- DESCRIPTION:
--- Loads the check definitions over the shared runtime, runs one definition into
--- "id=state:value" strings and scripts the ports it reads.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.checks",
	"keyboard.adapters.karabiner.ke_paths" }

M.APP = "/Applications/Karabiner-Elements.app"

--- Runs a body over a freshly loaded checks module on the shared runtime.
--- @param body function fn(Checks, logged)
function M.with_checks(body)
	helpers.with_stub_scope(MODULES, function()
		local logged = {}
		local logger = helpers.make_logger_stub()
		logger.evidence = function(_, format, ...) logged[#logged + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
		package.loaded["diagnostics.engine.field_check.checks"] = nil
		body(require("diagnostics.engine.field_check.checks"), logged)
	end)
end

--- Calls one definition and returns its steps as "id=state:value" strings.
--- @param name string Definition name.
--- @param ports table Ports.
--- @return table list, table by_id, table logged
function M.run(name, ports)
	local list, by_id, lines = {}, {}, nil
	M.with_checks(function(Checks, logged)
		local report = require("diagnostics.engine.field_check.report").new_report(name)
		local finished = 0
		Checks[name](ports, report, function() finished = finished + 1 end)
		helpers.assert_eq(finished, 1, name .. " settles once")
		for _, step in ipairs(report.result().steps) do
			list[#list + 1] = step.id .. "=" .. step.state .. (step.value and (":" .. step.value) or "")
			by_id[step.id] = step.state .. (step.value and (":" .. step.value) or "")
		end
		lines = logged
	end)
	return list, by_id, lines
end

--- Scripted ports: `world.outputs` answers a command line, else its executable,
--- else success with no output.
function M.make_ports(overrides)
	local world = { commands = {}, existing = {}, outputs = {} }
	local ports = {
		path_exists = function(path) return world.existing[path] == true end,
		exec = function(executable, args, seconds, callback)
			local line = executable .. " " .. table.concat(args, " ")
			world.commands[#world.commands + 1] = line .. " @" .. seconds
			local answer = world.outputs[line] or world.outputs[executable] or { 0, "" }
			callback(answer[1], answer[2], answer[3])
		end,
		home = function() return "/Users/jane" end,
	}
	for name, value in pairs(overrides or {}) do ports[name] = value end
	return ports, world
end

return M
