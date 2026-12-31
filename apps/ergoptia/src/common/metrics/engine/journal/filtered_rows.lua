--- common/metrics/engine/journal/filtered_rows.lua

--- ==============================================================================
--- MODULE: Stored Rows The Filters Refuse (Shared)
--- DESCRIPTION:
--- What stays of a stored window or application switch once the user's filters
--- are applied to it: the title of a private window goes, and of an application
--- the user excluded its titles, its name and its time.
---
--- FEATURES & RATIONALE:
--- 1. macOS stored these rows until 2026-12-31, while it refused the keys typed
---    there.
--- 2. A row is emptied, never removed: its number and its place stay, so nothing
---    that counts the rows of a ledger has to know.
--- 3. A row names an application by its name alone, and says nothing of the
---    window it came from. What neither tells apart stays.
--- 4. Pure: the filters are given, so a test needs no driver.
--- ==============================================================================

local M = {}

--- Record, in a cache's meta table, that its stored rows passed the filters.
M.CLEANED = { key = "filtered_rows_erased", value = "1" }

M.WINDOW_TABLE = "events_window_switch"
M.APP_TABLE = "events_app_switch"

--- The stage its ledger copy is written in, apart from every other.
M.STAGE_SUFFIX = ".filtered-rows"

--- In place of a value: nothing is stored.
M.NOTHING = {}

--- @param filters table {
---   is_private = function(title) -> boolean,
---   is_excluded = function(app_name) -> boolean }
--- @return table rule { window = fn(app, prev_title, next_title), switch = fn(prev_app,
---   next_app) }: each answers { [column] = value|M.NOTHING }, or nil for a row that stays.
function M.rule(filters)
	local function private(title) return type(title) == "string" and filters.is_private(title) end
	local function excluded(app) return type(app) == "string" and app ~= "" and filters.is_excluded(app) end
	local function some(changes) return next(changes) ~= nil and changes or nil end
	return {
		window = function(app, prev_title, next_title)
			local gone, changes = excluded(app), {}
			-- The column refuses to be empty
			if gone then changes.app = "" end
			if prev_title and (gone or private(prev_title)) then changes.prev_title = M.NOTHING end
			if next_title and (gone or private(next_title)) then changes.next_title = M.NOTHING end
			return some(changes)
		end,
		switch = function(prev_app, next_app)
			local changes = {}
			if excluded(prev_app) then changes.prev_app, changes.duration_ms = M.NOTHING, 0 end
			if excluded(next_app) then changes.next_app = M.NOTHING end
			return some(changes)
		end,
	}
end

--- The SQL literal of one value of a change.
--- @param value string|number|table
--- @return string
function M.literal(value)
	if value == M.NOTHING then return "NULL" end
	if type(value) == "number" then return string.format("%d", value) end
	return "'" .. require("core.fs.engine.sqlite.literal").escape(value) .. "'"
end

--- The conversion the ledger rewrite applies to each statement.
--- @param rule table What M.rule answers.
--- @return function convert fn(sql) -> sql|nil, changed|reason, kept
function M.statement_converter(rule)
	local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
	local function literals(changes)
		if not changes then return nil end
		local texts = {}
		for column, value in pairs(changes) do texts[column] = M.literal(value) end
		return texts
	end
	return function(sql)
		if sql:find(M.WINDOW_TABLE, 1, true) then
			return LedgerRewrite.replace_columns(sql, M.WINDOW_TABLE, function(field)
				return literals(rule.window(field("app"), field("prev_title"), field("next_title")))
			end)
		end
		return LedgerRewrite.replace_columns(sql, M.APP_TABLE, function(field)
			return literals(rule.switch(field("prev_app"), field("next_app")))
		end)
	end
end

return M
