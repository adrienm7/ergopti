--- tests/unit/shortcuts/engine/star_slot/star_slot_states_world.lua

--- ==============================================================================
--- MODULE: ★ key slot state world (test support)
--- DESCRIPTION:
--- The source-owner fixture with a recording logger and a started slot, so a
--- case changes one port and reads what the user gets.
--- ==============================================================================

local Fixture = require("tests.support.shortcuts.star_slot_source_owner_fixture")

local M = {}

M.STAR = { { code = 8, text = "★", direct = true, dead = false } }

--- Runs a body over the real registrar, the real policy and a modeled source.
function M.run(body)
	Fixture.with_fixture(function(subject, registrar, native, state, spec, respond)
		local w = { subject = subject, registrar = registrar, native = native, state = state, spec = spec,
			respond = respond, logs = {}, tags = {} }
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "debug", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				if level == "warn" then w.tags[#w.tags + 1] = tag end
				w.logs[#w.logs + 1] = { level, message:format(...) }
			end
		end
		--- Starts the slot and answers the source proof with a ★ key.
		function w.bound(levels)
			assert(subject.start(spec) == true)
			respond(nil, levels or M.STAR)
		end
		--- The callback of the newest native hotkey.
		function w.press()
			local bound = native.hotkey._bound
			return bound[#bound].pressed_fn()
		end
		--- Runs `action` once when the source id is next read.
		function w.on_source_read(action)
			local source_id = state.source_id
			state.source_id = nil
			setmetatable(state, { __index = function(_, key)
				if key ~= "source_id" then return nil end
				setmetatable(state, nil)
				state.source_id = source_id
				action()
				return source_id
			end })
		end
		--- Runs `action` once while the next source proof is being requested.
		function w.on_request(action)
			setmetatable(state.requests, { __newindex = function(requests, index, value)
				setmetatable(requests, nil)
				rawset(requests, index, value)
				action()
			end })
		end
		function w.broker() return package.loaded["layouts.adapters.input_source_broker"] end
		function w.errors()
			local found = {}
			for _, entry in ipairs(w.logs) do
				if entry[1] ~= "debug" then found[#found + 1] = entry end
			end
			return found
		end
		body(w)
	end)
end

return M
