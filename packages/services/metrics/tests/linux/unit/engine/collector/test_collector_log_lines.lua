--- tests/unit/metrics/engine/collector/test_collector_log_lines.lua

--- ==============================================================================
--- MODULE: Collector Log Lines (Linux)
--- DESCRIPTION:
--- The log is what a user can send when the statistics are missing or wrong.
--- Each case makes one situation really happen and reads its line: told once, at
--- its level, with the detail a diagnosis needs and nothing the user typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local logged = require("tests.support.logger_capture")
local with = require("tests.support.metrics.replaced")

local APP, SECRET = "editor", "zzsecret"
local KEYSTATS, WRITER = "metrics.engine.keystats", "metrics.engine.journal.sqlite_writer"
local PREFERENCES, STUDIO = "metrics.engine.preferences", "metrics.engine.studio_snapshot"
local FILES, MIGRATION = "core.fs.adapters.file_system", "metrics.engine.privacy.text_migration"
local WITHOUT_STORE = { open_db = function() return false, "sqlite_unavailable" end,
	is_available = function() return false end }

local function refuse() return false end

--- Asks for an Export or a Purge and waits for its answer.
--- @return boolean success
local function request(w, kind)
	local answer
	assert(w.kl.request_metrics_maintenance(kind, function(success) answer = success end))
	World.await(w, function() return answer ~= nil end)
	return answer
end

--- Runs a body with the Downloads folder at a path.
local function downloads_at(folder, body)
	local getenv = os.getenv
	with(os, "getenv", function(name)
		if name == "XDG_DOWNLOAD_DIR" then return folder end
		return getenv(name)
	end, body)
end

--- Registers one case per line. `provoke` makes the situation happen and answers
--- what the caller got, compared with `answers`; `text` is the line's whole end,
--- or with `partly` any part of it.
local function cases(list)
	for label, case in pairs(list) do
		World.it(label, function(w)
			local text = type(case.text) == "function" and case.text(w) or case.text
			local answer
			local lines = logged(function() answer = case.provoke(w) end)
			local told, ending = 0, " " .. text
			for _, line in ipairs(lines) do
				if line:sub(1, #case.level + 1) == case.level .. " " and (line:sub(-#ending) == ending or case.partly and line:find(ending, 1, true)) then told = told + 1 end
				helpers.assert_true(line:find(SECRET, 1, true) == nil, "typed text in the log: " .. line)
			end
			helpers.assert_eq(told, 1, table.concat(lines, "\n"))
			helpers.assert_eq(answer, case.answers)
		end, { writer = case.writer })
	end
end

helpers.describe("the collector tells what it refuses to record", function()
	cases({
		["a media key without its keyboard"] = { level = "error", answers = false,
			text = "A media key press has no device identity; it is not counted.",
			provoke = function(w) return w.kl.record_media_press(APP, 164, nil) end },
		["a shortcut without a name"] = { level = "warn",
			text = "record_shortcut(): no key name — the event would say only that something fired, so it is dropped.",
			provoke = function(w) return w.kl.record_shortcut(APP, "") end },
		["a prediction event of an unknown kind"] = { level = "error",
			text = "record_llm_event(): 'rejected' is not an events_llm kind; the event is dropped.",
			provoke = function(w) return w.kl.record_llm_event(APP, "rejected", { prediction = SECRET }) end },
		["a category score out of range"] = { level = "error", answers = false,
			text = function()
				local Store = require("metrics.engine.apps.category_store")
				local _, reason = Store.set(Store.empty(), APP, "Work", 1e9)
				return "set_app_category(): refused for 'editor': " .. assert(reason) .. "."
			end,
			provoke = function(w) return w.kl.set_app_category(APP, "Work", 1e9) end },
	})
end)

helpers.describe("the collector tells what it was asked to do", function()
	cases({
		["where its store is"] = { level = "info", answers = true,
			text = function() return "SQLite persistence active: " .. Home.path("metrics.sqlite") end,
			provoke = function(w) return w.kl.init(Home.options()) end },
		["a suggestion was offered"] = { level = "debug", text = "Suggestion offered (llm_suggested).",
			provoke = function(w) return w.kl.record_suggestion(APP, "llm", w.now) end },
		["a private expansion fired, without it"] = { level = "debug",
			text = "Private expansion fired (content withheld).",
			provoke = function(w)
				return w.kl.record_hotstring(APP, SECRET, SECRET .. " in full", w.now, "personal", nil, true)
			end },
		["an application was given a category"] = { level = "debug", answers = true,
			text = "Category for 'editor': Work (score 2).",
			provoke = function(w) return w.kl.set_app_category(APP, "Work", 2) end },
		["the statistics were turned off"] = { level = "debug", answers = true, text = "Metrics collection: false.",
			provoke = function(w) return w.kl.set_enabled(false) end },
		["how many applications are excluded, not which"] = { level = "debug", answers = true,
			text = "Excluded applications: 2.",
			provoke = function(w) return w.kl.set_disabled_apps({ SECRET, "bank" }) end },
		["a configuration was applied"] = { level = "debug", answers = true,
			text = "Collector configuration applied without historical conversion.",
			provoke = function(w) return w.kl.apply_configuration(w.kl.configuration_snapshot()) end },
		["what was typed is saved"] = { level = "info", answers = true, partly = true,
			text = "Session flush received its SQLite COMMIT and native cleanup",
			provoke = function(w) w.type(APP, SECRET); return w.kl.flush() end },
		["a purge waits for the write under way"] = { level = "start", answers = true,
			text = "Metrics purge requested; waiting for the flush to settle.",
			provoke = function(w)
				w.mode = "hold"
				w.type(APP, "a")
				w.kl.flush()
				return w.kl.request_metrics_maintenance("purge", function() end)
			end },
	})
end)

helpers.describe("the collector tells which change it could not make", function()
	cases({
		["turning the statistics off is not saved"] = { level = "error", answers = { false, true },
			text = "Metrics collection state was not persisted — it was not changed.",
			provoke = function(w)
				local changed
				with(PREFERENCES, "set", refuse, function() changed = w.kl.set_enabled(false) end)
				return { changed, w.kl.is_enabled() }
			end },
		["the stored text is being converted"] = { level = "error",
			text = "Collector configuration is owned by an active historical conversion.",
			provoke = function(w)
				local snapshot
				with(MIGRATION, "is_running", function() return true end,
					function() snapshot = w.kl.configuration_snapshot() end)
				return snapshot
			end },
		["the saved Studio read stays after a reset"] = { level = "error", answers = false,
			text = "The saved Ergopti Studio read could not be retired; caches were not fully purged.",
			provoke = function(w)
				local cleared
				with(STUDIO, "retire", refuse, function() cleared = w.kl.clear_cache() end)
				return cleared
			end },
		["the saved Studio read stays after a purge"] = { level = "error", answers = false,
			text = "Metrics purge applied, but the saved Ergopti Studio read could not be removed.",
			provoke = function(w)
				local answer
				with(STUDIO, "retire", refuse, function() answer = request(w, "purge") end)
				return answer
			end },
	})
end)

helpers.describe("the collector tells why nothing was written", function()
	cases({
		["the write could not be prepared, and it keeps the keys"] = { level = "error", answers = { false, true, 1 },
			text = "SQLite flush preparation refused; pending source remains retained.",
			provoke = function(w)
				w.type(APP, "a")
				w.kl.record_media_press(APP, 164, "1")
				local failed
				with(WRITER, "media_available", function() error("gone") end, function() failed = w.kl.flush() end)
				return { failed, w.kl.flush(), #w.raw("typing") }
			end },
		["the writer raised, and the write is still owed"] = { level = "error", answers = { false, true },
			text = "SQLite dispatch raised; uncertain ownership and source remain retained.",
			provoke = function(w)
				w.type(APP, "a")
				w.mode = "raise"
				return { w.kl.flush(), w.kl.has_flush_debt() }
			end },
		["it was never started"] = { level = "warn", answers = false,
			text = "flush(): no log directory configured.",
			provoke = function()
				local restore, answer = helpers.keep_loaded({ KEYSTATS }), nil
				package.loaded[KEYSTATS] = nil
				local ok, failure = pcall(function() answer = require(KEYSTATS).flush() end)
				restore()
				if not ok then error(failure, 0) end
				return answer
			end },
		["the previous summary cannot be read, with the system's reason"] = { level = "error", answers = false,
			writer = WITHOUT_STORE,
			text = function()
				return "flush(): cannot read the previous summary at '" .. Home.path("logs/keystrokes_")
					.. os.date("%Y-%m-%d") .. ".json' — EIO."
			end,
			provoke = function(w)
				local answer
				with(FILES, "read_with_status", function() return nil, "error", "EIO" end,
					function() answer = w.kl.flush() end)
				return answer
			end },
		["the Downloads folder is absent"] = { level = "error", answers = false,
			text = function() return "Metrics export destination " .. Home.path("absent") .. " does not exist." end,
			provoke = function(w)
				local answer
				downloads_at(Home.path("absent"), function() answer = request(w, "export") end)
				return answer
			end },
		["the copy raised, with what it raised"] = { level = "error", answers = false,
			text = "Metrics export raised: no space left.",
			provoke = function(w)
				local answer
				require(WRITER).exec_sql = function() error("no space left", 0) end
				downloads_at(Home.path(), function() answer = request(w, "export") end)
				return answer
			end },
	})
end)
