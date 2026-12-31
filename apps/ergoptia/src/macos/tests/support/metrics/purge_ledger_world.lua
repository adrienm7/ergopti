--- tests/support/metrics/purge_ledger_world.lua

--- ==============================================================================
--- MODULE: Purge Ledger World
--- DESCRIPTION:
--- Owns one temporary metrics folder for a case, runs the driver over it one
--- process at a time (purge_ledger_child.lua) and reads the files it leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote
local json = require("core.text.engine.json")

local M = {}

--- Typed before the purge: no byte of it may stay in this device's files.
M.PURGED = "qzjwkvpurged"
--- Instants far on each side of any purge the suite can run.
M.BEFORE = "2020-03-04 10:00:00.000"
M.LATER = "2099-01-02 10:00:00.000"

local RUNNER = [[
import importlib.util,json,os,sys
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location('rebuild_bridge',root/'tests/support/keystats/rebuild_sqlite_bridge.py')
bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
tmp=Path(sys.argv[3])
(tmp/'home').mkdir(exist_ok=True)
os.environ['HOME']=str(tmp/'home')
print(json.dumps(bridge.run_fixture(sys.argv[2],root/'tests/support/metrics/purge_ledger_child.lua',root,tmp)))
]]

local function shell(command)
	local pipe = assert(io.popen(command .. " 2>&1", "r"))
	local output = pipe:read("*a")
	return output, pipe:close()
end

--- @return string content Empty only for an empty file; a missing one raises.
function M.read(path)
	local file = assert(io.open(path, "rb"), "missing file " .. path:match("[^/]+/[^/]+$"))
	local content = file:read("a")
	file:close()
	return content
end

function M.append(path, content)
	local file = assert(io.open(path, "ab"))
	assert(file:write(content))
	assert(file:close())
end

--- What the daily copy of purge_copy_ports.lua holds of one device's ledger.
--- @param world table The case's world.
--- @param device_id string
--- @return string
function M.copied(world, device_id)
	return (shell("tar -xOf " .. quote(world.temporary .. "/cloud") .. "/*-macos-*.backup " .. quote("./" .. device_id .. "/data.sql")))
end

--- A row as the hot path journals it.
function M.journal_line(ts, text)
	return json.encode({ type = "typing", timestamp = ts, app = "Editor", text = text,
		events = { { text, 100, {} } } }) .. "\n"
end

--- @param ts string The row's instant.
--- @param text string Its typed text.
--- @return table rows One row of a type step.
function M.row(ts, text) return { ts = ts, text = text } end

--- Runs one case over its own folder, removed afterwards.
--- @param body function Receives the world.
function M.with(body)
	local temporary = os.tmpname()
	os.remove(temporary)
	assert(os.execute("mkdir -p " .. quote(temporary .. "/metrics")))
	local world = { temporary = temporary, metrics = temporary .. "/metrics", ids = {} }

	--- Runs the driver once. A purge never writes typed text to the log.
	--- @param plan table { device, steps, stop_at_replace, refuse_replace, watch_word, vault_word,
	---   copy = true for a run with the real safety copy, then vault_locked, stop_at_copy,
	---   refuse_copy_state and plug = true to give its folder back during an off run }
	--- @return table outcome
	function world.run(plan)
		plan.device = plan.device or "a"
		if plan.off then plan.off_id = world.ids[plan.device] end
		-- A step's name travels as a member: JSON has no table that is both.
		local steps = {}
		for index, step in ipairs(plan.steps or {}) do steps[index] = { act = step[1], rows = step.rows } end
		plan.steps = #steps > 0 and steps or nil
		local command = "PURGE_PLAN=" .. quote(json.encode(plan)) .. " python3 -c " .. quote(RUNNER) .. " "
			.. quote((helpers.driver_root():gsub("/$", ""))) .. " " .. quote(os.getenv("LUA") or arg[-1])
			.. " " .. quote(temporary)
		local output, ok = shell(command)
		helpers.assert_eq(ok, true, output)
		local outcome = assert(json.decode(output), output)
		for _, line in ipairs(outcome.logs or {}) do
			helpers.assert_true(line:find(M.PURGED, 1, true) == nil, "a log line holds typed text")
		end
		world.ids[plan.device] = outcome.device_id
		return outcome
	end

	function world.folder(device) return world.metrics .. "/by_device/" .. world.ids[device or "a"] .. "/" end
	function world.ledger(device) return M.read(world.folder(device) .. "data.sql") end

	--- @return table names Files under the folder that hold the word, relative to it.
	function world.holding(word, folder)
		local names = {}
		local listing = shell("find " .. quote(folder or world.metrics) .. " -type f")
		for path in listing:gmatch("[^\n]+") do
			if M.read(path):find(word, 1, true) then names[#names + 1] = path:sub(#world.metrics + 2) end
		end
		table.sort(names)
		return names
	end

	--- Loses the disposable cache, as a cleared temporary folder does.
	function world.lose_cache(device) assert(os.execute("rm -rf " .. quote(temporary .. "/cache-" .. (device or "a")))) end

	local ok, failure = xpcall(body, debug.traceback, world)
	os.execute("rm -rf " .. quote(temporary))
	if not ok then error(failure, 0) end
end

--- Checks that a ledger is made of its heading and complete batches. Only the
--- last batch may be empty: it keeps the newest consumed position.
function M.assert_framed(ledger)
	helpers.assert_true(ledger:find("^%-%- [^\n]*metrics [^\n]*schema_version %d+\n") ~= nil, "the heading stays first")
	local open, statements, batches, empty_at = false, 0, 0, nil
	for line in ledger:gmatch("[^\n]+") do
		if line == "BEGIN TRANSACTION;" then
			helpers.assert_eq(open, false, "a transaction opens inside another")
			open, statements = true, 0
		elseif line == "COMMIT;" then
			helpers.assert_eq(open, true, "a COMMIT without its BEGIN")
			open, batches = false, batches + 1
			if statements == 0 then
				helpers.assert_eq(empty_at, nil, "two empty batches stay")
				empty_at = batches
			end
		elseif line:find("^INSERT") then
			helpers.assert_eq(open, true, "a row outside any transaction")
			statements = statements + 1
		end
	end
	helpers.assert_eq(open, false, "the last batch is cut")
	helpers.assert_true(empty_at == nil or empty_at == batches, "an emptied batch stays")
	return batches
end

return M
