-- tools/coverage/lua/luajit_code.lua

--- ==============================================================================
--- MODULE: LuaJIT Code Lines
--- DESCRIPTION:
--- Lists the functions of Lua files, and the lines of each that hold code
--- control can reach, as LuaJIT compiles them.
---
--- USAGE: luajit luajit_code.lua <list of files>
--- Prints a « F <file> » row per file, then one row per function: its first
--- line, its last line, its reachable lines.
---
--- FEATURES & RATIONALE:
--- 1. The bytecode is walked from the function's entry: an instruction no path
---    reaches is not code a test forgot.
--- 2. A comparison runs the jump that follows it, so that jump fires no line of
---    its own and its line is not asked for.
--- ==============================================================================

local util, bit = require("jit.util"), require("bit")
local names = require("jit.vmdef").bcnames
local JUMP_BIAS = 0x8000

local function set(list)
	local found = {}
	for name in list:gmatch("%S+") do found[name] = true end
	return found
end
local COMPARISONS = set("ISLT ISGE ISLE ISGT ISEQV ISNEV ISEQS ISNES ISEQN ISNEN ISEQP ISNEP ISTC ISFC IST ISF")
local ENDS = set("RET RET0 RET1 RETM CALLT CALLMT")
local JUMPS = set("JMP UCLO ISNEXT")
local LOOPS = set("FORI JFORI FORL IFORL JFORL ITERL IITERL JITERL")

local function reachable(proto)
	local lines, seen, pending = {}, {}, { 1 }
	local function target(ins, pc) return pc + 1 + bit.rshift(ins, 16) - JUMP_BIAS end
	while #pending > 0 do
		local pc = table.remove(pending)
		local ins = not seen[pc] and util.funcbc(proto, pc)
		if ins then
			seen[pc] = true
			lines[util.funcinfo(proto, pc).currentline] = true
			local at = bit.band(ins, 0xff) * 6
			local name = names:sub(at + 1, at + 6):match("%S+")
			if COMPARISONS[name] then
				pending[#pending + 1] = pc + 2
				pending[#pending + 1] = target(util.funcbc(proto, pc + 1), pc + 1)
			elseif JUMPS[name] then
				pending[#pending + 1] = target(ins, pc)
			elseif not ENDS[name] then
				pending[#pending + 1] = pc + 1
				if LOOPS[name] then pending[#pending + 1] = target(ins, pc) end
			end
		end
	end
	return lines
end

local function describe(proto)
	local info, list = util.funcinfo(proto), {}
	for line in pairs(reachable(proto)) do list[#list + 1] = line end
	table.sort(list)
	print(info.linedefined, info.lastlinedefined, table.concat(list, ","))
	for index = -1, -(info.gcconsts or 0), -1 do
		local constant = util.funck(proto, index)
		if type(constant) == "proto" then describe(constant) end
	end
end

for path in io.lines((assert(arg[1], "a list of files is required"))) do
	print("F " .. path)
	describe(assert(loadfile(path)))
end
