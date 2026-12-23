--- tests/support/core/sqlite_flush_native.lua

--- Native fixture driver for asynchronous SQLite ACKs. Production never runs a
--- nested luv loop; standalone tests explicitly own and advance their event loop.
local M = {}
local uv = require("luv")

function M.wait(keystats)
	local deadline = uv.hrtime() + 60e9
	repeat
		uv.run("nowait")
		keystats.pump_flush()
		if keystats.get_flush_status().read_safe then return not keystats.has_flush_debt() end
		uv.sleep(1)
	until uv.hrtime() >= deadline
	error("Native SQLite fixture did not observe a conclusive physical ACK")
end

function M.flush(keystats)
	keystats.flush()
	if not M.wait(keystats) then return false end
	-- Input admitted during an older immutable snapshot belongs to the next
	-- transaction. Exercise that real next dispatch, without replaying failures.
	while keystats._pending_buffer_count_for_test() > 0 do
		keystats.flush()
		if not M.wait(keystats) then return false end
	end
	return true
end

--- Closes the store as the daemon does: the flush worker is a native process
--- whose end is seen on the loop, and no fixture may exit with it still open.
function M.close(writer)
	local deadline = uv.hrtime() + 60e9
	while not writer.release_flush_transport() do
		assert(uv.hrtime() < deadline, "Native SQLite fixture did not observe the end of its flush worker")
		uv.run("nowait"); uv.sleep(1)
	end
	return writer.close_db()
end

--- Changes a fixture's deliberate fault only after its refused operation has
--- physically retired. It does not bypass the production writer's debt fence.
function M.control(writer, sql)
	local operation_ms = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
	local request = assert(require("core.fs.engine.sqlite_batch_process").start(writer.get_db_path(), sql,
		{ timeout_ms = operation_ms }))
	-- Past its own deadline the request still has to retire its process.
	local deadline = uv.hrtime() + 2 * operation_ms * 1000000
	local result
	repeat uv.run("nowait"); result = request:poll(); if not result then uv.sleep(1) end until result or uv.hrtime() >= deadline
	assert(result and result.ok, "Native SQLite fixture control was refused")
	return true
end
return M
