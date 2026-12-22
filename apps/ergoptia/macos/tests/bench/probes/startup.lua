--- tests/bench/probes/startup.lua

--- ==============================================================================
--- MODULE: Startup Probe
--- DESCRIPTION:
--- What one boot of the driver costs until its first key is handled, and what the
--- controlled quit before a reload adds. tests/bench/bench_booted_driver.lua runs
--- it in a fresh process per sample and builds the distribution.
---
--- FEATURES & RATIONALE:
--- 1. A reload is that quit followed by the same boot in a new Lua state: the
---    host reads every file again, so nothing is kept between the two but the
---    system's file cache.
--- 2. The native part of a launch (the process, its frameworks, a cold disk) is
---    outside Lua and outside these figures.
--- ==============================================================================

local Machine = require("tests.bench.probes.typing_machine")

local NANOSECONDS_PER_MS = 1e6
-- The key of « a » on an ANSI keyboard: any letter will do.
local FIRST_KEY = { code = 0, flags = {} }

return function(ctx)
	local hs, now_ns = ctx.hs, ctx.now_ns
	local types = hs.eventtap.event.types
	Machine.focus_text_field(hs)
	local taps = Machine.taps_for(hs, types.keyDown)
	assert(#taps > 0, "no tap watches the keyboard when the boot returns")
	local started = now_ns()
	Machine.deliver(taps, Machine.event_of(hs, types.keyDown, FIRST_KEY))
	local first_key_ns = now_ns() - started
	started = now_ns()
	hs.shutdownCallback()
	local quit_ns = now_ns() - started
	ctx.report(string.format("sample boot=%.3f first_key=%.3f quit=%.3f ms", ctx.boot_ns / NANOSECONDS_PER_MS,
		first_key_ns / NANOSECONDS_PER_MS, quit_ns / NANOSECONDS_PER_MS))
end
