--- tests/support/metrics/tap_trace.lua

--- ==============================================================================
--- MODULE: Recorded Touchpad Taps
--- DESCRIPTION:
--- The events of a real touchpad's recorded taps, replayed as the keyboard hook
--- reports them to its pointer observer.
--- ==============================================================================

local helpers = require("tests.helpers")
local InputEvent = require("platform.input.event")
local Record = helpers.load_module("tests.support.gestures.touchpad_record")

local M = {}

M.PAD = "pointer:/dev/input/event7"

--- The recorded trace of tests/fixtures/keyboard/tap_click_record_synaptics.yml.
--- @return table events
function M.events()
	local file = assert(io.open(helpers.driver_root() .. "/tests/fixtures/keyboard/tap_click_record_synaptics.yml", "rb"))
	local trace = assert(Record.decode(file:read("*a")))
	file:close()
	return trace.events
end

--- Replays evdev events as the keyboard hook reports them to its observer: a
--- contact per EV_ABS report and per BTN_DIGI edge, a press per key down, a
--- frame with the kernel stamp per SYN_REPORT. EV_MSC is not forwarded.
--- A contact carries the tracker's privacy context; keystats.record_pointer
--- takes no sixth argument and computes its own.
--- @param observe function (kind, code, value, source, at_us, context) -> delta|nil
--- @param events table
--- @param source string
--- @return integer clicks The clicks the deltas add up to.
function M.replay(observe, events, source)
	local clicks = 0
	local function add(delta) if delta then clicks = clicks + delta.clicks end end
	for _, event in ipairs(events) do
		if event.type == InputEvent.EV_ABS then
			add(observe("contact", event.code, event.value, source, nil, "fixture-context"))
		elseif event.type == InputEvent.EV_KEY then
			if not InputEvent.is_pointer_button(event.code) then
				add(observe("contact", event.code, event.value, source, nil, "fixture-context"))
			end
			if event.value == 1 then add(observe("press", event.code, event.value, source)) end
		elseif event.type == InputEvent.EV_SYN and event.code == InputEvent.SYN_REPORT then
			add(observe("frame", event.code, event.value, source, event.timestamp_us))
		end
	end
	return clicks
end

return M
