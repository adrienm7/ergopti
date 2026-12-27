--- tests/support/metrics/purge_rewrite_memory.lua

--- ==============================================================================
--- MODULE: Purge Rewrite Over A Ledger In Memory
--- DESCRIPTION:
--- Runs purge_rewrite.lua to its end over a string, one slice at a time, with a
--- clock that moves at every look.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Rewrite = require("metrics.engine.journal.purge_rewrite")

--- Longest a case may last, in slices.
local MAX_STEPS = 1000

--- @param ledger string
--- @param purges table Every known tombstone { ts, utc }.
--- @param options table|nil { budget_ms, waits, appended } appended is added to
---        the ledger when the first publication is asked to wait.
--- @return string status
--- @return string|nil published The stage put in the ledger's place.
function M.run(ledger, purges, options)
	options = options or {}
	local source, stage, published, waits, clock = ledger, "", nil, options.waits or 0, 0
	local files = {}
	function files.read(offset, count) return source:sub(offset + 1, offset + count) end
	function files.write(offset, text)
		stage = stage:sub(1, offset) .. text .. stage:sub(offset + #text + 1)
		return true
	end
	function files.discard() stage = "" end
	function files.publish(source_size, stage_size)
		if waits > 0 then
			waits = waits - 1
			source = source .. (options.appended or "")
			return "wait"
		end
		if source_size ~= #source then return "wait" end
		helpers.assert_eq(stage_size, #stage, "the stage has the size it is published with")
		published = stage
		return "done"
	end
	local rewrite = Rewrite.new({ purges = purges, is_idle = function() return true end, files = files,
		budget_ms = options.budget_ms or math.huge, now_ms = function() clock = clock + 1 return clock end })
	local status
	for _ = 1, MAX_STEPS do
		status = rewrite.step()
		if status ~= "more" and status ~= "wait" then break end
	end
	return status, published
end

return M
