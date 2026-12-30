--- tests/support/metrics/purge_ledger_child.lua

--- ==============================================================================
--- MODULE: Purge Ledger Child Process
--- DESCRIPTION:
--- One run of the driver's metrics, from start to quit, over real files and a
--- real SQLite served by the parent. It runs the steps its plan lists through
--- the log manager's public entry points and prints what can be observed: the
--- purge's replies and the rows of the cache.
---
--- FEATURES & RATIONALE:
--- 1. One process per run: a restart reads nothing but what reached the disk.
--- 2. A plan may stop the process, or refuse, at the moment this device's
---    data.sql is about to be replaced.
--- ==============================================================================

local root, temporary = assert(arg[1]), assert(arg[2])
local shared = root .. "/../_shared"
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path

local json = require("core.text.engine.json")
local helpers = require("tests.helpers")
local lfs = require("lfs")
local plan = assert(json.decode(assert(os.getenv("PURGE_PLAN"))))
local metrics_dir = temporary .. "/metrics"
local outcome = { kind = "done", replies = {}, logs = {}, stopped = false, replacements = 0 }
local connections = {}
-- Rounds that settle an ingest, and those after which a rewrite is taken for stuck
local SETTLED_ROUNDS, MOST_ROUNDS = 12, 2000
-- The world of a run with a safety copy (purge_copy_ports.lua), or nil
local copy_world = nil

local function finish()
	for _, db in ipairs(connections) do pcall(db.close, db) end
	io.stdout:write(json.encode(outcome) .. "\n")
	io.stdout:flush()
end

--- Ends the process where it stands: nothing is flushed or closed by the driver.
local function stop_here()
	outcome.stopped = true
	finish()
	os.exit(0)
end

--- Each device is a computer of its own, with its own home folder.
local function own_home()
	local home, getenv = temporary .. "/home/" .. plan.device, os.getenv
	os.execute("mkdir -p '" .. home .. "'")
	os.getenv = function(name) return name == "HOME" and home or getenv(name) end
end

local function copy_ports() return require("tests.support.metrics.purge_copy_ports") end

--- Ends the process around the statement a plan names, as a kill would:
--- plan.stop_before and plan.stop_after hold a part of it, and plan.cut_before
--- ends a script of several statements where that part begins.
--- @param run function fn(sql) -> result code
--- @return function exec
local function stopping_at(run)
	return function(sql)
		local cut = plan.cut_before and sql:find(plan.cut_before, 1, true)
		if cut then
			run(sql:sub(1, cut - 1))
			stop_here()
		end
		if plan.stop_before and sql:find(plan.stop_before, 1, true) then stop_here() end
		local code = run(sql)
		if plan.stop_after and sql:find(plan.stop_after, 1, true) then stop_here() end
		return code
	end
end

--- The bridge's SQLite, with the prepared statement the foreign import uses.
local function sqlite_port()
	local bridge = require("tests.support.metrics.python_fixture").sqlite_over_stdio()
	local open = bridge.open
	bridge.open = function(path, ...)
		local db = open(path, ...)
		if not db then return nil end
		connections[#connections + 1] = db
		local close, exec = db.close, db.exec
		local stopping = stopping_at(function(sql) return exec(db, sql) end)
		function db:exec(sql) return stopping(sql) end
		function db:close()
			for index, owned in ipairs(connections) do
				if owned == self then table.remove(connections, index) break end
			end
			return close(self)
		end
		function db:prepare(sql)
			local values, statement = {}, {}
			function statement:bind_values(...) values = { ... } end
			function statement:step()
				local index = 0
				return db:exec((sql:gsub("%?", function()
					index = index + 1
					return "'" .. tostring(values[index]):gsub("'", "''") .. "'"
				end)))
			end
			function statement:finalize() return 0 end
			return statement
		end
		return db
	end
	return bridge
end

--- A stand-in digest: the import only compares it with its own earlier answers.
local function hash_port()
	return { new = function()
		local digest, parts = {}, {}
		function digest:append(bytes) parts[#parts + 1] = bytes; return true end
		function digest:finish() return true end
		function digest:value()
			local state = 1469598103934665603
			local all = table.concat(parts)
			for index = 1, #all do state = (state ~ all:byte(index)) * 1099511628211 end
			return string.format("%016x", state):rep(4)
		end
		return digest
	end }
end

--- Watches the two ways the ledger's bytes can be replaced or emptied.
local function watch_ledger()
	local real_rename, real_open = os.rename, io.open
	local function own_ledger(path)
		return outcome.device_id ~= nil and type(path) == "string"
			and path:sub(-#("/by_device/" .. outcome.device_id .. "/data.sql")) == "/by_device/" .. outcome.device_id .. "/data.sql"
	end
	local function about_to_replace()
		outcome.replacements = outcome.replacements + 1
		if plan.stop_at_replace then stop_here() end
		if plan.watch_word then
			outcome.unclean_at_replace = {}
			local pipe = assert(io.popen("find '" .. metrics_dir .. "' '" .. temporary .. "/no-such' -type f 2>/dev/null"))
			for path in pipe:lines() do
				if path:match("/today%.log[^/]*$") or path:match("%.append%-journal%.json$") then
					local file = assert(real_open(path, "rb"))
					if file:read("a"):find(plan.watch_word, 1, true) then
						outcome.unclean_at_replace[#outcome.unclean_at_replace + 1] = path:match("[^/]+$")
					end
					file:close()
				end
			end
			pipe:close()
		end
	end
	os.rename = function(source, destination)
		if own_ledger(destination) then
			about_to_replace()
			if plan.refuse_replace then return nil, "replacement refused" end
		end
		return real_rename(source, destination)
	end
	io.open = function(path, mode)
		if own_ledger(path) and type(mode) == "string" and mode:sub(1, 1) == "w" and lfs.attributes(path) then
			about_to_replace()
			if plan.refuse_replace then return nil, "replacement refused" end
		end
		return real_open(path, mode)
	end
end

local function record_logs()
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "trace", "debug", "info", "warn", "error", "start", "success", "done" }) do
		logger[level] = function(_, message, ...)
			local ok, line = pcall(string.format, message, ...)
			outcome.logs[#outcome.logs + 1] = level .. " " .. (ok and line or tostring(message))
		end
	end
	logger.callback = function(_, _, callback, ...) return pcall(callback, ...) end
	package.loaded["core.logger.engine.logger"] = logger
end

--- What the open vault of a run told to seal stores: a whole envelope whose
--- payload still shows the letters of the text, so a case can look for them,
--- before the whole of it in hexadecimal.
local function envelope_of(value)
	local Codec = require("metrics.engine.privacy.vault_codec")
	local hex = value:gsub(".", function(byte) return string.format("%02x", byte:byte()) end)
	return table.concat({ Codec.MARKER, ("a"):rep(Codec.KEY_ID_HEX_LENGTH), ("0"):rep(32),
		value:gsub("%W", "") .. "/" .. hex .. "=", ("0"):rep(64) }, Codec.SEPARATOR)
end

--- @return string|nil value What envelope_of sealed, nil for anything else.
local function opened(stored)
	local _, _, payload = require("metrics.engine.privacy.vault_codec").fields(stored)
	return payload and (payload:match("/(%x+)="):gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function external_ports()
	local envelope = require("metrics.engine.privacy.text_crypto")
	package.loaded["metrics.engine.privacy.text_cipher"] = {
		is_enabled = function() return true end, is_sealing = function() return plan.sealing == true end,
		is_waiting = function() return false end, vault_state = function() return "unlocked" end, readable_keys = function() return "" end,
		encrypt = function(_, _, value) return plan.sealing and value ~= "" and envelope_of(value) or value end,
		decrypt = function(value)
			local text = opened(value)
			if text then return text end
			if not envelope.is_encrypted(value) then return value end
			return plan.vault_word or ""
		end,
	}
	package.loaded["platform.system.power_source"] = { on_battery = function() return false end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, on_exit)
		return { start = function() on_exit(0, "", ""); return true end }
	end }
end

--- The real log manager over the real filesystem adapter and SQLite.
local function load_manager(native)
	package.loaded["core.fs.adapters.file_system"] = native.make_adapter(nil, nil, nil, lfs.link)
	-- The adapter's fixture listed only its injected failures; the driver's own
	-- listing must see the real folder, or no sibling is ever found.
	package.loaded["core.fs.engine.dir"] = nil
	record_logs()
	external_ports()
	if plan.copy then
		copy_world = { plan = plan, outcome = outcome, metrics_dir = metrics_dir, temporary = temporary, stop_here = stop_here }
		copy_ports().install(copy_world)
	end
	return helpers.load_with_stubs("metrics.engine.journal.log_manager", {
		sqlite3 = sqlite_port(), json = json, hash = hash_port(),
		fs = { attributes = lfs.attributes, dir = lfs.dir, mkdir = lfs.mkdir, rmdir = lfs.rmdir,
			symlinkAttributes = lfs.symlinkattributes, link = lfs.link },
		-- The driver creates its folders through a command; every other command is
		-- the hardware identity, which names the device of this run.
		execute = function(command)
			if command:find("/bin/mkdir -p ", 1, true) then os.execute(command) return "", true end
			return "HOST-" .. plan.device .. "-0000\n", true
		end,
	})
end

--- Whether a rewrite of data.sql still has slices to run. Their number depends on the
--- speed of the host, so no fixed count of rounds stands for its end.
local function is_rewriting()
	for _, name in ipairs({ "id_repair", "purge_ledger" }) do
		local owner = package.loaded["metrics.engine.journal." .. name]
		if owner and owner.is_running() then return true end
	end
	return false
end

--- Fires the timers armed so far, then ingests, until nothing is left to do.
local function settle(manager)
	local quiet = 0
	for _ = 1, MOST_ROUNDS do
		-- Counted from the last rewrite: the end of one can call for another
		quiet = is_rewriting() and 0 or quiet + 1
		if quiet > SETTLED_ROUNDS then return end
		local timers, armed = hs.timer.__timers, #hs.timer.__timers
		for index = 1, armed do
			if timers[index].running then timers[index]:fire() end
		end
		manager.ingest_once()
	end
end

local steps = {}

function steps.type(manager, step)
	for _, row in ipairs(step.rows) do
		assert(manager.append_log({ type = "typing", timestamp = row.ts, app = "Editor", text = row.text,
			events = { { row.text, 100, {} } } }))
	end
	settle(manager)
end

function steps.purge(manager)
	local accepted = manager.request_metrics_maintenance("purge", function(ok, _, state)
		outcome.replies[#outcome.replies + 1] = { ok = ok, state = state }
	end)
	assert(accepted == true, "the purge must be accepted")
	settle(manager)
	-- A run told to stop between the tombstone and the rewrite ends here when no
	-- replacement was attempted.
	if plan.stop_at_replace then stop_here() end
end

function steps.rollover(manager)
	assert(manager.day_rollover() == true, "the day must roll over")
	settle(manager)
end

--- The metrics are switched off, the system empties the temporary folder, and
--- they are switched on again in the same session.
function steps.lose_cache_while_off(manager)
	assert(manager.stop() == true, "the metrics must stop")
	assert(os.remove(manager.get_sqlite_path()))
	assert(manager.ensure_ingest_running() == true, "the metrics must start again")
	settle(manager)
end

function steps.copy() copy_ports().first_copy(copy_world) end

--- The positions the cache keeps, as text.
local function positions(db)
	local found = {}
	for row in db:nrows("SELECT key || '=' || value AS pair FROM meta WHERE key IN "
		.. "('today_log_offset', 'today_log_date', 'local_ledger_replay') ORDER BY key") do found[#found + 1] = row.pair end
	return found
end

--- A start with the metrics off: the driver only asks for the recorded purges.
local function run_off(manager)
	local cache = temporary .. "/cache-" .. plan.device
	outcome.device_id = plan.off_id
	require("metrics.engine.journal.purge_offline").start(metrics_dir, cache, manager.local_paths)
	for round = 1, 40 do
		local timers, armed = hs.timer.__timers, #hs.timer.__timers
		for index = 1, armed do
			if timers[index].running then timers[index]:fire() end
		end
		if round == 20 and plan.plug then copy_ports().plug(copy_world) end
		if round == 20 and plan.later then copy_ports().later() end
	end
	if plan.stop_at_replace then stop_here() end
	if copy_world then copy_ports().observe(copy_world) end
	local db = assert(hs.sqlite3.open(cache .. "/" .. plan.off_id .. "/db.sqlite"))
	-- A case may leave a cache that no longer answers
	local read, found = pcall(positions, db)
	outcome.positions = read and found or nil
	db:close()
	finish()
end

local function run(native)
	own_home()
	watch_ledger()
	local manager = load_manager(native)
	-- As metrics/engine/init.lua does when it is loaded
	require("metrics.engine.journal.purge_copy").attach(function() return require("metrics.adapters.transfer_host").purge_ports() end)
	if plan.off then return run_off(manager) end
	assert(manager.init({ LOG_DIR = metrics_dir, CACHE_DIR = temporary .. "/cache-" .. plan.device,
		buffer_events = {}, buffer_text = "", rich_chunks = {}, pending_keyup = {}, session_mouse_clicks = 0,
		session_mouse_scrolls = 0, mouse_distance_px = 0, last_time = 0, last_flush_time = 0 }) == true,
		"the log manager must start: " .. table.concat(outcome.logs, " | "))
	outcome.device_id = assert(manager.get_sqlite_path():match("([^/]+)/[^/]+$"))
	settle(manager)
	for _, step in ipairs(plan.steps or {}) do steps[step.act](manager, step) end
	local writer = require("metrics.engine.journal.sqlite_writer")
	local db = assert(writer.get_db(), "the cache must be open: " .. table.concat(outcome.logs, " | "))
	outcome.rows = {}
	for row in db:nrows("SELECT text FROM events_typing WHERE device_id='" .. outcome.device_id .. "'") do
		outcome.rows[#outcome.rows + 1] = row.text
	end
	outcome.all_rows = {}
	for row in db:nrows("SELECT text FROM events_typing") do outcome.all_rows[#outcome.all_rows + 1] = row.text end
	-- Compared as sets with duplicates: two rows of one instant have no order.
	table.sort(outcome.rows)
	table.sort(outcome.all_rows)
	outcome.positions = positions(db)
	if copy_world then copy_ports().observe(copy_world) end
	manager.stop({ process_exit = true })
	finish()
end

require("tests.support.file_system_transaction_fixture").with_fixture(run)
