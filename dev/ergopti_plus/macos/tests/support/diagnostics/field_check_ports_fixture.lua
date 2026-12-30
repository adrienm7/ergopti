--- tests/support/diagnostics/field_check_ports_fixture.lua

--- ==============================================================================
--- MODULE: Field Check Ports Fixture
--- DESCRIPTION:
--- Loads diagnostics/adapters/field_check_ports.lua over recording fakes, for the
--- suites that pin its public ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local TARGET = "diagnostics.adapters.field_check_ports"

--- Loads the module over fakes and runs the body with it.
--- @param fakes table Module name to fake module.
--- @param body function fn(module, world).
function M.with_ports(fakes, body)
	local world = { warnings = {}, errors = {}, spawns = {}, timers = {}, cancelled = {} }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, format, ...) world.warnings[#world.warnings + 1] = string.format(format, ...) end
	logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	local all = {
		["core.logger.engine.logger"] = logger,
		["core.process.adapters.shell_runner"] = { spawn = function(executable, args, callback, stream, environment)
			local call = { executable = executable, args = args, done = callback, stream = stream,
				environment = environment }
			world.spawns[#world.spawns + 1] = call
			local handle = { isSettled = function() return false end,
				start = function()
					if world.on_start then world.on_start(call) end
					return true
				end,
				onSettled = function() return true end, terminate = function() return true end }
			return handle
		end },
		["core.events.timer_scheduler"] = {
			after = function(seconds, callback)
				local timer = { seconds = seconds, fire = callback }
				world.timers[#world.timers + 1] = timer
				return timer, true
			end,
			cancel = function(timer) world.cancelled[#world.cancelled + 1] = timer; return true end,
		},
		["core.fs.adapters.file_system"] = { exists = function() return false end, read = function() return nil end,
			expand_path = function(path) return path end },
	}
	for name, fake in pairs(fakes or {}) do all[name] = fake end
	local names = { TARGET }
	for name in pairs(all) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		for name, fake in pairs(all) do package.loaded[name] = fake end
		body(require(TARGET), world)
	end)
end

--- A launcher resolver fake.
--- @param launcher string|nil
--- @return table
function M.lease(launcher)
	return { resolve = function() return launcher, nil, { IDENTITY = "launcher" } end }
end

return M
