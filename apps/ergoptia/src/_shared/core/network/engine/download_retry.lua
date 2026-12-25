--- _shared/core/network/engine/download_retry.lua

--- ==============================================================================
--- MODULE: Shared Download Retry Policy
--- DESCRIPTION:
--- Decides what a managed download that stopped half way does next: continue at
--- the bytes it holds, start the file again, or give up. Pure policy: the
--- platform owner moves the bytes, waits, and keeps its deadline and its hash.
---
--- FEATURES & RATIONALE:
--- 1. One broken stream used to end a whole installation (GitHub reset the
---    download of Ollama after three seconds, 2026-12-23).
--- 2. A download that never got an answer gives up at once: the computer is
---    offline or the route refuses it, and a wait would only delay saying so.
---    Once an answer began, a lost network is waited for.
--- 3. Bytes received since the last failure start the waits again, so a slow and
---    unsteady line finishes a large file; the attempts stay bounded.
--- 4. The PowerShell (vendor/ergopti_download_retry.ps1) and Python
---    (ai/engine/download_retry.py) twins answer the same cases
---    (tests/corpus/network/download_retry_vectors.json).
--- ==============================================================================

local M = {}

local function is_count(value, least)
	return type(value) == "number" and value >= least and value % 1 == 0
end

--- Checks the decoded policy file and indexes its lists.
--- @param data table download_retry.json, decoded.
--- @return table|nil policy
function M.admit(data)
	if type(data) ~= "table" or data.schema_version ~= 1 or not is_count(data.max_failures_without_progress, 1)
		or not is_count(data.max_attempts, 1) or not is_count(data.first_delay_ms, 1)
		or not is_count(data.max_delay_ms, data.first_delay_ms) or not is_count(data.idle_timeout_ms, 1000)
		or type(data.http_statuses) ~= "table" or type(data.refused_reasons) ~= "table" then return nil end
	local policy = { max_failures = data.max_failures_without_progress, max_attempts = data.max_attempts,
		first_delay_ms = data.first_delay_ms, max_delay_ms = data.max_delay_ms,
		idle_timeout_ms = data.idle_timeout_ms, statuses = {}, reasons = {} }
	for _, status in ipairs(data.http_statuses) do policy.statuses[status] = true end
	for _, reason in ipairs(data.refused_reasons) do policy.reasons[reason] = true end
	return policy
end

--- Starts the record of one download.
--- @param policy table From M.admit.
--- @param total number The size of the whole file in bytes.
--- @return table state
function M.new(policy, total)
	return { policy = policy, total = total, attempts = 0, failures = 0, best = 0, answered = false, ranges = true }
end

--- Whether a failure is one another attempt can mend.
local function worth_another(state, failure)
	if failure.reason ~= nil and state.policy.reasons[failure.reason] then return false end
	local status = failure.status or 0
	if status ~= 0 then return state.policy.statuses[status] == true end
	return failure.answered == true or state.answered
end

--- Answers one failure without changing the record.
--- @param state table
--- @param failure table { received, answered, status?, ranges?, reason? }
--- @return table|nil answer { delay_ms, offset }, nil to give up.
--- @return table successor The record after this failure.
function M.next(state, failure)
	local progressed = failure.received > state.best
	local after = { policy = state.policy, total = state.total, attempts = state.attempts + 1,
		failures = progressed and 1 or state.failures + 1, best = math.max(state.best, failure.received),
		answered = state.answered or failure.answered == true,
		ranges = state.ranges and failure.ranges ~= false }
	if not worth_another(state, failure) or after.failures >= state.policy.max_failures
		or after.attempts >= state.policy.max_attempts then return nil, after end
	local offset = after.ranges and failure.received < state.total and failure.received or 0
	return { delay_ms = math.min(state.policy.max_delay_ms,
		state.policy.first_delay_ms * 2 ^ (after.failures - 1)), offset = offset }, after
end

return M
