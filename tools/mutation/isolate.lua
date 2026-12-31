-- tools/mutation/isolate.lua

--- ==============================================================================
--- MODULE: A Command That Cannot Signal Everyone
--- DESCRIPTION:
--- Runs the command it is given, in its own place, once the kernel agreed to refuse
--- one request to it and to all it starts: a signal for process -1, which stands for
--- every process of the user. Nothing else changes for the command.
---
--- FEATURES & RATIONALE:
--- 1. LuaJIT starts in two milliseconds, and the tests of the mutants of one module
---    are run hundreds of thousands of times.
--- 2. Run it with « -E »: the hooks of the lane, which LUA_INIT names, are for the
---    command and not for this script.
--- ==============================================================================

local ffi = require("ffi")

ffi.cdef([[
	struct filter_step { uint16_t code; uint8_t when_true; uint8_t when_false; uint32_t value; };
	struct filter { uint16_t length; struct filter_step *steps; };
	int prctl(int option, unsigned long a, unsigned long b, unsigned long c, unsigned long d);
	int execvp(const char *file, char *const argv[]);
	char *strerror(int number);
]])

-- The number of the « kill » call and the name of the architecture, for the kernel.
local SYSTEMS = {
	x64 = { kill = 62, name = 0xC000003E },
	arm64 = { kill = 129, name = 0xC00000B7 },
}
local LOAD, IS_EQUAL, ANSWER = 0x20, 0x15, 0x06
-- Where a call says its number, its architecture and the low half of its first argument.
local NUMBER_AT, NAME_AT, TARGET_AT = 0, 4, 16
local EVERYONE = 0xFFFFFFFF
local ALLOW = 0x7FFF0000
-- « No such process »: what a user without another process would be told.
local REFUSE = 0x00050000 + 3
local NO_NEW_PRIVILEGES, SET_FILTER, FILTER_MODE = 38, 22, 2

--- Ends the process with the reason of the last failed call.
--- @param what string What failed.
local function stop(what)
	io.stderr:write("isolate.lua: ", what, ": ", ffi.string(ffi.C.strerror(ffi.errno())), "\n")
	os.exit(125)
end

local system = SYSTEMS[ffi.arch]
if ffi.os ~= "Linux" or not system then
	io.stderr:write("isolate.lua: no filter for ", ffi.os, " on ", ffi.arch, "\n")
	os.exit(125)
end

local steps = ffi.new("struct filter_step[8]", {
	{ LOAD, 0, 0, NAME_AT },
	{ IS_EQUAL, 0, 5, system.name },
	{ LOAD, 0, 0, NUMBER_AT },
	{ IS_EQUAL, 0, 3, system.kill },
	{ LOAD, 0, 0, TARGET_AT },
	{ IS_EQUAL, 0, 1, EVERYONE },
	{ ANSWER, 0, 0, REFUSE },
	{ ANSWER, 0, 0, ALLOW },
})
-- An array of one, which a call takes as an address.
local filter = ffi.new("struct filter[1]", { { 8, steps } })
if ffi.C.prctl(NO_NEW_PRIVILEGES, 1, 0, 0, 0) ~= 0 then stop("prctl") end
local address = ffi.cast("unsigned long", filter)
if ffi.C.prctl(SET_FILTER, FILTER_MODE, address, 0, 0) ~= 0 then
	stop("the filter")
end

local command = ffi.new("const char *[?]", #arg + 1)
for index = 1, #arg do command[index - 1] = arg[index] end
ffi.C.execvp(arg[1], ffi.cast("char *const *", command))
stop(arg[1])
