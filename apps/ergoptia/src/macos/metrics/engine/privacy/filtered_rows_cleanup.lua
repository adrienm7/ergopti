--- metrics/engine/privacy/filtered_rows_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Rows The Filters Refuse (macOS)
--- DESCRIPTION:
--- Until 2026-12-31 the titles of private windows, and the titles and the time of
--- the applications the user excluded, were stored beside keys that were refused
--- there. This empties them in every file the driver itself keeps. How a cleanup
--- runs is in stored_rows_cleanup.lua. No message names a title or an application.
---
--- FEATURES & RATIONALE:
--- 1. Only the filters the user left on are applied: one turned off accepted
---    these rows.
--- 2. A row holds an application's name, not its identity: it is compared with the
---    name the exclusion was made with and with the one of its file.
--- 3. today.log keeps its size: its lines are blanked in place, so the offsets
---    recorded stay true.
--- ==============================================================================

local M = {}

local Logger        = require("core.logger.engine.logger")
local Json          = require("core.text.engine.json")
local SqliteWriter  = require("metrics.engine.journal.sqlite_writer")
local PrivateWindow = require("metrics.engine.view.private_window")
local PrivacyContext = require("metrics.engine.privacy.context")
local FilteredRows  = require("metrics.engine.journal.filtered_rows")

local LOG = "metrics.engine.privacy.filtered_rows_cleanup"

-- What the filters say, read when the cleanup starts: a copy resumed with other
-- answers would not match what it already wrote.
local _rule = nil

--- The names of the applications nothing may be kept of.
--- @param state table The engine's filter configuration.
--- @return table names { [name] = true }
local function refused_names(state)
	local names = {}
	for _, app in ipairs(state.disabled_apps or {}) do
		if type(app.name) == "string" then names[app.name] = true end
		local file = type(app.appPath) == "string" and app.appPath:match("([^/]+)%.app/?$")
		if file then names[file] = true end
	end
	if state.system_auth_filter_enabled then
		for _, name in ipairs(PrivacyContext.system_auth_names()) do names[name] = true end
	end
	return names
end

--- @param state table The engine's filter configuration.
--- @param keywords table|nil The localized marks of a private window.
--- @return table rule
local function rule_of(state, keywords)
	local names = refused_names(state)
	return FilteredRows.rule({
		is_private = function(title)
			return state.private_filter_enabled == true and PrivateWindow.matches(title, keywords)
		end,
		is_excluded = function(app) return names[app] == true end,
	})
end

--- Whether a line of today.log holds something the filters refuse.
local function is_refused_line(text)
	local read, row = pcall(Json.decode, text)
	if not read or type(row) ~= "table" then return false end
	if row.type == "window_switch" then return _rule.window(row.app, row.prev_title, row.next_title) ~= nil end
	return row.type == "app_switch" and _rule.switch(row.prev_app, row.next_app) ~= nil
end

--- Cleans the files that feed the ledger.
--- @param ledger table What log_manager.ledger_for_rewrite gives.
--- @return boolean cleaned
local function clean_sources(ledger)
	local LedgerScrub = require("core.fs.adapters.ledger_scrub")
	local journal = ledger.journal_path
	local content, status = require("core.fs.adapters.file_system").read_with_status(journal)
	if status ~= "ok" and status ~= "absent" then return false end
	local ranges = {}
	for at, text in (content or ""):gmatch("()([^\n]+)") do
		if is_refused_line(text) then ranges[#ranges + 1] = { at = at - 1, length = #text } end
	end
	if #ranges > 0 and not LedgerScrub.blank(journal, ranges) then return false end
	return not LedgerScrub.exists(ledger.path .. LedgerScrub.JOURNAL_SUFFIX)
		or require("core.fs.adapters.ledger_append").retire(ledger.path)
end

local _cleanup = require("metrics.engine.privacy.stored_rows_cleanup").new({
	record = FilteredRows.CLEANED,
	stage_suffix = FilteredRows.STAGE_SUFFIX,
	converter = function() return FilteredRows.statement_converter(_rule) end,
	change_database = function(target) return SqliteWriter.erase_filtered_rows(_rule, target) end,
	clean_sources = clean_sources,
	on_start = function() Logger.start(LOG, "Looking for stored rows the privacy filters refuse…") end,
	on_success = function(ledger, cache, copies)
		Logger.success(LOG, "Stored rows the filters refuse emptied: %d value(s) in the ledger, %d row(s) in the cache, %d in kept copies.",
			ledger, cache, copies)
	end,
	on_failure = function(reason)
		Logger.error(LOG, "The stored rows the filters refuse could not all be emptied: %s. The next start tries again.", reason)
	end,
})

--- Starts the cleanup unless this cache records that it is finished.
--- @param state table The engine's filter configuration.
--- @param keywords table|nil The localized marks of a private window.
--- @return boolean True when a cleanup is in flight.
function M.start(state, keywords)
	_rule = _rule or rule_of(state, keywords)
	return _cleanup:start()
end

return M
