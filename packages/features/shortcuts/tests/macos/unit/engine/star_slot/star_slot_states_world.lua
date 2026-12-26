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
			respond = respond, logs = {} }
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "debug", "warn", "error" }) do
			logger[level] = function(_, message, ...)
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
		body(w)
	end)
end

return M
