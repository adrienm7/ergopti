--- tests/support/metrics/engine/storage/writer_rows.lua

--- ==============================================================================
--- MODULE: Rows Written One Family At A Time
--- DESCRIPTION:
--- The product writes every statistics row through one flush. A test about one
--- family writes that family alone: this wraps a real writer with one call per
--- family, each of them a route the product takes.
---
--- FEATURES & RATIONALE:
--- 1. A raw row goes through start_flush, a counter through derived_statement
---    and exec_sql: the SQL a test reads back is the SQL the product commits.
--- 2. The wrapper holds no state: every other name is the writer's own, read
---    and replaced on the writer itself.
--- ==============================================================================

local M = {}

local unpack_values = table.unpack or unpack

--- The flush family of each raw call.
local RAW = {
	insert_hotstring_events = "hotstrings", insert_llm_events = "llm", insert_shortcut_events = "shortcuts",
	insert_app_switch_events = "switches", insert_window_switch_events = "windows", insert_session_events = "sessions",
	insert_system_events = "system", insert_network_events = "network", insert_clipboard_events = "clipboard",
	insert_window_topo_events = "window_topo", insert_av_events = "av", insert_media_events = "media",
}

--- The counters written alone.
local DERIVED = { "app_day", "chars_class", "errors", "hourly", "hourly_min5", "app_bucket", "burst", "title",
	"system_day", "kc_hold", "layout", "ergo", "switch_to", "session", "ngrams", "scancodes" }

--- Runs the event loop until a condition holds.
local function run_until(done, what)
	local uv = require("luv")
	local limit = uv.hrtime() + 2 * require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1000000
	while not done() do
		assert(uv.hrtime() < limit, what)
		uv.run("nowait")
		uv.sleep(1)
	end
end

--- Runs a flush to its end, giving up on the first refusal, then ends the worker it
--- started: a test that empties the event loop would wait for it.
local function settle(writer, operation)
	run_until(function()
		if operation:is_retryable() then operation:cancel() end
		return operation:pump()
	end, "the flush never settled")
	run_until(writer.release_flush_transport, "the flush worker never ended")
	return operation.result.committed
end

--- The transaction a flush of one raw family would commit, without running it.
--- @param writer table metrics.engine.journal.sqlite_writer, open.
--- @param name string One of the raw calls, such as "insert_llm_events".
--- @return string|nil sql Nil when the family refuses its rows.
function M.composed(writer, name, device_id, events)
	local Process, sql = require("core.fs.engine.sqlite_batch_process"), nil
	local available, start = Process.is_available, Process.start
	Process.is_available = function() return true end
	Process.start = function(_, body)
		if body:find("linux_flush_commit:%d+:%d+','committed'") then sql = body end
		return { poll = function() return { ok = true, output = "1\n" } end, cancel = function() end }
	end
	local raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} }
	raw[assert(RAW[name], "not a raw call: " .. name)] = events
	local ok, failure = pcall(function()
		local operation = assert(writer.start_flush(device_id, { raw = raw, upserts = {} }))
		for _ = 1, 4 do operation:pump() end
		if not operation:is_settled() then operation:cancel(); operation:pump() end
	end)
	Process.is_available, Process.start = available, start
	if not ok then error(failure, 0) end
	return sql
end

--- Wraps a real writer.
--- @param writer table metrics.engine.journal.sqlite_writer
--- @return table writer The same writer, with one call per family.
function M.over(writer)
	local calls = {}
	for name, family in pairs(RAW) do
		calls[name] = function(device_id, events, threshold_ms)
			if not writer.is_available() or type(events) ~= "table" or #events == 0 then return end
			local raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} }
			raw[family] = events
			local started, operation = pcall(writer.start_flush, device_id,
				{ raw = raw, upserts = {}, media_threshold_ms = threshold_ms })
			return started and operation ~= nil and settle(writer, operation)
		end
	end
	for _, kind in ipairs(DERIVED) do
		calls["upsert_" .. kind] = function(...)
			if not writer.is_available() then return end
			local sql = writer.derived_statement(kind, unpack_values({ ... }, 1, select("#", ...)))
			if not sql then return end
			if sql == "" then return kind == "scancodes" or nil end
			return writer.exec_sql("BEGIN IMMEDIATE;\n" .. sql .. "\nCOMMIT;")
		end
	end
	function calls.bump_rev()
		return writer.exec_sql(require("metrics.engine.queries").render("meta.rev_bump", "cli_json"))
	end
	function calls.rebuild_media(device_id, threshold_ms)
		local composed, sql = pcall(require("metrics.engine.media.store").rebuild_sql, device_id, threshold_ms)
		return composed and writer.exec_sql("BEGIN IMMEDIATE;\n" .. sql .. "\nCOMMIT;")
	end
	return setmetatable({}, {
		__index = function(_, name) return calls[name] or writer[name] end,
		__newindex = function(_, name, value) writer[name] = value end,
	})
end

return M
