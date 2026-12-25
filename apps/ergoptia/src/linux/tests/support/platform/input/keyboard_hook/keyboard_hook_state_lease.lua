--- tests/support/platform/input/keyboard_hook/keyboard_hook_state_lease.lua

--- ==============================================================================
--- MODULE: One-Shot Lease Fixture
--- DESCRIPTION:
--- Drives the CapsLock-then-Tab pair through the controlled input session and
--- hands the test the lease the hook issues inside its action callback, so a
--- case can check what keeps that lease current and what withdraws it.
--- ==============================================================================

local M = {}

local Session = require("tests.support.core.input_owner_fixture")

--- Runs `body` inside the pair's action callback, with the lease just issued.
--- @param options table|nil Extra options of the controlled session.
--- @param body function Receives (session, lease).
function M.in_action(options, body)
	local selected = {}
	for name, value in pairs(options or {}) do selected[name] = value end
	local reached, failure = false, nil
	selected.on_action = function(s)
		local ok, reason = pcall(function() body(s, assert(s.hook.capture_input_owner(), "the action gets a lease")) end)
		reached, failure = true, not ok and reason or nil
	end
	Session.with_session(selected, function(s) s.pair() end)
	assert(reached, "the pair must run its action")
	if failure then error(failure, 0) end
end

--- Runs `body` once the pair armed its one-shot Shift and no key spent it yet.
--- @param options table|nil Extra options of the controlled session.
--- @param body function Receives (session, lease).
function M.after_arm(options, body)
	Session.with_session(options, function(s)
		s.pair()
		assert(s.armed == true and s.lease, "the pair must arm its one-shot Shift")
		body(s, s.lease)
	end)
end

M.CHORD = '[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n'
	.. '[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'

--- Runs `body` over a chord whose first key waits, taken by the engine through
--- the hook's own capture. The engine keeps `spy`, which sees every request.
--- @param spy function (capture, engine, code, at_ms) -> token|nil
--- @param body function Receives the manager session.
function M.with_chord(spy, body)
	local original
	Session.with_manager_session({ before_manager = function(s)
		s.bytes = M.CHORD
		original = s.hook.capture_buffered_input
		s.hook.capture_buffered_input = function(...) return spy(original, ...) end
	end }, function(s)
		s.hook.capture_buffered_input = original
		for index = #s.rows, 1, -1 do s.rows[index] = nil end
		body(s)
	end)
end

--- Replaces one field for the time of `body`.
--- @param owner table
--- @param name string
--- @param value any
--- @param body function
function M.with_field(owner, name, value, body)
	local original = rawget(owner, name)
	owner[name] = value
	local ok, reason = pcall(body)
	owner[name] = original
	if not ok then error(reason, 0) end
end

--- A stand-in that answers as the function it wraps but is not that function.
--- @param original function
--- @return function
function M.lookalike(original)
	return function(...) return original(...) end
end

return M
