--- tests/unit/metrics/ui/typing/test_typing_snapshot_and_history.lua

--- ==============================================================================
--- MODULE: Typing Snapshot Answers And History Log
--- DESCRIPTION:
--- What the typing snapshot answers for edge inputs and partial removals, and
--- what the history projection serves and records when its cache changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local OWNERS = {
	"core.logger.engine.logger", "core.fs.adapters.file_system", "metrics.adapters.private_copies",
	"metrics.ui.metrics_typing.snapshot", "metrics.ui.metrics_typing.projection",
	"metrics.engine.reader.sqlite_reader",
}

--- Installs a logger that keeps every formatted line per level.
local function record_logs()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs({ "warn", "info", "debug" }) do
		lines[level] = {}
		logger[level] = function(_, template, ...)
			lines[level][#lines[level] + 1] = string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	return lines
end

local function contains(lines, text)
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

--- Loads the snapshot over a file system answering `read`.
local function with_snapshot(read, scenario)
	helpers.with_stub_scope(OWNERS, function()
		local logs = record_logs()
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = read }
		scenario(helpers.load_with_stubs("metrics.ui.metrics_typing.snapshot"), logs)
	end)
end

helpers.describe("typing snapshot answers", function()
	helpers.it("paints back a snapshot stamped at the first second it accepts to save", function()
		local payload, stored = '{"manifest":{}}', {}
		with_snapshot(function() return table.concat(stored), "ok" end, function(snapshot)
			local original_open, original_rename = io.open, os.rename
			io.open = function()
				local file = {}
				function file:write(...) stored[#stored + 1] = table.concat({ ... }); return self end
				function file:close() return true end
				return file
			end
			os.rename = function() return true end
			local ok, saved = pcall(snapshot.save, payload, 1)
			io.open, os.rename = original_open, original_rename
			helpers.assert_true(ok and saved, tostring(saved))
			helpers.assert_eq(snapshot.load(), { payload = payload, generated_at = 1 })
		end)
	end)

	helpers.it("names a read that answered an error", function()
		with_snapshot(function() return nil, "error" end, function(snapshot, logs)
			helpers.assert_nil(snapshot.load())
			helpers.assert_true(contains(logs.warn, "read refused at read;"), table.concat(logs.warn, " | "))
		end)
	end)

	helpers.it("answers false, and records it, when the partial file cannot be removed", function()
		with_snapshot(function() return nil, "absent" end, function(snapshot, logs)
			local original = os.remove
			os.remove = function(path)
				if path == snapshot.PATH then return true end
				return nil, "refused", 13
			end
			local ok, removed = pcall(snapshot.remove)
			os.remove = original
			helpers.assert_true(ok, tostring(removed))
			helpers.assert_eq(removed, false)
			helpers.assert_true(contains(logs.debug, "removal committed=false."), table.concat(logs.debug, " | "))
		end)
	end)
end)

--- Loads the projection over a reader whose history can change or refuse.
local function with_projection(scenario)
	helpers.with_stub_scope(OWNERS, function()
		local logs = record_logs()
		local real = helpers.load_with_stubs("metrics.engine.reader.sqlite_reader")
		local projection = helpers.load_with_stubs("metrics.ui.metrics_typing.projection")
		local world = { complete = true, fingerprint = "one" }
		local reader = {
			next_day = real.next_day, split_bounds = real.split_bounds, merge_ngrams = real.merge_ngrams,
			history_fingerprint_exact = true,
			fingerprint = function() return world.fingerprint end,
			read_manifest = function() return {}, true end,
			read_today_split = function() return {}, true end,
			read_ngrams = function(_, first)
				local token = first and first > world.today and "future" or "past"
				return { c = { [token] = { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 } } }, world.complete
			end,
		}
		local function session(today)
			world.today = today
			return projection.session(reader, "/db.sqlite", today, { pause = function() end })
		end
		scenario(session, world, logs)
	end)
end

helpers.describe("typing history projection", function()
	helpers.it("records why the manifest was read from scratch", function()
		with_projection(function(session, world, logs)
			session("2026-10-20").manifest()
			helpers.assert_true(contains(logs.info, "from scratch (no cached projection)"),
				table.concat(logs.info, " | "))
			world.fingerprint = "two"
			session("2026-10-20").manifest()
			helpers.assert_true(contains(logs.info, "from scratch (past data changed)"),
				table.concat(logs.info, " | "))
		end)
	end)

	helpers.it("claims an extension only when every new day was read", function()
		with_projection(function(session, world, logs)
			session("2026-10-20").range("2026-10-01")
			world.complete = false
			session("2026-10-21").range("2026-10-01")
			helpers.assert_true(not contains(logs.info, "history extended"), table.concat(logs.info, " | "))
			world.complete = true
			session("2026-10-21").range("2026-10-01")
			helpers.assert_true(contains(logs.info, "history extended"), table.concat(logs.info, " | "))
		end)
	end)

	helpers.it("sends future rows even when the page holds the cached past history", function()
		with_projection(function(session)
			local first = Json.decode((session("2026-10-20").range("2026-10-01", nil, nil, nil)))
			local raw = session("2026-10-20").range("2026-10-01", "2026-12-01", nil, first.historical_serial)
			local decoded = Json.decode(raw)
			helpers.assert_true(decoded.historical ~= nil and decoded.historical.c.future ~= nil, raw)
			helpers.assert_nil(decoded.historical_serial, "a history holding future rows is never named")
		end)
	end)
end)
