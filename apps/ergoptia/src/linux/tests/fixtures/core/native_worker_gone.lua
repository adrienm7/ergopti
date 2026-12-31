--- tests/fixtures/core/native_worker_gone.lua

--- A real SQLite worker is killed between two scripts, and the next one is sent
--- before the loop has seen it end. Runs alone: the signal would end its caller.
local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
local driver_root = assert(self_path:match("^(.*)/tests/fixtures/core/[^/]+$"))
package.path = driver_root .. "/?.lua;" .. driver_root .. "/?/init.lua;" .. driver_root .. "/../common/?.lua;" .. driver_root .. "/../common/?/init.lua;" .. package.path
require("tests.support.core.system_commands_init")
local uv = require("luv")
local Batch = require("core.fs.engine.sqlite_batch_process")
-- The deadline of a script is not the subject: only a hang ends one here.
local HANG_NS, TIMEOUT_MS = 60e9, 60000

require("core.lifecycle.engine.shutdown.signal_handlers").survive_closed_pipes()

local worker
local spawn = uv.spawn
uv.spawn = function(...)
	local handle, pid = spawn(...)
	worker = pid
	return handle, pid
end

local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-worker-gone-XXXXXX"))
local database = directory .. "/metrics.sqlite"
assert(uv.fs_close(assert(uv.fs_open(database, "wx", 384))))

--- Runs one script to its end.
local function run(sql)
	local request = assert(Batch.start(database, sql, { timeout_ms = TIMEOUT_MS }))
	local deadline = uv.hrtime() + HANG_NS
	while not request:poll() do
		assert(uv.hrtime() < deadline, "the script never ended")
		uv.run("nowait")
		uv.sleep(1)
	end
	return request:poll()
end

--- Whether the worker ended, without letting the loop reap it.
local function is_zombie()
	local file = io.open("/proc/" .. worker .. "/stat", "r")
	if not file then return true end
	local state = file:read("*a"):match("^.*%) (%a)")
	file:close()
	return state == "Z"
end

assert(run("CREATE TABLE t(a);").ok, "the first script")
assert(uv.kill(worker, "sigkill") == 0)
while not is_zombie() do uv.sleep(1) end
assert(not run("INSERT INTO t VALUES(1);").ok, "a script nobody read is not acknowledged")
local after = run("INSERT INTO t VALUES(2); SELECT count(*) FROM t;")
assert(after.ok and after.output:match("^1%s*$"), "the next script starts another worker")

local deadline = uv.hrtime() + HANG_NS
while not Batch.close(TIMEOUT_MS) do
	assert(uv.hrtime() < deadline, "the worker never ended")
	uv.run("nowait")
	uv.sleep(1)
end
for name in uv.fs_scandir_next, assert(uv.fs_scandir(directory)) do assert(uv.fs_unlink(directory .. "/" .. name)) end
assert(uv.fs_rmdir(directory))
