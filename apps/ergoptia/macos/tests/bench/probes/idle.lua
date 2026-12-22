--- tests/bench/probes/idle.lua

--- ==============================================================================
--- MODULE: Idle Probe
--- DESCRIPTION:
--- Leaves a booted driver alone for ten virtual minutes and reports how often it
--- wakes up, what each timer owner costs and how many programs it starts: what a
--- laptop on battery pays while nobody types. Loaded by tests/e2e/boot's child
--- for the bench_idle action; tests/bench/bench_booted_driver.lua runs it.
--- ==============================================================================

local IDLE_SEC = 600
local LISTED_OWNERS = 25

return function(ctx)
	local hs, World = ctx.hs, ctx.world
	hs.host.idleTime = function() return IDLE_SEC end
	local owners, wakeups = {}, 0
	World.on_timer = function(timer, cpu_sec)
		local info = debug.getinfo(timer.fn, "S")
		local owner = timer.origin or (info.source:gsub("^@", "") .. ":" .. info.linedefined)
		if owner:sub(1, #ctx.app_root) == ctx.app_root then owner = owner:sub(#ctx.app_root + 2) end
		local row = owners[owner] or { count = 0, cpu = 0 }
		owners[owner] = row
		row.count, row.cpu, wakeups = row.count + 1, row.cpu + cpu_sec, wakeups + 1
	end
	local heap_before = collectgarbage("count")
	local started = os.clock()
	ctx.idle(IDLE_SEC)
	local cpu = os.clock() - started
	World.on_timer = nil
	collectgarbage("collect")
	ctx.report(string.format("idle %d s: wakeups/min=%.0f cpu=%.1f ms/min heap %.1f -> %.1f MB", IDLE_SEC,
		wakeups * 60 / IDLE_SEC, cpu * 1000 * 60 / IDLE_SEC, heap_before / 1024, collectgarbage("count") / 1024))
	local rows = {}
	for owner, row in pairs(owners) do rows[#rows + 1] = { owner = owner, count = row.count, cpu = row.cpu } end
	table.sort(rows, function(left, right) return left.count > right.count end)
	for index = 1, math.min(LISTED_OWNERS, #rows) do
		local row = rows[index]
		ctx.report(string.format("%7.1f/min %8.2f ms/min  %s", row.count * 60 / IDLE_SEC,
			row.cpu * 1000 * 60 / IDLE_SEC, row.owner))
	end
end
