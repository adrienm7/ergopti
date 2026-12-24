--- tests/support/keyboard/tap_dance_session.lua

--- ==============================================================================
--- MODULE: Tap-Dance Session (test support)
--- DESCRIPTION:
--- Drives the real hook, manager and engine with a user's tap_hold.toml and
--- reads what the desktop receives, for the tap-dance suites
--- (tests/unit/keyboard/tap_hold/test_tap_dance*.lua).
--- ==============================================================================

local M = {}

-- The start of a tap_hold.toml with a 200 ms threshold and no shipped key.
M.HEAD = '[tap_hold]\nenabled = true\ninherit_defaults = false\ntime_activation_seconds = 0.2\n'

--- Runs body(drive, s) on the real hook and manager with the user's
--- tap_hold.toml holding `text`. drive(events) feeds { code, value, at_ms }
--- (a code of false only advances the clock; a fourth value names the
--- keyboard, "a" by default) and returns what the desktop receives as
--- "code:value" rows, the actions run, and both in the order they left.
--- `config` is the user's config.toml, for the key combinations.
--- `keyboards` names the keyboard of each source, { b = "046d_c31c" }.
function M.with_session(text, body, config, keyboards)
	local Fixture = require("tests.support.core.input_owner_fixture")
	Fixture.with_manager_session({ tap_hold_text = text, nav_fixture = true, keyboards = keyboards, public_chords = config ~= nil,
		before_manager = config and function(s) s.bytes = config end or nil,
		action_names = { "caps_word", "copy", "cut", "paste", "paste_plain", "select_all", "ctrl_backspace" } }, function(s)
		-- Each action keeps how many keys had left when it ran.
		setmetatable(s.actions, { __newindex = function(actions, index, action)
			action.after = #s.rows
			rawset(actions, index, action)
		end })
		body(function(events)
			local before, actions_before = #s.rows, #s.actions
			for _, event in ipairs(events) do
				if event[1] == false then s.pump_at(event[3]) else s.edge(event[4] or "a", event[1], event[2], event[3]) end
			end
			local emitted = {}
			for index = before + 1, #s.rows do emitted[#emitted + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
			local actions = {}
			for index = actions_before + 1, #s.actions do actions[#actions + 1] = s.actions[index][1] end
			local ordered, next_action = {}, actions_before + 1
			for index = before, #s.rows do
				if index > before then ordered[#ordered + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
				while s.actions[next_action] and s.actions[next_action].after == index do
					ordered[#ordered + 1] = s.actions[next_action][1]
					next_action = next_action + 1
				end
			end
			return table.concat(emitted, " "), table.concat(actions, " "), table.concat(ordered, " ")
		end, s)
	end)
end

--- A writer of its own on the session's file, wired as the daemon wires it
--- (ergopti_hotstrings.lua): another test may have initialised the shared one.
--- @param s table The session M.with_session hands to its body.
--- @return table writer
function M.writer(s)
	local shared = package.loaded["tap_hold.engine.writer"]
	package.loaded["tap_hold.engine.writer"] = nil
	local Writer = require("tap_hold.engine.writer")
	package.loaded["tap_hold.engine.writer"] = shared
	Writer.init({ path = s.tap_path, config_path = s.manager.config_path(), reload = s.manager.reload,
		is_tap_action = s.manager.is_tap_action, canonical_hold = s.manager.canonical_hold })
	return Writer
end

return M
