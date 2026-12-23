--- ai/engine/api/probe_network_report.lua

--- ==============================================================================
--- MODULE: Test-API Probe Network Report (macOS)
--- DESCRIPTION:
--- Tells an unanswered Test-API probe whether the network is missing, which is
--- no fault of the entry it tests (maintainer report 2026-12-18).
---
--- FEATURES & RATIONALE:
--- 1. The probe is a POST on hs.http, which gives no native receipt of a failed
---    transfer, and the launcher's worker serves GET and HEAD only
---    (ManagedHTTPWorker.swift): the worker requests the endpoint's origin once,
---    without the key, and its typed receipt becomes detail.network_report.
--- 2. The worker and the contract are created at the first unanswered probe.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local LOG = "llm.api_remote.probe_network"

--- The https origin of an endpoint, the only address the worker is asked.
--- @param base any The entry's resolved base URL.
--- @return string|nil origin
local function https_origin(base)
	return type(base) == "string" and base:match("^(https://[^/%?#]+)") or nil
end

--- The typed receipt of a transfer that got no HTTP status, or nil.
--- @param result any The worker's result.
--- @return table|nil receipt
local function failure_receipt(result)
	if type(result) ~= "table" or (tonumber(result.status) or 0) ~= 0 then return nil end
	local receipt = result.failure_receipt
	return type(receipt) == "table" and next(receipt) ~= nil and receipt or nil
end

--- Creates the report step of one API client.
--- @param timeout_ms number Bound of the reachability check.
--- @return function with_report with_report(base, detail, deliver): delivers the
---   probe's failure detail { reason, status, message } exactly once, with its
---   network_report when the worker proved one. An answered probe, a probe that
---   got an HTTP status, or a non-https endpoint is delivered as it is.
function M.new(timeout_ms)
	assert(type(timeout_ms) == "number" and timeout_ms > 0, "the probe network report needs a positive timeout")
	local worker = nil
	local contract = require("core.network.engine.failure").canonical_loader(
		function(rel) return require("core.fs.engine.paths").shared(rel) end,
		function(path) return require("core.fs.adapters.file_system").read(path) end)
	local function classify(receipt) return contract().classify(receipt, {}) end

	return function(base, detail, deliver)
		local origin = https_origin(base)
		if type(detail) ~= "table" or (tonumber(detail.status) or 0) > 0 or not origin then return deliver(detail) end
		worker = worker or require("core.network.adapters.managed_http_worker").new({
			timeout_sec = math.max(1, timeout_ms // 1000), classify = classify,
		})
		local delivered = false
		local function once()
			if delivered then return end
			delivered = true
			deliver(detail)
		end
		local called, sent = pcall(worker.get, origin .. "/", {}, function(result)
			local receipt = failure_receipt(result)
			if receipt then
				local classified, report = pcall(classify, receipt)
				if classified then detail.network_report = report
				else Logger.error(LOG, "The API test probe's network receipt could not be classified: %s.", tostring(report)) end
			end
			once()
		end)
		if not called or sent ~= true then
			Logger.error(LOG, "The API test probe's reachability check was refused: %s.",
				tostring(called and "not dispatched" or sent))
			once()
		end
	end
end

return M
