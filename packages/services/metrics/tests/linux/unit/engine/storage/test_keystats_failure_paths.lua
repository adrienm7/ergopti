--- tests/unit/metrics/engine/storage/test_keystats_failure_paths.lua

--- ==============================================================================
--- MODULE: Keystats Failure Paths (Linux)
--- DESCRIPTION:
--- The unhappy ends of a write, a stop and a dashboard request: what is kept,
--- what is answered, and that nothing is written or answered a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")

local APP, DAY = "editor", "2026-03-10"

--- Runs a body with one member of a module replaced.
local function with(module, name, replacement, body)
	local owner = require(module)
	local previous = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = previous
	if not ok then error(failure, 0) end
end

--- Requests a dashboard operation and collects its answers.
local function request(w, kind)
	local answers = {}
	local accepted = w.kl.request_metrics_maintenance(kind, function(success, path, recorded)
		answers[#answers + 1] = { success = success, path = path, recorded = recorded }
	end)
	return accepted, answers
end

--- Every row of a family, one field each.
local function column(w, family, field)
	local values = {}
	for _, row in ipairs(w.raw(family)) do values[#values + 1] = row[field] end
	return values
end

local function sampler(world)
	local system = { events = {} }
	world.system = system
	function system.bind_event_capture() end
	function system.bind() end
	function system.take_events() local events = system.events; system.events = {}; return events end
	function system.snapshot() return { values = {} } end
	function system.acknowledge() end
	return system
end

local function observed(action) return { ts = "2026-03-10 11:00:00", date = DAY, action = action, metadata = {} } end

helpers.describe("keystats restores a write the writer did not take", function()
	World.it("keeps every queued row of every other family once and in order", function(w)
		local function produce(tag)
			w.system.events = { observed(tag) }
			w.type(APP, tag)
			w.kl.record_hotstring(APP, tag, "xy", w.advance(10), "autocorrect", 0)
			w.kl.on_app_focus("app_" .. tag, w.advance(10))
			w.kl.set_window_title("app_" .. tag, "one " .. tag, w.advance(10))
			w.kl.set_window_title("app_" .. tag, "two " .. tag, w.advance(10))
		end
		for index = 1, 9 do w.kl.record_hotstring(APP, "f" .. index, "xy", w.advance(10), "autocorrect", 0) end
		produce("a")
		w.mode = "refuse"
		w.kl.flush()
		w.advance(3600000)
		produce("b")
		w.kl.flush()
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(column(w, "system", "action"), { "a", "b" })
		helpers.assert_eq(column(w, "switches", "prev_app"), { "app_a" })
		helpers.assert_eq(column(w, "windows", "prev_title"), { "one a", "one b" })
		local kinds = column(w, "sessions", "kind")
		helpers.assert_eq(kinds[1], "session_start")
		helpers.assert_eq(select(2, table.concat(kinds, " "):gsub("session_start", "")), 2)
		helpers.assert_eq(#w.raw("roi"), 1)
	end, { system = sampler })

	--- Refuses one write while `during` types, then writes.
	local function refused(w, during)
		w.on_start = function()
			w.on_start = nil
			during()
		end
		w.mode = "refuse"
		w.kl.flush()
		w.mode = "commit"
		w.kl.flush()
	end

	World.it("keeps every row typed meanwhile, in order", function(w)
		w.type(APP, "a")
		refused(w, function()
			w.type(APP, "b")
			for _, letter in ipairs({ "c", "d", "e" }) do
				w.kl.on_keydown("\n", w.advance(100), APP)
				w.type(APP, letter)
			end
		end)
		helpers.assert_eq(w.texts(), { "ab\n", "c\n", "d\n", "e" })
		helpers.assert_eq(w.app_day(APP).chars, 8)
	end)

	World.it("starts a row of its own for what follows an exclusion met meanwhile", function(w)
		w.type(APP, "ab")
		refused(w, function()
			w.kl.set_script_paused(true)
			w.kl.set_script_paused(false)
			w.type(APP, "cd")
		end)
		helpers.assert_eq(w.texts(), { "ab", "cd" })
		helpers.assert_nil(w.ngrams(APP, "ngram_bigrams").bc)
	end)

	World.it("adds the pointer activity of both parts of a row", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.record_pointer("press", 272, 1, "mouse")
		w.type(APP, "a")
		refused(w, function()
			w.kl.record_pointer("press", 272, 1, "mouse")
			w.kl.record_pointer("press", 272, 1, "mouse")
		end)
		local rows = w.raw("typing")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq({ rows[1].mouse_clicks, rows[1].mouse_scrolls, rows[1].mouse_distance_px }, { 3, 0, 0 })
	end)
end)

helpers.describe("keystats write bookkeeping", function()
	World.it("numbers each write, so a page knows which one it saw", function(w)
		local first = w.kl.get_flush_status().generation
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().generation, first + 1)
		w.mode = "fail"
		w.type(APP, "a")
		w.kl.flush()
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().generation, first + 3, "a retry is a write of its own")
	end)

	World.it("stops calling the last write committed once none can start", function(w)
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().committed, true)
		w.transport = false
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
		w.transport = true
		w.mode = "refuse"
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
	end)

	World.it("waits for the key store before writing typed text", function(w)
		w.type(APP, "ab")
		with("metrics.engine.privacy.text_cipher", "is_waiting", function() return true end, function()
			helpers.assert_eq(w.kl.flush(), false)
			helpers.assert_eq(#w.operations, 0, "no row is written before it can be sealed")
			local _, answers = request(w, "purge")
			helpers.assert_eq(answers[1].success, false, "a purge that could not start says so")
		end)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab" })
		helpers.assert_eq(#w.raw("system"), 0)
	end)

	World.it("tells the vault when text is being written in clear", function(w)
		for enabled, expected in pairs({ [true] = 0, [false] = 1 }) do
			local told = 0
			with("metrics.engine.privacy.text_cipher", "is_enabled", function() return enabled end, function()
				with("metrics.engine.privacy.vault_pass", "recording_in_clear", function() told = told + 1 end, function()
					w.type(APP, "a")
					w.kl.flush()
				end)
			end)
			helpers.assert_eq(told, expected)
		end
	end)

	World.it("asks for a ledger export after each committed write only", function(w)
		local asked = 0
		with("metrics.engine.journal.device_ledger", "request_export", function() asked = asked + 1 end, function()
			w.type(APP, "a")
			w.mode = "fail"
			w.kl.flush()
			helpers.assert_eq(asked, 0)
			w.mode = "commit"
			w.kl.flush()
			helpers.assert_eq(asked, 1)
		end)
	end)
end)

helpers.describe("keystats write bookkeeping (2)", function()
	World.it("does not acknowledge a write twice when a pump is entered again", function(w)
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		local operation = w.operations[1]
		local pumps, inner = 0, nil
		operation.pump = function()
			pumps = pumps + 1
			if pumps == 1 then inner = w.kl.pump_flush() end
			return false
		end
		w.kl.pump_flush()
		helpers.assert_eq(pumps, 1, "the running observation is not entered again")
		helpers.assert_eq(inner, false)
		operation.pump = function() error("observation failed") end
		helpers.assert_eq(w.kl.pump_flush(), false)
		operation.pump = function() pumps = pumps + 1; return false end
		w.kl.pump_flush()
		helpers.assert_eq(pumps, 2, "a failed observation is tried again")
	end)

	World.it("keeps an open row when a periodic write has nothing to say", function(w)
		w.type(APP, "a")
		w.kl.flush_periodic()
		w.kl.flush_periodic()
		w.kl.flush_periodic()
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "a" })
	end)

	World.it("keeps an open row when the periodic write cannot be prepared", function(w)
		w.type(APP, "ab")
		with("metrics.engine.aggregate_walker", "batches_for_writer", function() error("refused") end, function()
			w.kl.on_keydown("\n", w.advance(100), APP)
			w.type(APP, "cd")
			helpers.assert_eq(w.kl.flush_periodic(), false)
			helpers.assert_eq(#w.operations, 0)
		end)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab\n", "cd" })
	end)

	World.it("writes a suggestion row once", function(w)
		w.kl.record_hotstring(APP, "a", "bb", w.advance(10), "autocorrect", 0)
		w.advance(31 * 24 * 3600 * 1000)
		w.kl.flush()
		local written = #w.raw("roi")
		helpers.assert_eq(written, 1)
		w.type(APP, "z")
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), written)
	end)

	World.it("drops a closed day from the live view once it is written", function(w)
		w.type(APP, "a")
		w.kl.flush()
		w.advance(24 * 3600 * 1000)
		w.kl.flush()
		local manifest = w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest
		helpers.assert_nil(manifest[DAY], "the written day comes from the store alone")
	end)
end)

helpers.describe("keystats ends a stop once", function()
	World.it("starts one final write however often it is asked to stop", function(w)
		w.kl.record_hotstring(APP, "a", "bb", w.advance(10), "autocorrect", 0)
		w.mode = "hold"
		helpers.assert_eq(w.kl.stop(), false)
		helpers.assert_eq(w.kl.stop(), false)
		helpers.assert_eq(w.operations[1].canceled, false, "a running write is not canceled")
		w.mode = "commit"
		w.operations[1].mode = "commit"
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(#w.operations, 1)
		helpers.assert_eq(#w.raw("roi"), 1)
	end)

	World.it("forgets the live speed and the waiting readers", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), APP) end
		w.mode = "hold"
		w.kl.flush()
		local told = 0
		w.kl.when_flush_settled(function() told = told + 1 end)
		w.kl.stop()
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
		w.operations[1].mode = "commit"
		w.kl.pump_flush()
		helpers.assert_eq(told, 0, "nobody is told during a shutdown")
	end)

	World.it("does not call itself stopped while the writer's fate is unknown", function(w)
		w.mode = "raise"
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.stop(), false)
	end)

	World.it("is stopped when no final write can start", function(w)
		w.transport = false
		w.type(APP, "a")
		helpers.assert_eq(w.kl.stop(), true)
	end)

	World.it("is not stopped while the writer keeps its transport", function(w)
		local released = false
		with("metrics.engine.journal.sqlite_writer", "release_flush_transport", function() return released end, function()
			helpers.assert_eq(w.kl.stop(), false)
			released = true
			helpers.assert_eq(w.kl.stop(), true)
		end)
	end)

	World.it("writes the summary only while the keyboard is quiet", function(w)
		local path = Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json")
		w.type(APP, "a")
		os.remove(path)
		with("core.events.input_activity", "config_folder_quiet", function() return false end, function()
			w.kl.flush()
			helpers.assert_nil(io.open(path, "rb"), "nothing is written between two keys")
		end)
		w.kl.flush()
		local file = assert(io.open(path, "rb"), "a quiet keyboard lets the summary be written")
		file:close()
	end, { writer = { open_db = function() return false, "sqlite_unavailable" end,
		is_available = function() return false end } })

	World.it("writes no summary it cannot encode", function(w)
		w.type("bad\255app", "a")
		local path = Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json")
		os.remove(path)
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_nil(io.open(path, "rb"))
	end, { writer = { open_db = function() return false, "sqlite_unavailable" end,
		is_available = function() return false end } })
end)

helpers.describe("keystats answers a dashboard request once and truthfully", function()
	World.it("says the purge is recorded when a purged file remains", function(w)
		with("metrics.engine.studio_snapshot", "retire", function() return false end, function()
			local _, answers = request(w, "purge")
			helpers.assert_eq(answers, { { success = false, recorded = true } })
		end)
		with("metrics.engine.left_files", "sweep", function() return false end, function()
			local _, answers = request(w, "purge")
			helpers.assert_eq(answers, { { success = false, recorded = true } })
		end)
		helpers.assert_eq(#w.raw("system"), 2)
	end)

	World.it("sends nothing but the tombstone and an emptied open record", function(w)
		w.type(APP, "abcde")
		request(w, "purge")
		local upserts = {}
		for _, entry in ipairs(w.committed[1].upserts) do upserts[#upserts + 1] = { entry.kind, entry.args[1] } end
		helpers.assert_eq(upserts, { { "open_walk", "[]" } })
		for family, rows in pairs(w.committed[1].raw) do
			helpers.assert_eq(#rows, family == "system" and 1 or 0, family)
		end
		w.kl.flush()
		helpers.assert_eq(#w.upserts("session"), 0)
		helpers.assert_eq(#w.upserts("open_walk"), 1)
	end)

	World.it("removes only its own refused tombstone from what waits", function(w)
		w.system.events = { observed("lock") }
		w.mode = "refuse"
		w.kl.flush()
		local _, answers = request(w, "purge")
		helpers.assert_eq(answers[1].success, false)
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(column(w, "system", "action"), { "lock" })
	end, { system = sampler })

	World.it("dates the tombstone in UTC whatever the zone", function(w)
		with("core.timing.host_zone", "local_fields", function(seconds) return os.date("!*t", seconds + 3600) end,
			function() request(w, "purge") end)
		local row = w.raw("system")[1]
		helpers.assert_eq(row.ts, row.metadata.utc)
		helpers.assert_eq(row.ts:sub(1, 19), os.date("!%Y-%m-%d %H:%M:%S", World.NOON))
	end)

	World.it("drops the word being typed at a purge", function(w)
		local context = { app_id = APP, native_identity = 7, title = "t" }
		local function unknown() return false end
		for _ = 1, 5 do
			w.kl.record_roi_text("secretword", context, unknown)
			request(w, "purge")
			w.kl.record_roi_text(" ", context, unknown)
		end
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
	end)

	World.it("retries the write it owes before copying the store", function(w)
		w.mode = "fail"
		w.type(APP, "a")
		w.kl.flush()
		w.mode = "commit"
		local getenv = os.getenv
		os.getenv = function(name) if name == "XDG_DOWNLOAD_DIR" then return Home.path() end return getenv(name) end
		local ok, failure = pcall(function()
			local _, answers = request(w, "export")
			helpers.assert_eq(answers[1].success, true)
			helpers.assert_eq(w.texts(), { "a" })
		end)
		os.getenv = getenv
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("keystats answers a dashboard request once and truthfully (2)", function()
	World.it("copies once even when the copy pumps the writer", function(w)
		local getenv = os.getenv
		os.getenv = function(name) if name == "XDG_DOWNLOAD_DIR" then return Home.path() end return getenv(name) end
		local writer = require("metrics.engine.journal.sqlite_writer")
		local exec = writer.exec_sql
		local copies = 0
		writer.exec_sql = function()
			copies = copies + 1
			if copies == 1 then w.kl.pump_flush() end
			return true
		end
		local ok, failure = pcall(function()
			local _, answers = request(w, "export")
			helpers.assert_eq(copies, 1)
			helpers.assert_eq(#answers, 1)
		end)
		writer.exec_sql, os.getenv = exec, getenv
		if not ok then error(failure, 0) end
	end)

	World.it("says no when the copy raises or there is no home", function(w)
		local getenv = os.getenv
		os.getenv = function(name)
			if name == "XDG_DOWNLOAD_DIR" or name == "HOME" then return nil end
			return getenv(name)
		end
		local ok, failure = pcall(function()
			local _, answers = request(w, "export")
			helpers.assert_eq(answers, { { success = false, recorded = false } })
		end)
		os.getenv = function(name) if name == "XDG_DOWNLOAD_DIR" then return Home.path() end return getenv(name) end
		if ok then
			ok, failure = pcall(function()
				with("metrics.engine.journal.sqlite_writer", "exec_sql", function() error("disk") end, function()
					local _, answers = request(w, "export")
					helpers.assert_eq(answers, { { success = false, recorded = false } })
				end)
			end)
		end
		os.getenv = getenv
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("keystats JSON export of a suppressed session", function()
	World.it("writes a true flag as true", function(w)
		w.kl.suppress()
		helpers.assert_eq(require("core.text.engine.json").decode(w.kl.export_json()).suppressed, true)
	end)
end)
