--- common/tests/lua/hotstrings/matcher/daily_rates_contract.lua

--- ==============================================================================
--- MODULE: Daily Rates Adapter Contract
--- DESCRIPTION:
--- Holds the request a system really sends to the promises of the privacy page: one
--- public address, the name of the program and nothing else, with a bounded answer.
--- The setting, the offers turned off and the pause each keep it from being sent.
--- ==============================================================================

local M = {}

local URL = "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml"

--- Runs a body with some modules replaced, and puts back what there was.
local function with_modules(name, modules, body)
	local saved = {}
	for key, stub in pairs(modules) do saved[key] = package.loaded[key] or false; package.loaded[key] = stub end
	package.loaded[name] = nil
	local ok, problem = xpcall(body, debug.traceback)
	package.loaded[name] = nil
	for key, stub in pairs(saved) do package.loaded[key] = stub or nil end
	if not ok then error(problem, 0) end
end

--- @param helpers table The driver's test helpers.
--- @param system table
---   module string The adapter.
---   modules function(world) -> table The driver's modules, replaced. A request is recorded in
---     world.asked as { url, headers, limits = { bytes, seconds }, answer }.
---   start function(adapter, world) -> table What holds stop().
function M.run(helpers, system)
	local function run(changes, body)
		local world = { asked = {}, is_on = true, mode = "offer", is_paused = false }
		for key, value in pairs(changes) do world[key] = value end
		local modules = system.modules(world)
		modules["core.fs.adapters.storage"] = { get = function(key) world.read = key end,
			set = function(key, value) world.saved = { key = key, value = value }; return true end }
		modules["core.events.timer_scheduler"] = { after = function(_, callback)
			world.ring = callback
			return { armed = true }, true
		end, cancel = function() world.ring = nil end }
		with_modules(system.module, modules, function()
			local session = system.start(require(system.module), world)
			local ok, problem = xpcall(function() body(world) end, debug.traceback)
			session.stop()
			if not ok then error(problem, 0) end
		end)
	end

	helpers.describe("daily exchange rates: the request this system sends", function()
		helpers.it("one public address, the name of the program and a bounded answer", function()
			run({}, function(world)
				world.ring()
				helpers.assert_eq(#world.asked, 1)
				helpers.assert_eq(world.asked[1].url, URL)
				helpers.assert_eq(world.asked[1].headers, { ["User-Agent"] = "ErgoptiPlus-Rates/1.0" })
				helpers.assert_eq(world.asked[1].limits, system.limits)
				world.asked[1].answer({ status = 0, error = "no network" })
				helpers.assert_eq(world.saved.key, "quick_answers.rates")
				helpers.assert_eq(world.saved.value.is_unsent, true)
			end)
		end)

		for name, changes in pairs({ ["the setting off"] = { is_on = false }, ["currencies off"] = { mode = "off" } }) do
			helpers.it(name .. ", no timer runs", function()
				run(changes, function(world) helpers.assert_nil(world.ring) end)
			end)
		end

		helpers.it("paused, it asks nothing", function()
			run({ is_paused = true }, function(world)
				world.ring()
				helpers.assert_eq(#world.asked, 0)
			end)
		end)

		if system.run_more then system.run_more(run) end
	end)
end

return M
