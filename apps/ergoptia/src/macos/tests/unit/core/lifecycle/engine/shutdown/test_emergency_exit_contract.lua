--- tests/unit/core/lifecycle/engine/shutdown/test_emergency_exit_contract.lua

--- ==============================================================================
--- MODULE: Bounded Emergency Exit Contract
--- DESCRIPTION:
--- Pins the options an emergency exit accepts on both sides of each bound, the
--- status every forced exit uses, and the cause and stage each one leaves in the
--- log.
---
--- FEATURES & RATIONALE:
--- 1. An emergency exit refused for a valid status, or accepted without a way to
---    end the process, leaves an app that cannot be quit.
--- 2. The forced exit's log line is all a field report holds of a stuck quit: it
---    must name the cause and the stage that never settled.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.shutdown.emergency_exit"
local LOGGER = "core.logger.engine.logger"

--- Runs a case over a fresh module, valid options, and every call they receive.
--- @param callback function Receives (emergency, options, seen).
local function with_emergency(callback)
	helpers.with_fresh_modules({ MODULE, LOGGER }, function()
		local seen = { log = {}, exits = {}, requests = {}, delays = {}, stops = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			seen.log[#seen.log + 1] = module .. ": " .. string.format(message, ...)
		end
		package.loaded[LOGGER] = logger
		local options = {
			reason = "launcher_loss",
			deadline_seconds = 0.25,
			exit_code = 0,
			forced_exit_code = 70,
			schedule = function(delay, expire)
				seen.delays[#seen.delays + 1] = delay
				seen.expire = expire
				return { stop = function()
					seen.stops = seen.stops + 1
					if seen.stop_error then error(seen.stop_error, 0) end
					return seen.stop_result
				end }
			end,
			request_exit = function(reason, code, on_aborted)
				seen.requests[#seen.requests + 1] = { reason, code }
				seen.abort = on_aborted
				return true
			end,
			exit = function(code) seen.exits[#seen.exits + 1] = code end,
		}
		callback(require(MODULE), options, seen)
	end)
end

--- Asserts the exact sequence of log lines by the fragments each must hold.
local function assert_log(seen, ...)
	local expected = { ... }
	helpers.assert_eq(#seen.log, #expected, table.concat(seen.log, "\n"))
	for index, fragment in ipairs(expected) do
		helpers.assert_contains(seen.log[index], MODULE .. ": ")
		helpers.assert_contains(seen.log[index], fragment)
	end
end

helpers.describe("emergency exit: admitted options", function()
	for _, case in ipairs({
		{ "the user quit's status 0", {}, 0, 70 },
		{ "the largest statuses", { exit_code = 255, forced_exit_code = 255 }, 255, 255 },
		{ "the smallest forced status", { forced_exit_code = 1 }, 0, 1 },
		{ "a fraction of a second", { deadline_seconds = 0.001 }, 0, 70 },
	}) do
		helpers.it("accepts " .. case[1], function()
			with_emergency(function(emergency, options, seen)
				for key, value in pairs(case[2]) do options[key] = value end
				helpers.assert_eq(emergency.request(options), true)
				helpers.assert_eq(seen.requests, { { "launcher_loss", case[3] } })
				helpers.assert_eq(seen.delays, { options.deadline_seconds })
				helpers.assert_eq(#seen.exits, 0)
				assert_log(seen)
				seen.expire()
				helpers.assert_eq(seen.exits, { case[4] }, "the forced exit uses the fallback status")
			end)
		end)
	end

	helpers.it("forces the requested status when no fallback status is given", function()
		with_emergency(function(emergency, options, seen)
			options.exit_code, options.forced_exit_code = 3, nil
			helpers.assert_eq(emergency.request(options), true)
			seen.expire()
			helpers.assert_eq(seen.exits, { 3 })
		end)
	end)

	local none = {}
	for _, case in ipairs({
		{ "reason", none }, { "reason", 7 }, { "reason", "" },
		{ "deadline_seconds", none }, { "deadline_seconds", 0 }, { "deadline_seconds", -1 }, { "deadline_seconds", "1" },
		{ "exit_code", none }, { "exit_code", -1 }, { "exit_code", 256 }, { "exit_code", 0.5 }, { "exit_code", "0" },
		{ "forced_exit_code", 0 }, { "forced_exit_code", 256 }, { "forced_exit_code", 1.5 }, { "forced_exit_code", "70" },
		{ "forced_exit_code", false }, { "forced_exit_code", none },
		{ "schedule", none }, { "request_exit", "quit" }, { "exit", none }, { "describe", "stage" },
	}) do
		helpers.it("does nothing for " .. case[1] .. " = " .. (case[2] == none and "none" or tostring(case[2])), function()
			with_emergency(function(emergency, options, seen)
				if case[2] == none then options[case[1]] = nil else options[case[1]] = case[2] end
				-- Without a fallback status the requested one is used, and 0 cannot force an exit.
				helpers.assert_eq(emergency.request(options), false)
				assert_log(seen, "options are invalid")
				helpers.assert_eq(#seen.delays, 0)
				helpers.assert_eq(#seen.requests, 0)
				helpers.assert_eq(#seen.exits, 0)
			end)
		end)
	end

	helpers.it("refuses options that are no table", function()
		with_emergency(function(emergency, _, seen)
			helpers.assert_eq(emergency.request(nil), false)
			helpers.assert_eq(emergency.request("quit"), false)
			assert_log(seen, "options are invalid", "options are invalid")
		end)
	end)
end)

helpers.describe("emergency exit: forced exits", function()
	for _, case in ipairs({
		{ "no describer", nil, "(pending stage: unknown)" },
		{ "a stage name", function() return "logger-drain" end, "(pending stage: logger-drain)" },
		{ "a stage of another type", function() return 4 end, "(pending stage: 4)" },
		{ "a raising describer", function() error("no transaction") end, "(pending stage: describer-failed: " },
	}) do
		helpers.it("names the expired deadline and the stage with " .. case[1], function()
			with_emergency(function(emergency, options, seen)
				options.describe = case[2]
				emergency.request(options)
				seen.expire()
				assert_log(seen, "deadline-expired " .. case[3])
				helpers.assert_eq(seen.stops, 1)
				seen.expire()
				seen.abort("late refusal")
				helpers.assert_eq(seen.exits, { 70 }, "one forced exit only")
				helpers.assert_eq(#seen.log, 1)
			end)
		end)
	end

	helpers.it("quotes the raising describer", function()
		with_emergency(function(emergency, options, seen)
			options.describe = function() error("no transaction") end
			emergency.request(options)
			seen.expire()
			assert_log(seen, "no transaction")
		end)
	end)

	helpers.it("names the refused fence, and logs an exit that itself fails", function()
		with_emergency(function(emergency, options, seen)
			options.exit = function(code)
				seen.exits[#seen.exits + 1] = code
				error("exit unavailable")
			end
			emergency.request(options)
			seen.abort("guardian lost")
			assert_log(seen, "exact-fence-failed: guardian lost (pending stage: unknown)", "exit unavailable")
			helpers.assert_eq(seen.exits, { 70 })
		end)
	end)

	for _, case in ipairs({
		{ "refuses", function() return false end, "request failed: false" },
		{ "answers nothing", function() return nil end, "request failed: nil" },
		{ "raises", function() error("no coordinator") end, "no coordinator" },
	}) do
		helpers.it("exits at once when the controlled request " .. case[1], function()
			with_emergency(function(emergency, options, seen)
				options.request_exit = case[2]
				helpers.assert_eq(emergency.request(options), false)
				assert_log(seen, case[3], "request-rejected (pending stage: unknown)")
				helpers.assert_eq(seen.exits, { 70 })
				helpers.assert_eq(seen.stops, 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ "is refused", false, nil, "could not be stopped: false" },
		{ "raises", nil, "stale timer", "could not be stopped: stale timer" },
	}) do
		helpers.it("reports a deadline whose stop " .. case[1] .. ", and exits all the same", function()
			with_emergency(function(emergency, options, seen)
				seen.stop_result, seen.stop_error = case[2], case[3]
				emergency.request(options)
				seen.expire()
				assert_log(seen, case[4], "deadline-expired")
				helpers.assert_eq(seen.exits, { 70 })
			end)
		end)
	end
end)

helpers.describe("emergency exit: the deadline handle", function()
	local function never_stop() error("a handle that was never armed is not stopped") end
	for _, case in ipairs({
		{ "raises", function() error("no run loop") end, "no run loop" },
		-- What a raising scheduler throws is not the handle it did not return.
		{ "raises an object that can stop", function() error({ stop = never_stop }) end, "error object (table)" },
		{ "returns nothing", function() return nil end, "armed: nil" },
		{ "returns a handle without stop", function() return {} end, "error object (table)" },
		{ "returns an unreadable handle", function()
			return setmetatable({}, { __index = function() error(never_stop) end })
		end, "error object (table)" },
	}) do
		helpers.it("exits without requesting the fence when the scheduler " .. case[1], function()
			with_emergency(function(emergency, options, seen)
				options.schedule = case[2]
				helpers.assert_eq(emergency.request(options), false)
				assert_log(seen, case[3], "deadline-unavailable (pending stage: unknown)")
				helpers.assert_eq(seen.exits, { 70 })
				helpers.assert_eq(#seen.requests, 0)
			end)
		end)
	end

	--- Makes the scheduler expire the deadline before it returns the handle.
	local function expire_inline(options)
		local schedule = options.schedule
		options.schedule = function(delay, expire)
			local handle = schedule(delay, expire)
			expire()
			return handle
		end
	end

	for _, case in ipairs({
		{ "silently when it stops", nil, nil, nil },
		{ "with a line when its stop is refused", false, nil, "could not be stopped: false" },
		{ "with a line when its stop raises", nil, "stale timer", "could not be stopped: stale timer" },
	}) do
		helpers.it("retires the handle of a deadline that already fired, " .. case[1], function()
			with_emergency(function(emergency, options, seen)
				seen.stop_result, seen.stop_error = case[2], case[3]
				expire_inline(options)
				helpers.assert_eq(emergency.request(options), false)
				assert_log(seen, "deadline-expired", case[4])
				helpers.assert_eq(seen.stops, 1)
				helpers.assert_eq(seen.exits, { 70 })
				helpers.assert_eq(#seen.requests, 0)
			end)
		end)
	end

	for name, inline in pairs({ ["after the deadline fired"] = false, ["when it fired before the handle came back"] = true }) do
		helpers.it("releases the native timer " .. name, function()
			with_emergency(function(emergency, options, seen)
				local handles = setmetatable({}, { __mode = "k" })
				local schedule = options.schedule
				options.schedule = function(delay, expire)
					local handle = schedule(delay, expire)
					handles[handle] = true
					if inline then expire() end
					return handle
				end
				emergency.request(options)
				-- The queued native callback outlives the request, as hs.timer's does.
				if not inline then seen.expire() end
				collectgarbage("collect")
				helpers.assert_nil(next(handles), "a fired deadline must not keep its timer alive")
				helpers.assert_eq(type(seen.expire), "function")
			end)
		end)
	end
end)

return true
