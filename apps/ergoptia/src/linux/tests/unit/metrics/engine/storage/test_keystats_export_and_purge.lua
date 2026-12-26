--- tests/unit/metrics/engine/storage/test_keystats_export_and_purge.lua

--- ==============================================================================
--- MODULE: Keystats Export and Purge (Linux)
--- DESCRIPTION:
--- What leaves the collector other than by the periodic write: the session
--- export, the summary written when there is no database, the dashboard's
--- Export and Purge, and the application categories the user assigns.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Json = require("core.text.engine.json")

local APP = "editor"

--- Reads a whole file, or nil.
local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- The summary of today in the case's log folder.
local function summary() return read(Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json")) end

--- Runs a body with the Downloads folder pointed inside the case's home.
local function with_downloads(folder, body)
	local getenv = os.getenv
	os.getenv = function(name)
		if name == "XDG_DOWNLOAD_DIR" then return folder end
		return getenv(name)
	end
	local ok, failure = pcall(body)
	os.getenv = getenv
	if not ok then error(failure, 0) end
end

helpers.describe("keystats exports the session", function()
	World.it("writes every control and quote of an application name as valid JSON", function(w)
		local app = 'a"b\\c\nd\re\tf\bg\fh\1i' .. string.char(31)
		w.type(app, "x")
		local text = w.kl.export_json()
		helpers.assert_true(text:find("[%z\1-\31]") == nil, "no raw control travels in JSON")
		local decoded = Json.decode(text)
		helpers.assert_eq(decoded.apps[app].keystrokes, 1)
		helpers.assert_eq(decoded.keystrokes, 1)
		helpers.assert_eq(decoded.suppressed, false)
	end)

	World.it("writes numbers that are not finite as zero", function(w)
		for app, stamp in pairs({ nan = 0 / 0, high = math.huge, low = -math.huge }) do
			w.kl.record_app_key(app, "a", stamp)
		end
		local decoded = Json.decode(w.kl.export_json())
		for _, app in ipairs({ "nan", "high", "low" }) do
			helpers.assert_eq(decoded.apps[app].first_seen, 0, app)
		end
	end)

	World.it("exports an empty session as objects, not arrays", function(w)
		local text = w.kl.export_json()
		helpers.assert_true(text:find('"apps":{}', 1, true) ~= nil, text)
		helpers.assert_eq(Json.decode(text).keystrokes, 0)
	end)

	World.it("refuses to export a name that is not text", function(w)
		w.type("bad\255app", "a")
		local text, reason = w.kl.export_json()
		helpers.assert_nil(text)
		helpers.assert_eq(reason, "session contains invalid UTF-8")
	end)
end)

helpers.describe("keystats without a database", function()
	local absent = { writer = { open_db = function() return false, "sqlite_unavailable" end,
		is_available = function() return false end } }

	World.it("saves a summary and keeps the typed rows in memory", function(w)
		helpers.assert_eq(w.kl.get_privacy_state().storage_blocked, false)
		w.type(APP, "abc")
		helpers.assert_eq(w.kl.flush(), false, "a summary is not a saved session")
		helpers.assert_eq(Json.decode(summary()).keystrokes, 3)
		helpers.assert_eq(#w.operations, 0)
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 3)
		w.type(APP, "d")
		w.kl.flush()
		helpers.assert_eq(Json.decode(summary()).keystrokes, 4, "the summary is replaced")
		helpers.assert_true(summary():sub(-1) == "\n")
	end, absent)

	World.it("says the history is partial and still shows the keys in memory", function(w)
		w.type(APP, "a")
		local range = w.kl.get_range_payload(nil, nil, nil)
		helpers.assert_eq(range.incomplete, true)
		helpers.assert_eq(range.today[APP].c.a.c, 1)
		local today = w.kl.get_today_payload()
		helpers.assert_eq(today.incomplete, true)
		helpers.assert_eq(today.today[APP].c.a.c, 1)
		local payload = w.kl.get_dashboard_payload()
		helpers.assert_eq(payload.metrics_manifest_incomplete, true)
		helpers.assert_eq(payload.metrics_manifest["2026-03-10"][APP].chars, 1)
		local read_back, reason = w.kl.open_hotstring_usage(nil, nil, nil)
		helpers.assert_nil(read_back)
		helpers.assert_eq(reason, "SQLite projection unavailable")
		helpers.assert_eq(w.kl.is_vault_sealed(), false)
		helpers.assert_eq(w.kl.migrate_stored_text(), false)
		helpers.assert_eq(w.kl.request_metrics_maintenance("purge", function() end), false)
		helpers.assert_eq(w.reads.manifest + w.reads.range, 0, "an unusable store is not read")
	end, absent)

	World.it("writes the summary once at the stop", function(w)
		w.type(APP, "ab")
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(Json.decode(summary()).keystrokes, 2)
		os.remove(Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json"))
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_nil(summary())
	end, absent)

	World.it("blocks every recording when the database refuses the device", function(w)
		helpers.assert_eq(w.kl.get_privacy_state().storage_blocked, true)
		w.type(APP, "secret")
		helpers.assert_eq(w.kl.is_collecting(), false)
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 0)
		helpers.assert_eq(w.kl.get_session_stats().keystrokes, 0)
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(#w.operations, 0)
	end, { writer = { register_device = function() return false end } })

	for label, refused in pairs({
		["the token encoding"] = { ensure_token_encoding = function() return false end },
		["the awake definition"] = { ensure_awake_definition = function() return false end },
		["the schema"] = { open_db = function() return false, "schema refused" end },
	}) do
		World.it("blocks every recording when the database refuses " .. label, function(w)
			helpers.assert_eq(w.kl.get_privacy_state().storage_blocked, true)
			w.type(APP, "secret")
			helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 0)
		end, { writer = refused })
	end
end)

--- Requests an operation and collects its answers.
local function request(w, kind)
	local answers = {}
	local accepted = w.kl.request_metrics_maintenance(kind, function(success, path, recorded)
		answers[#answers + 1] = { success = success, path = path, recorded = recorded }
	end)
	if accepted and kind == "purge" and w.mode == "commit" then World.await(w, function() return #answers > 0 end) end
	return accepted, answers
end

helpers.describe("keystats answers the dashboard's Export and Purge", function()
	World.it("refuses an unknown request or one with nobody to answer", function(w)
		helpers.assert_eq(w.kl.request_metrics_maintenance("erase", function() end), false)
		helpers.assert_eq(w.kl.request_metrics_maintenance("purge", nil), false)
		helpers.assert_eq(w.kl.purge_generation(), 0)
	end)

	World.it("copies the settled store into the Downloads folder and says where", function(w)
		with_downloads(Home.path(), function()
			local accepted, answers = request(w, "export")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].success, true)
			helpers.assert_eq(answers[1].recorded, false)
			local prefix = Home.path() .. "/" .. require("metrics.engine.maintenance").EXPORT_PREFIX
			helpers.assert_true(answers[1].path:find(prefix, 1, true) == 1, answers[1].path)
			helpers.assert_true(w.statements[1]:find(answers[1].path, 1, true) ~= nil, "that file is the one written")
			helpers.assert_eq(w.kl.purge_generation(), 0, "an export purges nothing")
		end)
	end)

	World.it("answers an export it could not write without naming a file", function(w)
		with_downloads(Home.path(), function()
			w.sql_succeeds = false
			local _, answers = request(w, "export")
			helpers.assert_eq(answers[1].success, false)
			helpers.assert_nil(answers[1].path)
		end)
		with_downloads(Home.path("no-such-folder"), function()
			local _, answers = request(w, "export")
			helpers.assert_eq(answers[1].success, false)
			helpers.assert_eq(#w.statements, 1, "nothing is copied to a folder that is absent")
		end)
	end)

	World.it("owns one request until it answers, after the running write", function(w)
		with_downloads(Home.path(), function()
			w.mode = "hold"
			w.type(APP, "a")
			w.kl.flush()
			local accepted, answers = request(w, "export")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(request(w, "export"), false, "one request at a time")
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(#w.statements, 0, "no copy of a store being written")
			w.mode = "commit"
			w.operations[1].mode = "commit"
			w.kl.pump_flush()
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].success, true)
			w.kl.pump_flush()
			helpers.assert_eq(#answers, 1, "answered once")
		end)
	end)
end)

helpers.describe("keystats answers the dashboard's Export and Purge (2)", function()
	World.it("writes a purge alone, over what was typed before it", function(w)
		w.type(APP, "secret ")
		w.kl.record_hotstring(APP, "q", "typed", w.advance(10), "autocorrect", 0)
		w.kl.on_app_focus(APP, w.advance(10))
		local accepted, answers = request(w, "purge")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(answers[1].success, true)
		helpers.assert_eq(answers[1].recorded, false)
		local rows = w.raw("system")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].action, "metrics_purge")
		helpers.assert_eq(rows[1].date, os.date("%Y-%m-%d", World.NOON))
		helpers.assert_eq(rows[1].ts, rows[1].metadata.utc)
		helpers.assert_eq(#w.raw("typing"), 0)
		helpers.assert_eq(#w.raw("hotstrings"), 0)
		helpers.assert_eq(#w.upserts("app_day"), 0)
		helpers.assert_eq(#w.upserts("ngrams"), 0)
		w.kl.flush()
		helpers.assert_eq(#w.upserts("app_day"), 0, "the purged counts are never written later")
		helpers.assert_eq(#w.raw("typing"), 0)
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).chars, 1, "what is typed after the purge is counted")
		helpers.assert_eq(w.texts(), { "b" })
		helpers.assert_eq(w.kl.purge_generation(), 2)
	end)

	World.it("answers a purge only once its write is committed", function(w)
		w.mode = "fail"
		local _, answers = request(w, "purge")
		helpers.assert_eq(#answers, 0, "a rolled back write is still owed")
		w.mode = "commit"
		w.kl.flush()
		World.await(w, function() return #answers > 0 end)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].success, true)
		helpers.assert_eq(#w.raw("system"), 1)
	end)

	World.it("says no and never purges later when no write could start", function(w)
		w.mode = "refuse"
		local _, answers = request(w, "purge")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].success, false)
		w.mode = "commit"
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(#w.raw("system"), 0, "a refused purge must not be written afterwards")
		helpers.assert_eq(w.texts(), { "b" })
	end)

	World.it("answers a request that never started at the stop", function(w)
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		local _, answers = request(w, "purge")
		w.kl.stop()
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].success, false)
		helpers.assert_eq(w.kl.purge_generation(), 1, "a reader must still drop its earlier pages")
	end)

	World.it("survives a receiver that raises", function(w)
		with_downloads(Home.path(), function()
			helpers.assert_eq(w.kl.request_metrics_maintenance("export", function() error("page gone") end), true)
			local accepted = request(w, "export")
			helpers.assert_eq(accepted, true, "the earlier request is over")
		end)
	end)
end)

helpers.describe("keystats keeps the categories the user assigns", function()
	local function categories(w) return w.kl.get_dashboard_payload({ include_prefetch = false }).user_categories end

	World.it("stores a category and its score, shown on the next read", function(w)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(w.kl.set_app_category("editor", "Work", 2), true)
		helpers.assert_eq(categories(w).editor, { type = "Work", score = 2 })
		helpers.assert_eq(w.reads.manifest, 2, "the cached manifest is rebuilt after an edit")
		helpers.assert_eq(w.kl.set_app_category("mail", "Chat"), true)
		helpers.assert_eq(categories(w).mail.score, 0)
	end)

	World.it("refuses an edit without an application, a category or a storable score", function(w)
		for _, edit in ipairs({ { "", "Work" }, { nil, "Work" }, { "editor", "" }, { "editor", nil },
			{ "editor", "Work", 1e9 } }) do
			helpers.assert_eq(w.kl.set_app_category(edit[1], edit[2], edit[3]), false)
		end
		helpers.assert_eq(categories(w), {})
	end)

	World.it("honors an interactive edit receipt once, and only on the file it was read from", function(w)
		local first = assert(w.kl.capture_app_category_edit())
		local stale = assert(w.kl.capture_app_category_edit())
		helpers.assert_eq(w.kl.set_app_category("editor", "Work", 1, first), true)
		helpers.assert_eq(w.kl.set_app_category("editor", "Play", 1, first), false, "a receipt is used once")
		helpers.assert_eq(w.kl.set_app_category("editor", "Play", 1, stale), false, "the file changed since")
		helpers.assert_eq(w.kl.set_app_category("editor", "Play", 1, {}), false)
		helpers.assert_eq(categories(w).editor.type, "Work")
	end)
end)
