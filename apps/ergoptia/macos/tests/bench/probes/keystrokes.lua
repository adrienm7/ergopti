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

local Machine = require("tests.bench.probes.typing_machine")





-- ==============================
-- ==============================
-- ======= 1/ Measurement =======
-- ==============================
-- ==============================

--- Builds the function that types the whole text once.
--- @return function type_text (measure) -> down, up, loop, consumed; `measure`
---         returns a counter, read before and after each step.
local function typist(ctx)
	local hs, presses = ctx.hs, Machine.keys_to_press(ctx, TEXT:rep(REPEATS) .. EXPANSIONS:rep(REPEATS))
	local types = hs.eventtap.event.types
	return function(measure)
		local down, up, loop, consumed = {}, {}, {}, 0
		for index, press in ipairs(presses) do
			local key_down, key_up = Machine.event_of(hs, types.keyDown, press.key), Machine.event_of(hs, types.keyUp, press.key)
			local down_taps, up_taps = Machine.taps_for(hs, types.keyDown), Machine.taps_for(hs, types.keyUp)
			if ctx.before_key then ctx.before_key(index, press.character) end
			local started = measure()
			if Machine.deliver(down_taps, key_down) then consumed = consumed + 1 end
			local pressed = measure()
			if ctx.after_key then ctx.after_key(index, press.character) end
			local releasing = measure()
			Machine.deliver(up_taps, key_up)
			local released = measure()
			ctx.idle(KEY_INTERVAL_SEC)
			local settled = measure()
			down[index], up[index], loop[index] = pressed - started, released - releasing, settled - released
		end
		return down, up, loop, consumed
	end
end

return function(ctx)
	local now_ns = ctx.now_ns
	local types = ctx.hs.eventtap.event.types
	Machine.focus_text_field(ctx.hs)
	local type_text = typist(ctx)

	ctx.report(string.format("taps keyDown=%d keyUp=%d heap=%.1f MB", #Machine.taps_for(ctx.hs, types.keyDown),
		#Machine.taps_for(ctx.hs, types.keyUp), collectgarbage("count") / 1024))
	-- Warm: first uses compile lazily required modules.
	type_text(now_ns)
	collectgarbage("collect")
	collectgarbage("stop")
	local down, up, loop, consumed = type_text(function() return collectgarbage("count") * 1024 end)
	collectgarbage("restart")
	ctx.report("consumed=" .. consumed)
	Machine.report_distribution(ctx, "alloc.keyDown", "bytes", 1, down)
	Machine.report_distribution(ctx, "alloc.keyUp", "bytes", 1, up)
	Machine.report_distribution(ctx, "alloc.runloop", "bytes", 1, loop)
	collectgarbage("collect")
	down, up, loop = type_text(now_ns)
	Machine.report_distribution(ctx, "time.keyDown", "us", 1e3, down)
	Machine.report_distribution(ctx, "time.keyUp", "us", 1e3, up)
	Machine.report_distribution(ctx, "time.runloop", "us", 1e3, loop)

	local extension = os.getenv("ERGOPTI_KEYSTROKE_PROBE_EXTENSION")
	if extension and extension ~= "" then dofile(extension)(ctx, type_text, now_ns) end
end
