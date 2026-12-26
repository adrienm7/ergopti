--- tests/unit/diagnostics/adapters/test_event_provenance_latches.lua

--- ==============================================================================
--- MODULE: Event Provenance — one report per failure class
--- DESCRIPTION:
--- A failure that keeps happening on the eventtap is reported once, however
--- many events repeat it after the first report was written.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "diagnostics.adapters.event_provenance"

--- Runs `body` over an adapter whose timers are queued and whose errors are recorded.
local function with_adapter(body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, { "core.logger.engine.logger",
		"platform.input.synthetic_input", TARGET }, function()
		local state = { callbacks = {}, logs = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, _, field) state.logs[#state.logs + 1] = field end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["platform.input.synthetic_input"] = {
			claim_tag = function()
				if state.claim_throws then error("claim exploded") end
				return {}, false
			end,
			claim_physical_fence = function() return nil end,
		}
		_G.hs = {
			eventtap = { event = { properties = { eventSourceUserData = 1, eventSourceUnixProcessID = 2 } } },
			processInfo = { processID = 7 },
			timer = { doAfter = function(_, callback)
				state.callbacks[#state.callbacks + 1] = callback
				return {}
			end },
		}
		body(require(TARGET), state)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- Runs every queued deferred report.
local function flush(state)
	local queued = state.callbacks
	state.callbacks = {}
	for _, callback in ipairs(queued) do callback() end
end

helpers.describe("event provenance: repeated failures", function()
	helpers.it("reports a PID that stays unreadable once", function()
		with_adapter(function(adapter, state)
			local event = { getProperty = function(_, property)
				if property == 2 then error("no pid") end
				return 9001
			end }
			for _ = 1, 4 do
				adapter.classify(event, "keymap")
				flush(state)
			end
			helpers.assert_eq(state.logs, { "PID" })
		end)
	end)

	helpers.it("reports a classifier that keeps raising once", function()
		with_adapter(function(adapter, state)
			state.claim_throws = true
			local event = { getProperty = function() return 9001 end }
			for _ = 1, 4 do
				adapter.classify_with_fence(event, "keymap")
				flush(state)
			end
			helpers.assert_eq(state.logs, { "adapter" })
		end)
	end)
end)
