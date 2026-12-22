--- tests/bench/probes/journey.lua

--- ==============================================================================
--- MODULE: Hotstring Journey Probe
--- DESCRIPTION:
--- Follows shipped hotstrings through a booted driver: the keys of the trigger,
--- the tooltip its last letter shows, the magic key, and the events that carry
--- the replacement.
---
--- FEATURES & RATIONALE:
--- 1. A delay is the Lua work measured on this machine plus the wait the driver
---    asked of the clock. The clock is virtual: the wait is exact, and reported
---    apart because no faster processor shortens it.
--- 2. What the window server, the application and the screen add is not here:
---    « visible » is the moment the canvas is asked to show, and « sent » the
---    moment the tap returns the event or posts it.
--- ==============================================================================

local Machine = require("tests.bench.probes.typing_machine")

-- Triggers of the shipped catalogue, each completed by the magic key.
local TRIGGERS = { "bjr", "cad", "pex", "tlm" }
local MAGIC_KEY = "★"
local REPEATS = 40
local KEY_INTERVAL_SEC = 0.12
-- Long enough for a tooltip's delay and an expansion's paced output.
local SETTLE_SEC = 1
local MICROSECONDS, MILLISECONDS = 1e3, 1e6

--- A stopwatch over both clocks.
--- @return table watch { restart, read } ; read() -> work_ns, wait_ns
local function new_watch(ctx)
	local watch, started, clock_started = {}, 0, 0
	function watch.restart() started, clock_started = ctx.now_ns(), ctx.hs.timer.absoluteTime() end
	function watch.read() return ctx.now_ns() - started, ctx.hs.timer.absoluteTime() - clock_started end
	return watch
end

--- Stamps every key event that carries text when it is posted.
local function observe_posts(hs, on_text)
	local create = hs.eventtap.event.newKeyEvent
	hs.eventtap.event.newKeyEvent = function(...)
		local event = create(...)
		local post = event.post
		event.post = function(self, ...)
			if self.unicode and self.unicode ~= "" then on_text() end
			return post(self, ...)
		end
		return event
	end
end

local function carries_text(events)
	for _, event in ipairs(events or {}) do
		if event.unicode and event.unicode ~= "" then return true end
	end
	return false
end

return function(ctx)
	local hs = ctx.hs
	local types, watch = hs.eventtap.event.types, new_watch(ctx)
	Machine.focus_text_field(hs)
	local first, last, shown
	local function text_sent()
		local work, wait = watch.read()
		first = first or { work = work, wait = wait }
		last = { work = work, wait = wait }
	end
	observe_posts(hs, text_sent)
	ctx.world.on_canvas_show = function()
		if shown == nil then
			local work, wait = watch.read()
			shown = { work = work, wait = wait }
		end
	end

	--- Presses and releases one key, then lets `rest` seconds pass.
	--- @return number work Nanoseconds the key-down took.
	local function press(entry, rest)
		local down, up = Machine.event_of(hs, types.keyDown, entry.key), Machine.event_of(hs, types.keyUp, entry.key)
		local down_taps, up_taps = Machine.taps_for(hs, types.keyDown), Machine.taps_for(hs, types.keyUp)
		first, last, shown = nil, nil, nil
		watch.restart()
		local consumed, events = Machine.deliver(down_taps, down)
		local work = watch.read()
		if consumed and carries_text(events) then text_sent() end
		Machine.deliver(up_taps, up)
		ctx.idle(rest)
		return work
	end

	local figures = { plain = {}, completing = {}, first = {}, last = {}, waited = {}, tooltip = {}, tooltip_waited = {} }
	local function type_all(record)
		for _, trigger in ipairs(TRIGGERS) do
			local presses = Machine.keys_to_press(ctx, " " .. trigger .. MAGIC_KEY)
			for index, entry in ipairs(presses) do
				local is_last_letter, is_magic = index == #presses - 1, index == #presses
				local work = press(entry, (is_last_letter or is_magic) and SETTLE_SEC or KEY_INTERVAL_SEC)
				if is_last_letter then
					assert(shown, "no tooltip announced " .. trigger)
					record("tooltip", shown.work + shown.wait)
					record("tooltip_waited", shown.wait)
				end
				if is_magic then
					assert(first, "no text came out of " .. trigger)
					record("completing", work)
					record("first", first.work + first.wait)
					record("last", last.work + last.wait)
					record("waited", last.wait)
				else
					record("plain", work)
				end
			end
		end
	end
	-- Warm: first uses compile lazily required modules.
	type_all(function() end)
	for _ = 1, REPEATS do
		type_all(function(name, value) figures[name][#figures[name] + 1] = value end)
	end
	local function report(name, unit, scale, values) Machine.report_distribution(ctx, name, unit, scale, values) end
	report("detection_per_key_us(plain)", "us", MICROSECONDS, figures.plain)
	report("detection_per_key_us(completing)", "us", MICROSECONDS, figures.completing)
	report("expansion_trigger_to_first_char_ms", "ms", MILLISECONDS, figures.first)
	report("expansion_trigger_to_last_char_ms", "ms", MILLISECONDS, figures.last)
	report("  of which waited", "ms", MILLISECONDS, figures.waited)
	report("tooltip_trigger_to_visible_ms", "ms", MILLISECONDS, figures.tooltip)
	report("  of which waited", "ms", MILLISECONDS, figures.tooltip_waited)
end
