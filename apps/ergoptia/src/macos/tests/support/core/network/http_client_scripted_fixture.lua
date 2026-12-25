--- tests/support/core/network/http_client_scripted_fixture.lua

--- ==============================================================================
--- MODULE: Scripted HttpClient Fixture
--- DESCRIPTION:
--- Runs the real adapter over a recorded hs.http and a scripted timer owner, so
--- a test chooses what each native call answers and sees its exact arguments.
--- The timer double keeps the TimerScheduler contract: after() answers a handle
--- and whether it was armed, a live handle keeps its native `timer`, and a
--- successful cancel() or a delivery clears it.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MODULE = "core.network.adapters.http_client"

--- Runs a scenario over a fresh adapter.
--- @param scenario function fn(HttpClient, world). world.calls holds { api, args },
---   world.timers { delay, fire, handle }, world.cancelled and world.settled the timer
---   owner's calls, world.logs { level, text }; world.native, world.after,
---   world.cancel and world.register script the answers.
function M.run(scenario)
	helpers.with_stub_scope({ M.MODULE, "core.events.timer_scheduler", "core.logger.engine.logger" }, function()
		local world = { calls = {}, timers = {}, cancelled = {}, settled = {}, logs = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				helpers.assert_eq(tag, M.MODULE)
				world.logs[#world.logs + 1] = { level = level, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, callback)
				local handle = { timer = {} }
				world.timers[#world.timers + 1] = { delay = delay, handle = handle, fire = function(refused)
					if not refused then handle.timer = nil end
					callback()
				end }
				if world.after then return world.after(handle) end
				return handle, true
			end,
			cancel = function(handle)
				world.cancelled[#world.cancelled + 1] = handle
				local answer = true
				if world.cancel then answer = world.cancel(handle) end
				if answer == true then handle.timer = nil end
				return answer
			end,
			onSettled = function(handle, observer)
				world.settled[#world.settled + 1] = { handle = handle, notify = function()
					handle.timer = nil
					observer()
				end }
				if world.register then return world.register(handle) end
				return true
			end,
		}
		local function record(api)
			return function(...)
				world.calls[#world.calls + 1] = { api = api, args = table.pack(...) }
				if world.native then return world.native(#world.calls, ...) end
				return nil
			end
		end
		local HttpClient = helpers.load_with_stubs(M.MODULE, { http = {
			doAsyncRequest = record("doAsyncRequest"), asyncGet = record("asyncGet"), asyncPost = record("asyncPost"),
		} })
		scenario(HttpClient, world)
	end)
end

--- Finishes the native call of the given index, as hs.http would.
--- @param world table Scenario world.
--- @param index integer Native call number.
--- @param ... any Status, body and headers.
function M.answer(world, index, ...)
	local args = world.calls[index].args
	for position = 1, args.n do
		if type(args[position]) == "function" then return args[position](...) end
	end
	error("the native call " .. index .. " has no callback")
end

--- A callback that keeps each of its deliveries whole.
--- @return function callback
--- @return table results
function M.collector()
	local results = {}
	return function(...) results[#results + 1] = table.pack(...) end, results
end

--- The levels of the recorded logs, in order.
function M.levels(world)
	local names = {}
	for index, entry in ipairs(world.logs) do names[index] = entry.level end
	return names
end

return M
