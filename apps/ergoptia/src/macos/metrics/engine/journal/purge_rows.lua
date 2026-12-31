--- metrics/engine/journal/purge_rows.lua

--- ==============================================================================
--- MODULE: Rows of a Purged Batch (macOS)
--- DESCRIPTION:
--- A purge tombstone deletes every row up to its instant as it is inserted.
--- Rows of the same ingest batch must then not be aggregated, or the counts the
--- purge just deleted come back, and a word they left open would be completed.
--- ==============================================================================

local M = {}

local LocalTime = require("metrics.engine.local_time")
local Maintenance = require("metrics.engine.maintenance")
local TriggerRoi = require("metrics.engine.privacy.trigger_roi")

--- Forgets what memory still holds of the typing a purge deleted: the open words,
--- the words counted toward a new trigger, the triggers last used and the rows
--- not yet written.
--- @param aggregator table
--- @param roi table|nil The trigger accounting state, when capture ever started.
function M.forget_memory(aggregator, roi)
	aggregator.reset_ngram_ctx()
	if roi then TriggerRoi.forget(roi) end
end

--- @param entries table Items read from today.log, each with its entry.
--- @param aggregator table The aggregator, whose pending word context is dropped.
--- @return table items Those whose counts may be added.
function M.to_aggregate(entries, aggregator)
	local purged_at = nil
	for _, item in ipairs(entries) do
		-- A text that is no time sorts after every row, which would all go uncounted
		if item.entry.action == Maintenance.TOMBSTONE_ACTION and LocalTime.is_time(item.entry.timestamp)
			and (purged_at == nil or item.entry.timestamp > purged_at) then
			purged_at = item.entry.timestamp
		end
	end
	if not purged_at then return entries end
	aggregator.reset_ngram_ctx()
	local later = {}
	for _, item in ipairs(entries) do
		if type(item.entry.timestamp) == "string" and item.entry.timestamp > purged_at then later[#later + 1] = item end
	end
	return later
end

return M
