--- tests/unit/metrics/engine/reader/test_export_ledger_facts.lua

--- ==============================================================================
--- MODULE: Ledger Comments And Foreign Import Log Lines
--- DESCRIPTION:
--- What SQL comments in a ledger commit, and what the log says while another
--- computer's ledger is imported.
--- ==============================================================================

local helpers = require("tests.helpers")

local SNAPSHOT = "diagnostics.adapters.foreign_ledger_snapshot"
local MODULES = { "metrics.engine.reader.export", "core.logger.engine.logger", "core.fs.engine.dir", SNAPSHOT }

--- Loads the importer and records every log line with its source.
local function with_export(overrides, body)
	helpers.with_fresh_modules(MODULES, function()
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "info" }) do
			logger[level] = function(source, message, ...)
				lines[#lines + 1] = { level = level, source = source, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		body(helpers.load_with_stubs("metrics.engine.reader.export", overrides), lines)
	end)
end

local function insert(id)
	return "INSERT INTO events_typing (device_id, id, app) VALUES ('mine', " .. id .. ", 'x');\n"
end

local function facts_of(ledger)
	local facts
	with_export({}, function(export)
		facts = assert(export._typing_rollover_boundaries(ledger, "'mine'", true, function(line)
			return line:find("day rollover", 1, true) ~= nil
		end))
	end)
	return facts
end

helpers.describe("comments in a typing ledger", function()
	helpers.it("lets an apostrophe in a line comment hide nothing that follows", function()
		local facts = facts_of("-- aujourd'hui\nBEGIN TRANSACTION;\n" .. insert(5) .. "COMMIT;\n")
		helpers.assert_eq(facts.max_id, 5)
		helpers.assert_eq(facts.ids[5], true)
	end)

	helpers.it("commits nothing from a COMMIT inside a block comment", function()
		local facts = facts_of("BEGIN TRANSACTION;\n" .. insert(5) .. "/* draft\nCOMMIT;\n*/\n")
		helpers.assert_eq(facts.max_id, nil)
		helpers.assert_eq(facts.ids[5], nil)
	end)
end)

helpers.describe("the importer's log", function()
	helpers.it("files a call made before init under the export module", function()
		with_export({}, function(export, lines)
			export.sync_foreign_data_sql()
			helpers.assert_eq({ lines[1].level, lines[1].source }, { "error", "keystats.export" })
		end)
	end)

	--- Imports one appended batch whose verified reading restarts at `offset`.
	local function replay_lines(watermark, offset)
		local batch = "BEGIN TRANSACTION;\nCOMMIT;\n"
		local applied_to = offset + #batch
		local previous = package.preload[SNAPSHOT]
		package.preload[SNAPSHOT] = function()
			return {
				open = function() return {} end, start = function() return true end,
				close = function() return true end,
				poll = function() return "ready", { chunk = batch, offset = offset, applied_to = applied_to,
					digest = "d" } end,
			}
		end
		local replays, imported = 0, nil
		local ok, failure = pcall(with_export, {
			fs = {
				attributes = function() return { mode = "file", size = 100 } end,
				dir = function()
					local names, index = { "other" }, 0
					return function() index = index + 1; return names[index] end
				end,
			},
			json = { decode = function() return { device_id = "other" } end },
		}, function(export, lines)
			local real_open = io.open
			local db = {
				exec = function() return 0 end,
				prepare = function() return nil end,
				nrows = function(_, sql)
					local rows, index = { sql:find("sqlite_master", 1, true) and { name = "events_typing" }
						or { imported_data_sql_size = watermark } }, 0
					return function() index = index + 1; return rows[index] end
				end,
			}
			export.init({ paths = { metrics_dir = "/virtual/" }, device_id = "mine", get_db = function() return db end })
			io.open = function() return { read = function() return "{}" end, close = function() return true end } end
			local called, result = pcall(export.sync_foreign_data_sql)
			io.open = real_open
			assert(called, result)
			imported = result
			for _, line in ipairs(lines) do
				if line.text:find("replaying committed batches", 1, true) then replays = replays + 1 end
			end
		end)
		package.preload[SNAPSHOT] = previous
		assert(ok, failure)
		helpers.assert_eq(imported, { "other" }, "the batch was imported")
		return replays
	end

	for _, case in ipairs({
		{ "announces no replay on a first import", 0, 0, 0 },
		{ "announces no replay on a proven append", 40, 40, 0 },
		{ "announces a replay when the old prefix is unproved", 40, 0, 1 },
	}) do
		helpers.it(case[1], function()
			helpers.assert_eq(replay_lines(case[2], case[3]), case[4])
		end)
	end
end)
