--- tests/bench/probes/typing_machine.lua

--- ==============================================================================
--- MODULE: Typing Machine Of The Booted Driver Probes
--- DESCRIPTION:
--- Physical keys for a driver booted by tests/e2e/boot: which key types which
--- character, the events a tap receives, and the started taps in delivery order.
---
--- FEATURES & RATIONALE:
--- 1. The keys are asked of the layout emulation, so a probe follows any default
---    layout.
--- 2. A focused text field is part of the machine: without one every key passes
---    through unclassified and a probe measures nothing.
--- ==============================================================================

local M = {}

local UTF8_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"
-- Highest macOS virtual key code of the typing block, scanned for each character.
local LAST_TYPING_KEYCODE = 50
-- Flag sets a character can need, plainest first.
local LEVELS = { {}, { shift = true }, { alt = true }, { shift = true, alt = true } }
local FIELD_PID = 4243





-- ================================
-- ================================
-- ======= 1/ Keys and taps =======
-- ================================
-- ================================

--- One physical key event: the readers and the setters the taps use, the setters
--- changing what the next reader sees as a CGEvent does.
function M.event_of(hs, event_type, key)
	local event = { typed = "", code = key.code, held = key.flags }
	function event.getType() return event_type end
	function event.getKeyCode(self) return self.code end
	function event.setKeyCode(self, value) self.code = value; return self end
	function event.getCharacters(self) return self.typed end
	function event.setUnicodeString(self, value) self.typed = value; return self end
	function event.getFlags(self) return self.held end
	function event.setFlags(self, value) self.held = value; return self end
	function event.getProperty() return 0 end
	function event.setProperty(self) return self end
	function event.timestamp() return hs.timer.absoluteTime() end
	return event
end

--- Puts a readable text field in the front window: without one every key passes
--- through unclassified and no hotstring work is measured.
function M.focus_text_field(hs)
	local function watcher()
		local owner = {}
		function owner:start() return self end
		function owner:stop() return self end
		return owner
	end
	hs.host.idleTime = function() return 0 end
	local field = { attributeValue = function(_, name) return name == "AXRole" and "AXTextArea" or nil end }
	local application = hs.application.frontmostApplication()
	function application.name() return "TextEdit" end
	function application.pid() return FIELD_PID end
	application.newWatcher = watcher
	local window = {
		id = function() return 1 end, title = function() return "Untitled" end,
		application = function() return application end, newWatcher = watcher,
	}
	hs.window.focusedWindow = function() return window end
	local focused = { AXFocusedUIElement = field, AXFocusedWindow = window }
	hs.axuielement.applicationElementForPID(FIELD_PID).attributeValue = function(_, name) return focused[name] end
end

--- Which physical key types which character under the layout the driver runs:
--- asked of the layout emulation itself, so the text follows any default.
--- @return table keys character -> { code, flags }
local function keys_by_character(hs)
	local Emulation = require("layouts.engine.registry.emulation")
	local types, keys = hs.eventtap.event.types, {}
	for _, flags in ipairs(LEVELS) do
		for keycode = 0, LAST_TYPING_KEYCODE do
			local key = { code = keycode, flags = flags }
			-- A dead key scanned just before would compose this one.
			Emulation.reset()
			local press = M.event_of(hs, types.keyDown, key)
			local typed = not Emulation.key_down(press, keycode) and press.typed or ""
			Emulation.key_up(M.event_of(hs, types.keyUp, key), keycode)
			if typed ~= "" and keys[typed] == nil then keys[typed] = key end
		end
	end
	Emulation.reset()
	return keys
end

--- The keys of a text, in order. A character no key types is reported, not faked.
--- @param ctx table The probe's context.
--- @param text string
--- @return table presses { character, key } each.
function M.keys_to_press(ctx, text)
	local keys, presses, missing = keys_by_character(ctx.hs), {}, {}
	for character in text:gmatch(UTF8_CHARACTER) do
		if keys[character] then
			presses[#presses + 1] = { character = character, key = keys[character] }
		elseif not missing[character] then
			missing[character] = true
			ctx.report("no key types " .. character)
		end
	end
	return presses
end

--- The started taps that watch one event type, in delivery order.
function M.taps_for(hs, event_type)
	local found = {}
	for _, tap in ipairs(hs.eventtap.__taps) do
		for _, watched in ipairs(tap.enabled and tap.types or {}) do
			if watched == event_type then found[#found + 1] = tap; break end
		end
	end
	return found
end

--- Delivers one event until a tap consumes it.
--- @return boolean consumed
--- @return table|nil events What the consuming tap posts in the event's place.
function M.deliver(taps, event)
	for _, tap in ipairs(taps) do
		local consumed, events = tap.fn(event)
		if consumed == true then return true, events end
	end
	return false
end

--- Reports one distribution.
--- @param ctx table The probe's context.
--- @param name string
--- @param unit string
--- @param scale number Raw units in one reported unit.
--- @param values table Samples, sorted in place.
function M.report_distribution(ctx, name, unit, scale, values)
	local sum = 0
	for _, value in ipairs(values) do sum = sum + value end
	table.sort(values)
	local function at(quantile) return values[math.max(1, math.ceil(#values * quantile))] / scale end
	ctx.report(string.format("%s n=%d mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f %s", name, #values,
		sum / #values / scale, at(0.5), at(0.95), at(0.99), values[#values] / scale, unit))
end

return M
