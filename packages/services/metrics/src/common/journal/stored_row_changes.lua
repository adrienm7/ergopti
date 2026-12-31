--- common/metrics/engine/journal/stored_row_changes.lua

--- ==============================================================================
--- MODULE: Changes Of Rows Already Stored (Shared)
--- DESCRIPTION:
--- What the one-time cleanups change in one database, inside the transaction
--- the writer of a system opens: the fields of the events of one action, and the rows
--- the user's filters refuse with what was counted from them.
---
--- FEATURES & RATIONALE:
--- 1. `run` raises on a refusal, which undoes the whole transaction.
--- 2. Rows are read to the end before the first change: SQLite does not say what
---    a reader sees of a table that changes under it.
--- ==============================================================================

local M = {}

local Literal      = require("core.fs.engine.sqlite.literal")
local FilteredRows = require("metrics.engine.journal.filtered_rows")

--- One value as a quoted SQL literal.
local function quoted(value) return "'" .. Literal.escape(value) .. "'" end

--- Changes the stored fields of every event of one action.
--- @param db userdata An open database.
--- @param run function fn(sql), raising on a refusal.
--- @param action string The events_system.action to change.
--- @param convert function fn(metadata_json) -> string|nil, reason: the text to
---   store instead, nil to leave the row; a reason refuses the whole change.
--- @return integer changed Rows changed.
function M.metadata(db, run, action, convert)
	local rows, changed = {}, 0
	for row in db:nrows("SELECT rowid AS position, metadata_json FROM events_system WHERE action=" .. quoted(action)
		.. " AND metadata_json IS NOT NULL;") do rows[#rows + 1] = row end
	for _, row in ipairs(rows) do
		local text, reason = convert(row.metadata_json)
		assert(reason == nil)
		if text then
			run(string.format("UPDATE events_system SET metadata_json=%s WHERE rowid=%d;", quoted(text), row.position))
			changed = changed + 1
		end
	end
	return changed
end

--- Every change the rule asks of one switch table, as statements.
--- @param changes_of function fn(row) -> table|nil
local function updates_of(db, updates, device, table_name, columns, changes_of)
	for row in db:nrows(string.format("SELECT id, %s FROM %s WHERE device_id=%s;", columns, table_name, device)) do
		local parts = {}
		for column, value in pairs(changes_of(row) or {}) do
			parts[#parts + 1] = column .. "=" .. FilteredRows.literal(value)
		end
		if #parts > 0 then
			updates[#updates + 1] = string.format("UPDATE %s SET %s WHERE device_id=%s AND id=%d;",
				table_name, table.concat(parts, ","), device, row.id)
		end
	end
end

--- Adds the distinct values of one column of this device's rows.
local function add_values(db, values, table_name, column, device)
	for row in db:nrows(string.format("SELECT DISTINCT %s AS value FROM %s WHERE device_id=%s;", column, table_name, device)) do
		values[#values + 1] = row.value
	end
	return values
end

--- What was counted for an application nothing may be kept of. What was typed
--- there before it was excluded stays; a day that holds its time alone goes.
local APPLICATION_SQL = {
	"DELETE FROM agg_app_day_titles WHERE device_id=%s AND app=%s;",
	"DELETE FROM agg_app_day_switches_to WHERE device_id=%s AND %s IN (app_from, app_to);",
	"UPDATE agg_app_day SET app_time_ms=0 WHERE device_id=%s AND app=%s;",
	"DELETE FROM agg_app_day WHERE device_id=%s AND app=%s AND chars=0 AND time_ms=0 AND hs_chars=0 AND llm_chars=0;",
}

--- Applies the filters to the stored rows of one device and to what was counted
--- from them.
--- @param db userdata An open database.
--- @param run function fn(sql), raising on a refusal.
--- @param device_id string Its rows alone: the filters are those of this computer.
--- @param rule table What metrics.engine.journal.filtered_rows rule() answers.
--- @return integer changed Rows of the two switch tables changed.
function M.filter(db, run, device_id, rule)
	local device, updates = quoted(device_id), {}
	updates_of(db, updates, device, FilteredRows.WINDOW_TABLE, "app, prev_title, next_title", function(row)
		return rule.window(row.app, row.prev_title, row.next_title)
	end)
	updates_of(db, updates, device, FilteredRows.APP_TABLE, "prev_app, next_app", function(row)
		return rule.switch(row.prev_app, row.next_app)
	end)
	local titles = add_values(db, {}, "agg_app_day_titles", "title", device)
	local apps = add_values(db, {}, "agg_app_day", "app", device)
	add_values(db, apps, "agg_app_day_titles", "app", device)
	add_values(db, apps, "agg_app_day_switches_to", "app_from", device)
	add_values(db, apps, "agg_app_day_switches_to", "app_to", device)
	for _, sql in ipairs(updates) do run(sql) end
	for _, title in ipairs(titles) do
		if rule.window("", title) then
			run(string.format("DELETE FROM agg_app_day_titles WHERE device_id=%s AND title=%s;", device, quoted(title)))
		end
	end
	for _, app in ipairs(apps) do
		if rule.switch(app) then
			for _, sql in ipairs(APPLICATION_SQL) do run(string.format(sql, device, quoted(app))) end
		end
	end
	return #updates
end

return M
