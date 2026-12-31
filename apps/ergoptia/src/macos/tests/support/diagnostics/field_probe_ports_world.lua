--- tests/support/diagnostics/field_probe_ports_world.lua

--- ==============================================================================
--- MODULE: Field Probe Ports Test World
--- DESCRIPTION:
--- Loads diagnostics/adapters/field_probe_ports.lua over module doubles for its
--- behaviour tests, with a timer scheduler the test fires by hand.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "diagnostics.adapters.field_probe_ports"

-- The application and brand names as production declares them, so no test types them.
M.app = require("core.text._generated.identifiers").app
M.brand = require("core.text._generated.repo_paths").products["layout.display"]

--- Loads the ports over module doubles and a scripted hs table, then runs the body.
--- @param world table { modules = { name = double }, hs = table, env = table,
---   globals = { { table, key, value } } }
--- @param body function fn(ports, module)
function M.with_ports(world, body)
	local names = { MODULE, "core.logger.engine.logger" }
	for name in pairs(world.modules or {}) do
		if name ~= "core.logger.engine.logger" then names[#names + 1] = name end
	end
	helpers.with_stub_scope(names, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		for name, double in pairs(world.modules or {}) do package.loaded[name] = double end
		_G.hs = world.hs or { processInfo = { processID = 4321 } }
		local swaps = {}
		local function swap(owner, key, value)
			swaps[#swaps + 1] = { owner, key, rawget(owner, key) }
			rawset(owner, key, value)
		end
		if world.env then
			local real = os.getenv
			swap(os, "getenv", function(name)
				if world.env[name] ~= nil then return world.env[name] or nil end
				return real(name)
			end)
		end
		for _, entry in ipairs(world.globals or {}) do swap(entry[1], entry[2], entry[3]) end
		local ok, err = xpcall(function()
			local Module = require(MODULE)
			body(Module.new(), Module)
		end, debug.traceback)
		for index = #swaps, 1, -1 do rawset(swaps[index][1], swaps[index][2], swaps[index][3]) end
		if not ok then error(err, 0) end
	end)
end

--- A virtual timer scheduler: nothing fires until the test says so.
--- @return table timer, table entries
function M.manual_timers()
	local entries, cancelled = {}, {}
	return {
		after = function(seconds, fn)
			entries[#entries + 1] = { seconds = seconds, fn = fn }
			return entries[#entries]
		end,
		-- A cancel without a timer counts too: nobody has a reason to ask for it.
		cancel = function(entry) cancelled[#cancelled + 1] = entry or "nothing" end,
	}, entries, cancelled
end

return M
