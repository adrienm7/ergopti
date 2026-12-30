--- _shared/tests/lua/diagnostics/healthcheck_day_log_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics day log host
--- DESCRIPTION:
--- Reading today's log with its size cap and every failure, the page's answer,
--- and the retention of one redacted text per snapshot.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local DayLog = require("diagnostics.engine.healthcheck.day_log")

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

--- A file double: size, content and failures are set by the case.
local function file_of(spec, calls)
	return function(path, mode)
		calls[#calls + 1] = "open " .. path .. " " .. mode
		if spec.code then return nil, "nope", spec.code end
		return {
			seek = function(_, whence, offset)
				calls[#calls + 1] = "seek " .. whence .. " " .. tostring(offset)
				if whence == "end" then return spec.size end
				return spec.start or 0
			end,
			read = function(_, what) calls[#calls + 1] = "read " .. what; return spec.content end,
			close = function() calls[#calls + 1] = "close"; if spec.close == nil then return true end; return spec.close end,
		}
	end
end

local function read(spec, cap, calls)
	return DayLog.read_file("/log", cap or 100, file_of(spec, calls or {}))
end

local function fails(spec, message)
	local calls = {}
	raises_exactly(function() read(spec, 100, calls) end, message, true)
	return calls
end

--- Registers the "diagnostics day log: read_file" cases.
local function describe_read_file()
	helpers.describe("diagnostics day log: read_file", function()
		helpers.it("reads the whole file up to the cap and closes it", function()
			local calls = {}
			helpers.assert_eq(read({ size = 3, content = "abc" }, 3, calls), { found = true, size = 3, text = "abc" })
			helpers.assert_eq(calls, { "open /log rb", "seek end nil", "seek set 0", "read *a", "close" })
		end)

		helpers.it("only measures a file just over the cap", function()
			local calls = {}
			helpers.assert_eq(read({ size = 4, content = "abcd" }, 3, calls), { found = true, size = 4, text = "" })
			helpers.assert_eq(calls, { "open /log rb", "seek end nil", "close" })
		end)

		helpers.it("answers missing only for ENOENT", function()
			helpers.assert_eq(read({ code = 2 }), { found = false, size = 0, text = "" })
			fails({ code = 13 }, "today's log cannot be read: nope")
		end)

		helpers.it("raises on every bad seek, short read and failed close", function()
			helpers.assert_eq(fails({ size = -1 }, "the log's end cannot be found")[3], "close")
			fails({ size = "x" }, "the log's end cannot be found")
			fails({ size = 3, start = 1, content = "abc" }, "the log's start cannot be found")
			fails({ size = 3, content = "ab" }, "the log was not read completely")
			fails({ size = 3 }, "the log was not read completely")
			fails({ size = 3, content = "abc", close = false }, "today's log could not be closed")
			helpers.assert_eq(read({ size = 0, content = "" }), { found = true, size = 0, text = "" })
		end)
	end)
end

--- Registers the "diagnostics day log: reply" cases.
local function describe_reply()
	helpers.describe("diagnostics day log: reply", function()
		helpers.it("reports a refusal with its reason and zero for unknown sizes", function()
			helpers.assert_eq(DayLog.reply({ ok = false, reason = "missing" }),
				{ type = "action", action = "day_log", ok = true, state = "missing", bytes = 0, cap_bytes = 0 })
			helpers.assert_eq(DayLog.reply({ ok = false, reason = "too_large", bytes = 9, cap_bytes = 5 }),
				{ type = "action", action = "day_log", ok = true, state = "too_large", bytes = 9, cap_bytes = 5 })
		end)

		helpers.it("copies only the preview keys of a collection, never its text", function()
			helpers.assert_eq(DayLog.reply({ ok = true, text = "secret", bytes = 1, lines = 2, cap_bytes = 3,
				first_time = "f", last_time = "l", head = { "h" }, tail = { "t" }, other = 1 }),
				{ type = "action", action = "day_log", ok = true, state = "ready", bytes = 1, lines = 2, cap_bytes = 3,
					first_time = "f", last_time = "l", head = { "h" }, tail = { "t" } })
		end)
	end)
end

local DOCUMENTS = {
	redaction = { rules = {} },
	day_log = { max_bytes = 20, preview_head_lines = 1, preview_tail_lines = 1, preview_line_max_chars = 10,
		name_prefix = "day-", name_suffix = ".log" },
}

--- Runs body with the collector replaced by the given answer.
local function with_collect(answer, body)
	local Collector = require("diagnostics.engine.day_log")
	local original, seen = Collector.collect, {}
	Collector.collect = function(...) seen[#seen + 1] = { ... }; return answer end
	local ok, err = pcall(body, seen)
	Collector.collect = original
	if not ok then error(err, 0) end
end

local READY = { ok = true, text = "clean\n", bytes = 6, lines = 1 }

--- Registers the "diagnostics day log: prepare, file and discard" cases.
local function describe_preparation()
	helpers.describe("diagnostics day log: prepare, file and discard", function()
		helpers.it("retains the redacted text and records it in the snapshot", function()
			with_collect(READY, function(seen)
				local snapshot, cap = {}, nil
				local reply = DayLog.prepare(snapshot, DOCUMENTS, "ctx", function(bytes)
					cap = bytes
					return { found = true, size = 6, text = "raw" }
				end)
				helpers.assert_eq(cap, 20)
				helpers.assert_eq(seen[1], { "raw", 6, DOCUMENTS.redaction, "ctx", DOCUMENTS.day_log })
				helpers.assert_eq(reply.state, "ready")
				helpers.assert_eq(snapshot.day_log_attachment, { included = true, bytes = 6, lines = 1 })
				helpers.assert_eq(DayLog.file(snapshot, DOCUMENTS, { driver = "linux", generated_at = "2026-01-02T03:04:05Z" }),
					{ name = "day-linux-2026-01-02T03_04_05Z.log", text = "clean\n" })
				helpers.assert_eq(DayLog.file(snapshot, DOCUMENTS, { driver = "macos" }).name, "day-macos-unknown.log")
			end)
		end)

		helpers.it("answers missing or refused and drops the earlier collection", function()
			local safe = { driver = "linux" }
			for _, case in ipairs({
				{ found = false, state = "missing", answer = READY },
				{ found = true, state = "empty", answer = { ok = false, reason = "empty" } },
			}) do
				local snapshot = {}
				with_collect(READY, function()
					DayLog.prepare(snapshot, DOCUMENTS, {}, function() return { found = true, size = 1, text = "a" } end)
				end)
				with_collect(case.answer, function(seen)
					local reply = DayLog.prepare(snapshot, DOCUMENTS, {}, function() return { found = case.found } end)
					helpers.assert_eq(reply.state, case.state)
					helpers.assert_eq(#seen, case.found and 1 or 0)
				end)
				helpers.assert_eq(snapshot.day_log_attachment, nil)
				snapshot.day_log_attachment = { included = true }
				helpers.assert_throws(function() DayLog.file(snapshot, DOCUMENTS, safe) end, "text must be gone")
			end
		end)

		helpers.it("saves nothing for another snapshot, a discarded one or a dropped record", function()
			with_collect(READY, function()
				local snapshot = {}
				local read_today = function() return { found = true, size = 1, text = "a" } end
				DayLog.prepare(snapshot, DOCUMENTS, {}, read_today)
				local function refused(target)
					raises_exactly(function() DayLog.file(target, DOCUMENTS, { driver = "linux" }) end,
						"the day log was not prepared for this report", true)
				end
				refused({ day_log_attachment = { included = true } })
				snapshot.day_log_attachment = nil
				refused(snapshot)
				DayLog.prepare(snapshot, DOCUMENTS, {}, read_today)
				DayLog.discard(snapshot)
				helpers.assert_eq(snapshot.day_log_attachment, nil)
				snapshot.day_log_attachment = { included = true }
				refused(snapshot)
			end)
		end)
	end)
end

--- Registers the "diagnostics day log: retention" cases.
local function describe_retention()
	helpers.describe("diagnostics day log: retention", function()
		helpers.it("holds its text weakly, so a closed window's snapshot is collected", function()
			with_collect(READY, function()
				local weak = setmetatable({}, { __mode = "v" })
				weak[1] = {}
				DayLog.prepare(weak[1], DOCUMENTS, {}, function() return { found = true, size = 1, text = "a" } end)
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_eq(weak[1], nil)
			end)
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_read_file()
	describe_reply()
	describe_preparation()
	describe_retention()
end
