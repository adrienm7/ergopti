--- tests/support/platform/system_shell_box.lua

--- ==============================================================================
--- MODULE: Machine With Chosen Programs
--- DESCRIPTION:
--- Runs the shell text an adapter ships in a real shell, on a machine that has
--- only the programs a case gives it: each stand-in records how it was called,
--- the base utilities are the host's own, and every other program is missing.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local ProgramBox = require("tests.support.core.program_box")
local Shell = require("core.process.adapters.shell_runner")
local uv = require("luv")

-- The utilities a shipped text may use whatever the desktop offers.
local BASE = { "mktemp", "grep", "sed", "sleep", "rm", "cp", "mv", "tail", "od", "tr", "env", "sh" }

local EXECUTABLE = tonumber("755", 8)

--- Reads a whole file.
--- @param path string
--- @return string|nil content nil when there is no such file.
function M.read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("*a")
	file:close()
	return content
end

--- Writes a whole file.
--- @param path string
--- @param content string
function M.write(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

--- Names the entries of a folder, sorted.
--- @param folder string
--- @return table names
function M.entries(folder)
	local names, scan = {}, assert(uv.fs_scandir(folder))
	for name in function() return (uv.fs_scandir_next(scan)) end do names[#names + 1] = name end
	table.sort(names)
	return names
end

--- Links the host's base utilities into the box.
local function link_base(bin)
	for _, name in ipairs(BASE) do
		local target = name == "sh" and "/bin/sh" or helpers.program(name)
		assert(uv.fs_symlink(target, bin .. "/" .. name))
	end
end

--- Runs a shipped script in the box.
--- @param box table
--- @param script string The text, its programs still named or already filled.
--- @param arguments table The script's positional arguments.
--- @param variables table name -> string: the whole environment besides PATH, TMPDIR and BOX.
--- @return integer code, string output Its exit code and what it printed.
local function run(box, script, arguments, variables)
	local words = { helpers.program("env"), "-i", "PATH=" .. box.bin, "TMPDIR=" .. box.tmp, "BOX=" .. box.root }
	for name, value in pairs(variables) do words[#words + 1] = name .. "=" .. value end
	for _, word in ipairs({ "/bin/sh", "-c", ProgramBox.move(script, box.bin, true), "box" }) do words[#words + 1] = word end
	for _, word in ipairs(arguments) do words[#words + 1] = word end
	for index, word in ipairs(words) do words[index] = Shell.quote(word) end
	local pipe = assert(io.popen("{ " .. table.concat(words, " ") .. "; } 2>/dev/null </dev/null; printf 'exit:%s' \"$?\""))
	local output, code = pipe:read("*a"):match("^(.*)exit:(%d+)$")
	pipe:close()
	return tonumber(code), output
end

--- Runs a body in a new box, then removes the box.
--- @param programs table name -> the shell body of its stand-in; $BOX names the box's folder.
--- @param body function Receives the box { root, bin, tmp, out, run, calls }: run(script, arguments,
---   variables) gives the exit code and the output, calls() the lines « name arguments » in order.
function M.open(programs, body)
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-box-XXXXXX"))
	local box = { root = root, bin = root .. "/bin", tmp = root .. "/tmp", out = root .. "/capture.png", run = run }
	assert(uv.fs_mkdir(box.bin, EXECUTABLE))
	assert(uv.fs_mkdir(box.tmp, EXECUTABLE))
	link_base(box.bin)
	for name, text in pairs(programs) do
		local path = box.bin .. "/" .. name
		assert(uv.fs_lstat(path) == nil or uv.fs_unlink(path))
		M.write(path, "#!/bin/sh\nprintf '%s\\n' \"" .. name .. " $*\" >> \"$BOX/calls\"\n" .. text .. "\n")
		assert(uv.fs_chmod(path, EXECUTABLE))
	end
	function box.calls()
		local lines = {}
		for line in (M.read(root .. "/calls") or ""):gmatch("[^\n]+") do lines[#lines + 1] = line end
		return lines
	end
	local ok, failure = xpcall(body, debug.traceback, box)
	os.execute(helpers.program("rm") .. " -rf " .. Shell.quote(root))
	if not ok then error(failure, 0) end
end

return M
