--- tests/support/core/fs/fifo_writer.lua

--- ==============================================================================
--- MODULE: The Writer That Frees A Reader Stuck On A FIFO
--- DESCRIPTION:
--- A reader that opens a FIFO nobody writes waits forever, and so would the test
--- that catches it. This writer opens the other end after a second, so the test
--- fails instead. A reader that refuses the FIFO never needs it: `stop` ends it at
--- once, where each of these tests used to sit out the second.
--- ==============================================================================

local M = {}

--- How long a reader may stay stuck before the writer frees it, in seconds.
M.PATIENCE_S = 1

-- The writer says it opened the FIFO before it writes a byte, so a reader it freed
-- cannot return before that: its exit status would race with `stop`.
local SCRIPT = 'sleep "$3"; exec 3> "$1" || exit 1; echo opened; cat "$2" >&3'

--- Starts the writer of one FIFO.
--- @param path string The FIFO.
--- @param source string|nil The file it writes; nothing by default.
--- @return table writer `stop()` ends it and tells whether a reader had opened the FIFO.
function M.start(path, source)
	local uv = require("luv")
	local output, said, open_handles = assert(uv.new_pipe(false)), {}, 2
	local process, pid
	-- A group of its own: ending the shell alone would leave its sleep holding the pipe.
	process, pid = uv.spawn("sh", { args = { "-c", SCRIPT, "fifo-writer", path, source or "/dev/null",
		tostring(M.PATIENCE_S) }, stdio = { nil, output, nil }, detached = true }, function()
		open_handles = open_handles - 1
		process:close()
	end)
	assert(process, pid)
	assert(output:read_start(function(failure, chunk)
		assert(not failure, failure)
		if chunk then said[#said + 1] = chunk return end
		open_handles = open_handles - 1
		output:close()
	end))
	local writer = {}
	function writer.stop()
		uv.kill(-pid, "sigterm")
		while open_handles > 0 do uv.run("once") end
		return table.concat(said) ~= ""
	end
	return writer
end

return M
