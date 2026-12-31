-- tools/bench/word-two-mistakes.lua

--- ==============================================================================
--- MODULE: Two Mistakes In A Word, Timed Replay
--- DESCRIPTION:
--- Runs the replay of the word engine of one tree (replay_context_cases.lua, mode
--- cases) and times each answer: the time from the line it reads to the answer it
--- writes. A line marked « time » is timed; the others, a keyboard for one, are
--- only answered. Writes one line for each: the microseconds or « - », a tab, the
--- answer.
---
--- FEATURES & RATIONALE:
--- 1. The tree's own replay answers, so any tree is measured the same way, one
---    from before this measure included.
--- 2. os.clock is the time of this process: what the machine gives to others
---    while a question runs is not counted.
--- 3. The setup of the driver comes first: the collector pacing of macOS, the
---    interpreted engine of Linux (each with apply()), or « - » for none.
---
--- USAGE: lua word-two-mistakes.lua <setup.lua|-> <replay.lua> <engine> <generated> <shared> <catalog> [fr=french …]
--- ==============================================================================

local setup = assert(arg[1], "the setup of the driver, or -")
local replay = assert(arg[2], "the replay of the tree")
if setup ~= "-" then dofile(setup).apply() end

local stdout = io.stdout
local timed, started = false, 0

io.stdin = {
	lines = function()
		local lines = io.lines()
		return function()
			local line = lines()
			if line == nil then return nil end
			timed = line:sub(1, 5) == "time\t"
			if timed then line = line:sub(6) end
			started = os.clock()
			return line
		end
	end,
}
io.stdout = {
	setvbuf = function() end,
	flush = function() stdout:flush() end,
	write = function(_, answer, ending)
		local spent = os.clock() - started
		stdout:write(timed and string.format("%.0f", spent * 1e6) or "-", "\t", answer, ending)
	end,
}

local replayed = {}
for i = 3, #arg do replayed[#replayed + 1] = arg[i] end
arg = { [0] = replay, "cases", (table.unpack or unpack)(replayed) }
stdout:setvbuf("full")
dofile(replay)
stdout:flush()
