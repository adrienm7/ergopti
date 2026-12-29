--- tests/support/diagnostics/bench_open_handles.lua

--- ==============================================================================
--- MODULE: Bench Open Handles
--- DESCRIPTION:
--- Child set-up of the bench tests that says which files a bench left open. A
--- bench reads one file per module or pack: a handle it never closes fails it
--- under a low limit of open files, and nothing else shows it.
---
--- FEATURES & RATIONALE:
--- 1. Every file the child opens is kept with its path; at the end of the run,
---    or when the child calls os.exit, one line names each one still open whose
---    path holds the given text, then one line says the check ran.
--- 2. The check ran line proves the child got there: no line at all is no pass.
--- ==============================================================================

local M = {}

--- The line printed once the open files were looked at.
M.CHECKED = "BENCH HANDLES CHECKED"

--- The Lua source to put after the child's other set-up.
--- @param part string Text the path of a watched file holds.
--- @return string source
function M.setup(part)
	return table.concat({
		"local watched, open_io, opened, done = " .. string.format("%q", part) .. ", io.open, {}, false",
		"io.open = function(path, mode)",
		"	local handle, failure, code = open_io(path, mode)",
		"	if handle then opened[#opened + 1] = { handle = handle, path = path } end",
		"	return handle, failure, code",
		"end",
		"local function check()",
		"	if done then return end",
		"	done = true",
		"	for _, file in ipairs(opened) do",
		"		if io.type(file.handle) == 'file' and file.path:find(watched, 1, true) then",
		"			io.stdout:write('OPEN ', file.path, '\\n')",
		"		end",
		"	end",
		"	io.stdout:write(" .. string.format("%q", M.CHECKED) .. ", '\\n')",
		"	io.stdout:flush()",
		"end",
		"local report, exit = rawget(_G, 'REPORT'), os.exit",
		"function REPORT(...) check() if report then return report(...) end end",
		"os.exit = function(...) check() return exit(...) end",
	}, "\n")
end

return M
