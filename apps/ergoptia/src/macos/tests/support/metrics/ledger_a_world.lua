--- tests/support/metrics/ledger_a_world.lua

--- ==============================================================================
--- MODULE: Ledger Faithful Staging World
--- DESCRIPTION:
--- A staged cache and a totals double that behave like the real ones where a
--- count depends on it: transactions cannot nest, a typing query answers the id
--- range it names, an ORDER BY decides the order and a garbled statement fails.
---
--- FEATURES & RATIONALE:
--- 1. A walk that reads a row twice or drops a batch shows as a wrong total.
--- ==============================================================================

local World = require("tests.support.metrics.log_manager_recovery_world")

local M = {}

--- A ledger with one complete batch and no day boundary.
local PLAIN_LEDGER = "BEGIN TRANSACTION;\nCOMMIT;\n"

M.AT = "2026-03-04 10:00:00.000"

local QUERIES = {
	typing = "^SELECT ts, app, title, layout, events_json, id, utc_offset_min FROM events_typing WHERE ",
	app_switch = "^SELECT ts, prev_app, next_app, duration_ms, id, utc_offset_min FROM events_app_switch WHERE ",
	window_switch = "^SELECT ts, app, prev_title, next_title, duration_ms, id, utc_offset_min FROM events_window_switch WHERE ",
	system = "^SELECT ts, action, metadata_json, id, utc_offset_min FROM events_system WHERE ",
	network = "^SELECT ts, kind, meta_json, id, utc_offset_min FROM events_network WHERE ",
}

--- A stored row of any kind; `fields` overrides the defaults.
function M.row(id, fields)
	local row = { id = id, ts = M.AT, utc_offset_min = 0, app = "A", events_json = '[["a",100,{}]]' }
	for key, value in pairs(fields or {}) do row[key] = value end
	return row
end

--- @return table rows `count` rows with ids from 1.
function M.rows(count, fields)
	local list = {}
	for id = 1, count do list[id] = M.row(id, fields) end
	return list
end

--- Reads the filter and order of an event query, refusing anything else.
local function selection(rows, tail)
	local rest = tail:match("^device_id='[^']*'(.*)$")
	if not rest then error("syntax error near " .. tail) end
	local low, high = 0, math.huge
	local after, more = rest:match("^ AND id>(%d+)(.*)$")
	if after then low, rest = tonumber(after), more end
	local upto, last = rest:match("^ AND id<=(%d+)(.*)$")
	if upto then high, rest = tonumber(upto), last end
	if rest ~= "" and rest ~= " ORDER BY ts, id" then error("syntax error near " .. rest) end
	local found = {}
	for _, row in ipairs(rows or {}) do
		if row.id > low and row.id <= high then found[#found + 1] = row end
	end
	table.sort(found, function(a, b)
		if rest == "" then return a.id > b.id end
		if a.ts ~= b.ts then return a.ts < b.ts end
		return a.id < b.id
	end)
	return found
end

--- Ids of the typing rows above the bound an ownership check names.
local function ids_after(rows, sql)
	local tail = sql:match("^SELECT id FROM events_typing WHERE device_id='[^']*'(.*)$")
	local low = tail == "" and -math.huge or tonumber(tail:match("^ AND id>(%-?%d+)$") or "")
	if not low then error("syntax error near " .. sql) end
	local found = {}
	for _, row in ipairs(rows or {}) do
		if row.id > low then found[#found + 1] = { id = row.id } end
	end
	return found
end

local function answer(world, sql)
	local stored = world.stored
	if sql:find("^SELECT id FROM events_typing") then return ids_after(stored.typing, sql) end
	for kind, pattern in pairs(QUERIES) do
		local _, finish = sql:find(pattern)
		if finish then return selection(stored[kind], sql:sub(finish + 1)) end
	end
	if sql:find("^SELECT MAX%(id%) AS max_id FROM events_typing") then
		local max_id = nil
		for _, row in ipairs(stored.typing or {}) do max_id = math.max(max_id or 0, row.id) end
		return { { max_id = max_id } }
	end
	if sql:find("^SELECT os FROM devices") then return { { os = stored.os } } end
	if sql:find("^SELECT 1 AS left_over") then return {} end
	if sql == "SELECT value FROM meta WHERE key='local_data_sql_outbox'" then return { { value = stored.outbox } } end
	error("syntax error near " .. sql)
end

local function transaction(state, sql)
	if sql:find("^BEGIN") then
		if state.open then return 1 end
		state.open = true
	elseif sql == "COMMIT;" or sql == "ROLLBACK;" then
		if not state.open then return 1 end
		state.open = false
	end
	return 0
end

--- The staged database. `world.refuse_stage(sql)` refuses a statement.
local function database(world)
	local state = { open = false }
	world.stage = state
	return {
		exec = function(_, sql)
			world.stage_sql[#world.stage_sql + 1] = sql
			if world.refuse_stage and world.refuse_stage(sql) then return 1 end
			return transaction(state, sql)
		end,
		nrows = function(_, sql)
			local found, index = answer(world, sql), 0
			return function() index = index + 1; return found[index] end
		end,
		errmsg = function() return world.stage_errmsg end,
	}
end

--- Totals that only keep what a flush published, like the real tables.
local function totals(world)
	local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
	local pending, device, ctx_before_walk = 0, nil, {}
	world.published_rows, world.walk_devices, world.walk_ctx, world.flushes = 0, {}, ctx_before_walk, 0
	aggregator.set_device_id = function(id) device = id; world.current_device = id end
	for _, name in ipairs({ "walk_typing", "walk_app_switch", "walk_window_switch", "walk_system_event" }) do
		local walk = aggregator[name]
		aggregator[name] = function(entry)
			pending = pending + 1
			world.walk_devices[#world.walk_devices + 1] = device
			ctx_before_walk[#ctx_before_walk + 1] = world.ctx.walked and "carried" or (world.ctx.word or "empty")
			return walk(entry)
		end
	end
	aggregator.flush = function()
		if world.flush_refused then return false end
		world.flushes = world.flushes + 1
		world.published_rows = world.published_rows + pending
		return true
	end
	aggregator.reset_batch = function() pending = 0 end
	aggregator.settle_contexts = function()
		if world.settle_refused then return false end
		world.settled = world.settled + 1
		pending = pending + 1
		return true
	end
end

--- Prepares the staged rows of a rebuild.
--- @param stored table Rows by kind, and `os`.
function M.stage(world, stored)
	World.known_device(world)
	world.stored, world.stage_errmsg = stored, "disk I/O error"
	totals(world)
	world.attributes = function() return { mode = "file", size = #PLAIN_LEDGER } end
	world.read = function() return PLAIN_LEDGER end
	world.open = function() return { db = database(world), captured = {} } end
end

--- Runs a manager whose start rebuilds the cache over `stored`.
function M.rebuild(stored, body, before)
	World.with(function(world)
		M.stage(world, stored)
		World.outdated(world)
		if before then before(world) end
	end, body)
end

--- Runs a manager whose next ingest rebuilds the partition of a device that
--- foreign rows just arrived for; `world.verdict` is what the import is told.
function M.foreign(stored, body, before)
	World.with(function(world)
		M.stage(world, stored)
		world.ctx = { word = "live" }
		world.sync = function(on_applied)
			world.verdict = on_applied(world.foreign_id or "other")
			return {}
		end
	end, function(manager, world, state)
		world.ctx = { word = "live" }
		if before then before(world) end
		manager.ingest_once()
		body(manager, world, state)
	end)
end

--- Makes the cache answer a meta lookup only when the statement is well formed.
--- @param world table Rows are read from world.rows by key.
function M.strict_meta(world)
	local nrows = world.db.nrows
	function world.db:nrows(sql)
		if not sql:find("^SELECT value FROM meta") and not sql:find("local_ledger_replay", 1, true)
			and not sql:find("aggregate_recovery_progress", 1, true) then return nrows(self, sql) end
		local key = sql:match("^SELECT value FROM meta WHERE key='([%w_]+)';?$")
		if not key then error("syntax error near " .. sql) end
		local found, index = world.rows[key] or {}, 0
		return function() index = index + 1; return found[index] end
	end
end

--- @return boolean whole Whether quotes and parentheses of a statement close.
function M.well_formed(sql)
	local bare = sql:gsub("'[^']*'", "")
	if bare:find("'", 1, true) then return false end
	local _, opening = bare:gsub("%(", "")
	local _, closing = bare:gsub("%)", "")
	return opening == closing
end

return M
