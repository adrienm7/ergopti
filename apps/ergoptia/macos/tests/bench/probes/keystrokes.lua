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

return function(ctx)
	local hs, World = ctx.hs, ctx.world
	local has_luv, luv = pcall(require, "luv")
	local now_ns = has_luv and luv.hrtime or function() return os.clock() * 1e9 end
	local types = hs.eventtap.event.types

	--- The started taps that watch one event type, in delivery order.
	local function taps_for(event_type)
		local found = {}
		for _, tap in ipairs(hs.eventtap.__taps) do
			for _, watched in ipairs(tap.enabled and tap.types or {}) do
				if watched == event_type then found[#found + 1] = tap; break end
			end
		end
		return found
	end

	--- One physical key event: the readers and the setters the taps use, the
	--- setters changing what the next reader sees as a CGEvent does.
	local function event_of(event_type, keycode, flags, char)
		local event = { typed = char, code = keycode, held = flags }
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
		if ctx.wrap_event then ctx.wrap_event(event) end
		return event
	end

	-- A readable text field in the front window: without one every key passes
	-- through unclassified and no hotstring work is measured.
	local function watcher()
		local owner = {}
		function owner:start() return self end
		function owner:stop() return self end
		return owner
	end
	hs.host.idleTime = function() return 0 end
	local field = { attributeValue = function(_, name)
		if name == "AXRole" then return "AXTextArea" end
		return nil
	end }
	local application = hs.application.frontmostApplication()
	function application.name() return "TextEdit" end
	function application.pid() return FIELD_PID end
	application.newWatcher = watcher
	local window = {
		id = function() return 1 end, title = function() return "Untitled" end,
		application = function() return application end, newWatcher = watcher,
	}
	hs.window.focusedWindow = function() return window end
	local element = hs.axuielement.applicationElementForPID(FIELD_PID)
	element.attributeValue = function(_, name)
		if name == "AXFocusedUIElement" then return field end
		if name == "AXFocusedWindow" then return window end
		return nil
	end

	-- Which physical key types which character under the layout the driver runs:
	-- asked of the layout emulation itself, so the text follows any default.
	local Emulation = require("layouts.engine.registry.emulation")
	local keys = {}
	for _, flags in ipairs(LEVELS) do
		for keycode = 0, LAST_TYPING_KEYCODE do
			local press = event_of(types.keyDown, keycode, flags, "")
			local typed = not Emulation.key_down(press, keycode) and press.typed or ""
			Emulation.key_up(event_of(types.keyUp, keycode, flags, ""), keycode)
			if typed ~= "" and keys[typed] == nil then keys[typed] = { code = keycode, flags = flags } end
		end
	end
	Emulation.reset()

	local characters, missing = {}, {}
	for char in (TEXT:rep(REPEATS) .. EXPANSIONS:rep(REPEATS)):gmatch(UTF8_CHARACTER) do
		if keys[char] then characters[#characters + 1] = char else missing[char] = true end
	end
	for char in pairs(missing) do ctx.report("no key types " .. char) end

	--- Types the whole text once.
	--- @param measure function Returns a counter read before and after each step.
	--- @return table down, table up, table loop, integer consumed
	local function type_text(measure)
		local down, up, loop, consumed = {}, {}, {}, 0
		for index, char in ipairs(characters) do
			local press, release = event_of(types.keyDown, keys[char].code, keys[char].flags, ""),
				event_of(types.keyUp, keys[char].code, keys[char].flags, "")
			local down_taps, up_taps = taps_for(types.keyDown), taps_for(types.keyUp)
			if ctx.before_key then ctx.before_key(index, char) end
			local started = measure()
			for _, tap in ipairs(down_taps) do
				if tap.fn(press) == true then consumed = consumed + 1; break end
			end
			local pressed = measure()
			if ctx.after_key then ctx.after_key(index, char) end
			for _, tap in ipairs(up_taps) do
				if tap.fn(release) == true then break end
			end
			local released = measure()
			ctx.idle(KEY_INTERVAL_SEC)
			local settled = measure()
			down[index], up[index], loop[index] = pressed - started, released - pressed, settled - released
		end
		return down, up, loop, consumed
	end

	--- Reports one distribution.
	local function distribution(name, unit, scale, values)
		local sum = 0
		for _, value in ipairs(values) do sum = sum + value end
		table.sort(values)
		local function at(quantile) return values[math.max(1, math.ceil(#values * quantile))] / scale end
		ctx.report(string.format("%s n=%d mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f %s", name, #values,
			sum / #values / scale, at(0.5), at(0.95), at(0.99), values[#values] / scale, unit))
	end

	ctx.report(string.format("taps keyDown=%d keyUp=%d heap=%.1f MB", #taps_for(types.keyDown),
		#taps_for(types.keyUp), collectgarbage("count") / 1024))
	-- Warm: first uses compile lazily required modules.
	type_text(now_ns)
	collectgarbage("collect")
	collectgarbage("stop")
	local down, up, loop, consumed = type_text(function() return collectgarbage("count") * 1024 end)
	collectgarbage("restart")
	ctx.report("consumed=" .. consumed)
	distribution("alloc.keyDown", "bytes", 1, down)
	distribution("alloc.keyUp", "bytes", 1, up)
	distribution("alloc.runloop", "bytes", 1, loop)
	collectgarbage("collect")
	down, up, loop = type_text(now_ns)
	distribution("time.keyDown", "us", 1e3, down)
	distribution("time.keyUp", "us", 1e3, up)
	distribution("time.runloop", "us", 1e3, loop)
	-- A profile of the key-down work alone, when asked: the runner passes it
	-- through the environment because the child is a separate process.
	local extension = os.getenv("ERGOPTI_KEYSTROKE_PROBE_EXTENSION")
	if extension and extension ~= "" then dofile(extension)(ctx, type_text, now_ns) end
end
