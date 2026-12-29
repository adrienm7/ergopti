--- tests/support/metrics/log_manager_recovery_world.lua

--- ==============================================================================
--- MODULE: Log Manager Recovery World
--- DESCRIPTION:
--- The ingest fixture extended with scripted replay, snapshot and power ports and
--- a recorded log, so a case can hold an aggregate recovery between two slices,
--- choose which step refuses, and read what the user's log would say.
---
--- FEATURES & RATIONALE:
--- 1. The staged database answers the rows a case gives it; the walk, the slicing
---    and every verdict stay the manager's own.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

local SLOTS = { "metrics.engine.reader.export", "metrics.adapters.private_copies", "metrics.engine.reader.ledger_replay", "metrics.engine.reader.rebuild_snapshot",
	"platform.system.power_source", "metrics.engine.journal.ingest_trace" }

local LEVELS = { "debug", "info", "warn", "error", "done", "success" }

local M = {}

--- Nanoseconds that exhaust one recovery slice.
M.OVER_SLICE_NS = 9 * 1000 * 1000

--- Records every log line as "level text" in world.logs.
function M.record_logs(world)
	world.logs = {}
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, message, ...)
			world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
		end
	end
end

--- @return string|nil line First recorded line holding the fragment.
function M.logged(world, fragment)
	for _, line in ipairs(world.logs) do
		if line:find(fragment, 1, true) then return line end
	end
end

--- A replay port: each step runs the next entry of world.steps, else finishes.
local function replay_port(world)
	return {
		new_state = function() return { version = 1, offset = 0 } end,
		is_state = function(state) return type(state) == "table" end,
		step = function(options)
			local step = table.remove(world.steps, 1)
			if step then return step(options) end
			return "done", world.cursor
		end,
	}
end

--- A replay step that spends its slice and asks to be called again.
function M.more(world)
	return function()
		world.clock = world.clock + M.OVER_SLICE_NS
		return "more"
	end
end

--- The staged copy the walk reads: rows are chosen by a fragment of the query.
local function stage(world)
	return {
		exec = function(_, sql)
			world.stage_sql[#world.stage_sql + 1] = sql
			-- Refused only once the walk has started: the partition clear runs first.
			local walking = #world.walked > 0
			if walking and world.stage_refuse_walk and sql:find(world.stage_refuse_walk, 1, true) then return 1 end
			if world.stage_refuse and sql:find(world.stage_refuse, 1, true) then return 1 end
			return 0
		end,
		nrows = function(_, sql)
			local found = {}
			for needle, rows in pairs(world.stage_rows) do
				if sql:find(needle, 1, true) then found = rows end
			end
			local index = 0
			return function() index = index + 1; return found[index] end
		end,
		errmsg = function() return "disk I/O error" end,
	}
end

local function snapshot_port(world)
	return {
		witness = function() if not world.blind then return {} end end,
		same = function() return not world.source_changed end,
		open = function(_, _, tables, _, _, _, register)
			world.tables = tables
			if world.open then return world.open(register) end
			return { db = stage(world), captured = {} }
		end,
		publish = function(_, device_sql, finish_sql)
			world.publications[#world.publications + 1] = { device = device_sql, sql = finish_sql }
			if world.publish then return world.publish() end
			return true, {}, false, { days = 1, longest_ns = 0 }
		end,
		close = function() return not world.close_refused end,
	}
end

--- The real ledger readers, and a foreign sync a case may script.
local function export_port(world)
	local port = package.loaded["metrics.engine.reader.export"]
	-- Loading the real reader drops the scheduler the fixture installed.
	local scheduler = package.loaded["core.events.timer_scheduler"]
	package.loaded["metrics.engine.reader.export"] = nil
	local real = helpers.load_with_stubs("metrics.engine.reader.export")
	package.loaded["metrics.engine.reader.export"] = port
	package.loaded["core.events.timer_scheduler"] = scheduler
	port._last_complete_batch_offset = real._last_complete_batch_offset
	port._typing_rollover_boundaries = real._typing_rollover_boundaries
	port.sync_foreign_data_sql = function(on_applied)
		if world.sync then return world.sync(on_applied) end
		return world.foreign
	end
end

local function install(world)
	export_port(world)
	world.steps, world.cursor = {}, { offset = 0 }
	world.stage_rows, world.stage_sql, world.publications = {}, {}, {}
	world.battery, world.power_reads = false, 0
	M.record_logs(world)
	local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
	writer.SYNCHRONOUS_PRAGMA = "PRAGMA synchronous = FULL;"
	writer.quarantine_db = function() world.quarantines = (world.quarantines or 0) + 1 end
	package.loaded["metrics.engine.reader.ledger_replay"] = replay_port(world)
	package.loaded["metrics.engine.reader.rebuild_snapshot"] = snapshot_port(world)
	package.loaded["platform.system.power_source"] = {
		on_battery = function() world.power_reads = world.power_reads + 1; return world.battery end,
	}
	local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
	world.entries = {}
	for _, name in ipairs({ "walk_typing", "walk_app_switch", "walk_window_switch", "walk_system_event" }) do
		local walk = aggregator[name]
		aggregator[name] = function(entry)
			world.entries[#world.entries + 1] = entry
			return walk(entry)
		end
	end
	package.loaded["metrics.engine.privacy.text_cipher"].decrypt = function(value)
		if world.decrypt then return world.decrypt(value) end
		return value
	end
end

--- Publishes this computer as the device "mine", so rows can name it.
function M.known_device(world)
	world.devices = { "mine" }
	world.files["/virtual/metrics/by_device/mine/device.json"] =
		require("hs.json").encode({ device_id = "mine", host_signature = "HOST-UUID-1234" })
end

--- Makes the cache one of an older revision, so init starts a recovery.
function M.outdated(world)
	world.rows.aggregate_cache_revision = { { value = "5" } }
end

--- Makes a ledger replay pending with the given number of unfinished slices.
function M.replaying(world, slices)
	world.rows.local_ledger_replay = { { value = '{"version":1,"offset":0}' } }
	for index = 1, slices do world.steps[index] = M.more(world) end
end

--- Fires the next armed timer.
--- @return number|nil delay The delay it had been armed with.
function M.fire(world)
	for _, handle in ipairs(world.timers) do
		if handle.timer then
			handle.timer = nil
			handle.callback()
			return handle.delay
		end
	end
end

--- Runs body with a manager whose recovery ports are scripted.
--- @param before function|nil Changes the world before M.init().
--- @param body function Receives (manager, world, state).
function M.with(before, body)
	helpers.with_stub_scope(SLOTS, function()
		with_manager(body, function(world, state)
			install(world)
			if before then before(world, state) end
		end)
	end)
end

return M
