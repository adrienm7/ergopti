--- tests/unit/core/lifecycle/shutdown/test_coordinator_waits.lua

--- ==============================================================================
--- MODULE: Whom a Shutdown Waits For
--- DESCRIPTION:
--- An exit that lasts must say which owner it waits for. Each one that has not
--- finished is named once, however often it is asked again, and an owner whose
--- failure was reported already is not named twice.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, SHIM = "core.lifecycle.engine.shutdown.coordinator", "core.logger.engine.shim"

--- Runs one shutdown over scripted owners and returns what it logs.
--- @param registries table { pre_wait, final_wait } of owners.
--- @param broken boolean|nil The logger raises on the wait's own line.
--- @return table coordinator, table lines, table seen { loops }
local function shut_down(registries, broken)
	local lines, seen, logger = {}, { loops = 0 }, {}
	for level in pairs(helpers.make_logger_stub()) do
		logger[level] = function(tag, text, ...)
			helpers.assert_eq(tag, MODULE)
			if broken and level == "info" then error("log refused", 0) end
			lines[#lines + 1] = level .. ": " .. string.format(text, ...):gsub("\n.*", "")
		end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(module, 0) end
	local coordinator = module.new({ pre_wait = registries.pre_wait or {}, final_wait = registries.final_wait or {},
		keyboard_hook = { isRunning = function() return false end, stop = function() end, emergency_stop = function() end },
		event_loop = { stop = function() seen.loops = seen.loops + 1 end } })
	coordinator.request("quit")
	return coordinator, lines, seen
end

--- An owner that answers each stop in turn, the last answer repeating.
local function owner(name, ...)
	local answers, calls = { ... }, 0
	return { name = name, wait_for_ack = true, stop = function()
		calls = calls + 1
		local answer = answers[math.min(calls, #answers)]
		if answer == "raise" then error("refused", 0) end
		return answer
	end }
end

local START, DONE = "start: Shutdown quiescence started (quit).", "success: Shutdown quiescence complete."

helpers.describe("shutdown coordinator: whom it waits for", function()
	helpers.it("(shutdown-named-wait) names each owner that has not finished, once for the whole wait", function()
		local coordinator, lines, seen = shut_down({ pre_wait = { owner("ready", true), owner("proxy", false, false, true), owner("focus", 1, true) } })
		local waiting = "info: Shutdown waits for: proxy, focus."
		helpers.assert_eq(lines, { START, waiting })
		helpers.assert_eq({ coordinator.poll(), lines }, { false, { START, waiting } })
		helpers.assert_eq({ coordinator.poll(), lines, seen.loops }, { true, { START, waiting, DONE }, 1 })
	end)

	helpers.it("(shutdown-named-wait) names a final owner when its own wait begins", function()
		local coordinator, lines = shut_down({ pre_wait = { owner("proxy", false, true) }, final_wait = { owner("signals", false, "raise", true) } })
		helpers.assert_eq(lines, { START, "info: Shutdown waits for: proxy." })
		coordinator.poll()
		coordinator.poll()
		helpers.assert_eq(lines, { START, "info: Shutdown waits for: proxy.", "info: Shutdown waits for: signals." })
		helpers.assert_eq({ coordinator.poll(), lines[4] }, { true, DONE })
	end)

	helpers.it("(shutdown-named-wait) names a final owner before anyone asks it again", function()
		local _, lines = shut_down({ final_wait = { owner("signals", false) } })
		helpers.assert_eq(lines, { START, "info: Shutdown waits for: signals." })
	end)

	helpers.it("(shutdown-named-wait) does not name again an owner whose failure is in the log", function()
		local _, lines = shut_down({ pre_wait = { owner("proxy", "raise", false), owner("focus", false) } })
		helpers.assert_eq(lines, { START, "error: Shutdown owner 'proxy' failed: refused", "info: Shutdown waits for: focus." })
	end)

	helpers.it("(shutdown-named-wait) says nothing of an owner nobody waits for", function()
		local _, lines = shut_down({ pre_wait = { { name = "ordinary", stop = function() return false end } } })
		helpers.assert_eq(lines, { START, DONE })
	end)

	helpers.it("(shutdown-named-wait) keeps waiting when the log refuses the line", function()
		local coordinator, lines, seen = shut_down({ pre_wait = { owner("proxy", false, true) } }, true)
		helpers.assert_eq({ lines, seen.loops, coordinator.is_pending() }, { { START }, 0, true })
		helpers.assert_eq({ coordinator.poll(), seen.loops }, { true, 1 })
	end)
end)
