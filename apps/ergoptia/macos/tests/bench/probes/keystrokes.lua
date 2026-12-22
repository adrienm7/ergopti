--- tests/bench/probes/keystrokes.lua

--- ==============================================================================
--- MODULE: Keystroke Probe
--- DESCRIPTION:
--- Types a fixed French text into a booted driver, one physical key-down and
--- key-up per character, and reports what each key costs inside the event taps
--- and in the run-loop work it leaves behind. Loaded by tests/e2e/boot's child
--- for the bench_keystrokes action; tests/bench/bench_booted_driver.lua runs it.
---
--- FEATURES & RATIONALE:
--- 1. Whole path: every started tap receives the event in order (hotstrings,
---    metrics capture, tap-holds), over the catalogue the boot registered, so
---    nothing a real key pays in Lua is left out. Native calls are doubles.
--- 2. Two passes: allocations are counted with the collector stopped, latency is
---    timed with it running, so a collection step shows in the tail as it does
---    in Hammerspoon.
--- 3. The screen is not replayed: an expansion's returned events are the
---    driver's output, already counted by the tap that built them.
--- 4. ERGOPTI_KEYSTROKE_PROBE_EXTENSION names a Lua file that receives
---    (ctx, type_text, now_ns) after the report, for a profile of the same keys:
---    ctx.before_key and ctx.after_key(index, character) surround each key-down.
--- ==============================================================================

local TEXT = "Bonjour, je voudrais savoir si la réunion de demain est maintenue. "
	.. "Merci de me confirmer rapidement ! Le dossier avance bien et l'équipe propose "
	.. "une nouvelle version avant vendredi ; nous verrons ensuite pour la suite. "
-- Triggers of the shipped catalogue, each completed by the magic key.
local EXPANSIONS = "bjr★ cad★ dc★ pex★ tlm★ "
local REPEATS = 3
local KEY_INTERVAL_SEC = 0.12
local UTF8_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"
-- Highest macOS virtual key code of the typing block, scanned for each character.
local LAST_TYPING_KEYCODE = 50
-- Flag sets a character can need, plainest first.
local LEVELS = { {}, { shift = true }, { alt = true }, { shift = true, alt = true } }
local FIELD_PID = 4243





-- =====================================
-- =====================================
-- ======= 1/ The typing machine =======
-- =====================================
-- =====================================

--- One physical key event: the readers and the setters the taps use, the setters
--- changing what the next reader sees as a CGEvent does.
local function event_of(hs, event_type, key)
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
local function focus_text_field(hs)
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
			local press = event_of(hs, types.keyDown, key)
			local typed = not Emulation.key_down(press, keycode) and press.typed or ""
			Emulation.key_up(event_of(hs, types.keyUp, key), keycode)
			if typed ~= "" and keys[typed] == nil then keys[typed] = key end
		end
	end
	Emulation.reset()
	return keys
end

--- The text's keys, in order. A character no key types is reported, not faked.
local function keys_to_press(ctx)
	local keys, presses, missing = keys_by_character(ctx.hs), {}, {}
	for character in (TEXT:rep(REPEATS) .. EXPANSIONS:rep(REPEATS)):gmatch(UTF8_CHARACTER) do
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
local function taps_for(hs, event_type)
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
local function deliver(taps, event)
	for _, tap in ipairs(taps) do
		if tap.fn(event) == true then return true end
	end
	return false
end





-- ==============================
-- ==============================
-- ======= 2/ Measurement =======
-- ==============================
-- ==============================

--- Builds the function that types the whole text once.
--- @return function type_text (measure) -> down, up, loop, consumed; `measure`
---         returns a counter, read before and after each step.
local function typist(ctx)
	local hs, presses = ctx.hs, keys_to_press(ctx)
	local types = hs.eventtap.event.types
	return function(measure)
		local down, up, loop, consumed = {}, {}, {}, 0
		for index, press in ipairs(presses) do
			local key_down, key_up = event_of(hs, types.keyDown, press.key), event_of(hs, types.keyUp, press.key)
			local down_taps, up_taps = taps_for(hs, types.keyDown), taps_for(hs, types.keyUp)
			if ctx.before_key then ctx.before_key(index, press.character) end
			local started = measure()
			if deliver(down_taps, key_down) then consumed = consumed + 1 end
			local pressed = measure()
			if ctx.after_key then ctx.after_key(index, press.character) end
			local releasing = measure()
			deliver(up_taps, key_up)
			local released = measure()
			ctx.idle(KEY_INTERVAL_SEC)
			local settled = measure()
			down[index], up[index], loop[index] = pressed - started, released - releasing, settled - released
		end
		return down, up, loop, consumed
	end
end

--- Reports one distribution.
local function report_distribution(ctx, name, unit, scale, values)
	local sum = 0
	for _, value in ipairs(values) do sum = sum + value end
	table.sort(values)
	local function at(quantile) return values[math.max(1, math.ceil(#values * quantile))] / scale end
	ctx.report(string.format("%s n=%d mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f %s", name, #values,
		sum / #values / scale, at(0.5), at(0.95), at(0.99), values[#values] / scale, unit))
end

return function(ctx)
	local has_luv, luv = pcall(require, "luv")
	local now_ns = has_luv and luv.hrtime or function() return os.clock() * 1e9 end
	local types = ctx.hs.eventtap.event.types
	focus_text_field(ctx.hs)
	local type_text = typist(ctx)

	ctx.report(string.format("taps keyDown=%d keyUp=%d heap=%.1f MB", #taps_for(ctx.hs, types.keyDown),
		#taps_for(ctx.hs, types.keyUp), collectgarbage("count") / 1024))
	-- Warm: first uses compile lazily required modules.
	type_text(now_ns)
	collectgarbage("collect")
	collectgarbage("stop")
	local down, up, loop, consumed = type_text(function() return collectgarbage("count") * 1024 end)
	collectgarbage("restart")
	ctx.report("consumed=" .. consumed)
	report_distribution(ctx, "alloc.keyDown", "bytes", 1, down)
	report_distribution(ctx, "alloc.keyUp", "bytes", 1, up)
	report_distribution(ctx, "alloc.runloop", "bytes", 1, loop)
	collectgarbage("collect")
	down, up, loop = type_text(now_ns)
	report_distribution(ctx, "time.keyDown", "us", 1e3, down)
	report_distribution(ctx, "time.keyUp", "us", 1e3, up)
	report_distribution(ctx, "time.runloop", "us", 1e3, loop)

	local extension = os.getenv("ERGOPTI_KEYSTROKE_PROBE_EXTENSION")
	if extension and extension ~= "" then dofile(extension)(ctx, type_text, now_ns) end
end
