--- tests/support/layouts/adapters/xkb_receiving_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the receiving number row of xkb_capture
--- DESCRIPTION:
--- The native capture over a controlled receiving device: what the X server would
--- report about the keyboard the driver types with, over a real compiled keymap.
---
--- FEATURES & RATIONALE:
--- 1. state.scope is that device's report; a test changes one field of it.
--- 2. state.updates lists every key transition the capture's own state received, so
---    a press committed twice, or not at all, is visible.
--- 3. The target has the surface and arity of the probe's receiving ports.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_native_fixture"] = nil
local Native = require("tests.support.layouts.adapters.xkb_native_fixture")
local helpers = Native.helpers

local M = { Native = Native, helpers = helpers }

local SHIFT_MASK = 1

--- The ten evdev codes of the number row.
function M.codes() return { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } end

--- Records the native objects the scope hands to the capture and its key updates.
local function watch_library(state)
	state.updates = {}
	state.override.xkb_keymap_new_from_string = function(real, ...)
		local keymap = real.xkb_keymap_new_from_string(...)
		state.keymap = keymap
		return keymap
	end
	state.override.xkb_state_new = function(real, keymap)
		local native = real.xkb_state_new(keymap)
		state.native_state = native
		return native
	end
end

--- From now on every key transition of a capture state is recorded.
local function watch_updates(state)
	local live = state.native_state
	state.override.xkb_state_new = nil
	state.override.xkb_state_update_key = function(real, native, key, direction)
		if native == live then
			state.updates[#state.updates + 1] = { key, direction }
			if state.on_update then state.on_update() end
		end
		return real.xkb_state_update_key(native, key, direction)
	end
	return live
end

--- Gives the probe a receiving device described by state.scope.
local function add_receiving_ports(state)
	local target = {
		current = function() return state.target_current end,
		drive = function() return "driven" end,
		input_allowed = function(path) return path == "/dev/input/event3" end,
		retire = function()
			state.retired = state.retired + 1
			return state.retire_answer
		end,
		inspect = function(identity, groups, receive)
			state.inspected = { identity, groups }
			if state.on_inspect then state.on_inspect() end
			local scoped = 0
			return receive(state.scope, function()
				scoped = scoped + 1
				return scoped ~= state.scope_lost_at
			end)
		end,
	}
	local capability = {}
	function state.probe.capture_receiving_source(writer)
		state.writer = writer
		if state.on_capture then state.on_capture() end
		return capability
	end
	function state.probe.receiving_source_ports(asked)
		return asked == capability and target or nil
	end
	state.target = target
end

--- Runs body(capture, state) over a loaded native keymap and a receiving device.
--- @param body function
--- @param options table|nil The options of the fixture keymap.
function M.with_device(body, options)
	Native.with_native(function(capture, state)
		state.target_current, state.retired, state.retire_answer = true, 0, true
		watch_library(state)
		helpers.assert_eq(capture.load(Native.keymap(options), "en_US.UTF-8"), true)
		state.scope = { keymap = state.keymap, state = watch_updates(state), group = 0, caps = false, locked = 0,
			depressed = 0, latched = 0, shift_mask = SHIFT_MASK, device = 7, attachment = 3, raw_map = "device-map" }
		add_receiving_ports(state)
		body(capture, state)
	end)
end

--- with_device over the ports of one receiving row owner.
function M.with_ports(body, options)
	M.with_device(function(capture, state)
		-- The driver publishes its injection table before it owns a row, which is
		-- the first time the capture's group is observed.
		assert(capture.inverse_table())
		local token = capture.capture_receiving_rows("writer")
		body(assert(capture.receiving_row_ports(token)), state, capture)
	end, options)
end

return M
