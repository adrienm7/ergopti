--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_reasons.lua

--- ==============================================================================
--- MODULE: Why The Metrics Writer Refused
--- DESCRIPTION:
--- A programming error is raised, or logged, with the name of what was wrong,
--- a value it cannot decode is no value, and a finished flush keeps none of the
--- typed text it carried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"

local function raw(extra)
	local out = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- Runs the body while sqlite3 answers `text` to the command holding `needle`.
local function with_answer(needle, text, body)
	local popen = io.popen
	io.popen = function(command, mode)
		if not command:find(needle, 1, true) then return popen(command, mode) end
		return { read = function() return text .. "\nERGOPTI_SQL_EXIT_STATUS=0\n" end, close = function() return true end }
	end
	local ok, reason = xpcall(body, debug.traceback)
	io.popen = popen
	if not ok then error(reason, 0) end
end

helpers.describe("metrics writer: a mistake is named", function()
	helpers.it("when a flush is handed something else than rows", function()
		Store.with({}, function(writer)
			for _, case in ipairs({
				{ { raw = raw({ typing = 5 }), upserts = {} }, "Invalid SQLite flush array" },
				{ { raw = raw({ roi = 5 }), upserts = {} }, "Invalid SQLite flush array" },
				{ { raw = raw({ typing = { "row" } }), upserts = {} }, "Invalid SQLite flush entry" },
				{ { raw = raw({ typing = { x = {} } }), upserts = {} }, "Invalid SQLite flush entry" },
				{ { raw = raw({ typing = { {}, nil, {} } }), upserts = {} }, "Sparse SQLite flush array" },
				{ { raw = raw(), upserts = { { kind = "nothing", args = {} } } }, "Invalid SQLite flush intent" },
			}) do
				local raised = helpers.assert_throws(function() writer.start_flush(DEVICE, case[1]) end)
				helpers.assert_contains(tostring(raised), case[2])
			end
		end)
	end)

	helpers.it("when a record or a derived family is not one it knows", function()
		Store.with({}, function(writer)
			local raised = helpers.assert_throws(function() writer.upsert_open_walk(DEVICE, "[1]\n[2]") end)
			helpers.assert_contains(tostring(raised), "Invalid open-walk record")
			raised = helpers.assert_throws(function() writer.derived_statement("weather", DEVICE, {}) end)
			helpers.assert_contains(tostring(raised), "unknown derived family weather")
		end)
	end)

	helpers.it("in the log, for a raw row it cannot render", function()
		Store.with({}, function(writer)
			local function row(extra)
				extra.ts, extra.date, extra.app = TS, DAY, "a"
				return { extra }
			end
			for _, case in ipairs({
				{ "insert_system_events", row({}), "a system event needs its action" },
				{ "insert_network_events", row({}), "a network event needs its kind" },
				{ "insert_clipboard_events", row({ kind = "cut" }), "Invalid clipboard event" },
				{ "insert_av_events", row({ kind = "radio" }), "Invalid events.av event" },
				{ "insert_window_topo_events", row({ kind = "spin" }), "Invalid events.window_topo event" },
			}) do
				local answer
				local lines = Store.logged(function() answer = writer[case[1]](DEVICE, case[2]) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.count(lines, "error", case[3]), 1, table.concat(lines, "\n"))
			end
		end)
	end)
end)

helpers.describe("metrics writer: an answer it cannot decode", function()
	helpers.it("is no metadata, and is said so", function()
		Store.with({}, function(writer)
			for _, text in ipairs({ "5\n", "not json\n" }) do
				local value = "unset"
				local lines = Store.logged(function()
					with_answer("the-key", text, function() value = writer.get_meta("the-key") end)
				end)
				helpers.assert_nil(value)
				helpers.assert_eq(Store.count(lines, "warn", "invalid JSON string"), 1)
			end
		end)
	end)

	helpers.it("is no day of the machine", function()
		Store.with({}, function(writer)
			for _, text in ipairs({ "5\n", '"day"\n', "true\n", "null\n", "[]\n", '{"date":"2020-01-01"}\n' }) do
				with_answer("FROM agg_system_day", text, function()
					local row, accepted = writer.read_system_day(DEVICE, DAY)
					helpers.assert_eq({ row = row, accepted = accepted }, { accepted = false })
				end)
			end
		end)
	end)
end)

helpers.describe("metrics writer: a finished flush", function()
	helpers.it("keeps none of the text it carried", function()
		local name = "core.fs.engine.sqlite_batch_process"
		local previous, answers = package.loaded[name], { "1\n", "1\n", "" }
		package.loaded[name] = {
			is_available = function() return true end, close = function() return true end,
			start = function()
				return { poll = function() return { ok = true, output = table.remove(answers, 1) } end, cancel = function() end }
			end,
		}
		local ok, reason = xpcall(function()
			Store.with({}, function(writer)
				local held = setmetatable({}, { __mode = "k" })
				local operation
				do
					local payload = { raw = raw({ typing = { { ts = TS, date = DAY, app = "a", text = "secret" } } }), upserts = {} }
					held[payload] = true
					operation = assert(writer.start_flush(DEVICE, payload))
				end
				for _ = 1, 3 do operation:pump() end
				helpers.assert_eq(operation.result, { committed = true })
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_nil(next(held), "the operation still holds what was typed")
			end)
		end, debug.traceback)
		package.loaded[name] = previous
		if not ok then error(reason, 0) end
	end)
end)
