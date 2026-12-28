--- tests/unit/metrics/engine/keystats/test_keystats_says.lua

--- ==============================================================================
--- MODULE: Keystats Field Log (Linux)
--- DESCRIPTION:
--- A user who finds no statistics has only the log to read. Each refusal must
--- say which one it is, once, and a healthy run must say none of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local logged = require("tests.support.logger_capture")

local APP = "editor"
local WRITER = "metrics.engine.journal.sqlite_writer"

--- How many lines of a level hold a text.
local function said(lines, level, text)
	local count = 0
	for _, line in ipairs(lines) do
		if line:sub(1, #level) == level and line:find(text, 1, true) then count = count + 1 end
	end
	return count
end

--- Runs a body with one member of a module replaced.
local function with(module, name, replacement, body)
	local owner = require(module)
	local previous = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = previous
	if not ok then error(failure, 0) end
end

--- What a new start of the collector logs.
local function restarted(w)
	return logged(function() w.kl.init(Home.options()) end)
end

helpers.describe("keystats says how its start went", function()
	local MALFORMED, UNREAD = "Open session record is malformed", "Open session record could not be read"

	for label, case in pairs({
		["nothing was open"] = { malformed = 0, unread = 0 },
		["an empty record"] = { record = "[]", malformed = 0, unread = 0 },
		["a sound record"] = {
			record = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null}]', malformed = 0, unread = 0 },
		["a record that is no list"] = { record = '{"date":"2026-03-09"}', malformed = 1, unread = 0 },
		["a refused read"] = { refused = true, malformed = 0, unread = 1 },
	}) do
		World.it("after " .. label, function(w)
			w.open_walk = case.record
			local writer = require(WRITER)
			if case.refused then writer.read_open_walk = function() return nil, false end end
			local lines = restarted(w)
			helpers.assert_eq(said(lines, "warn", MALFORMED), case.malformed)
			helpers.assert_eq(said(lines, "warn", UNREAD), case.unread)
		end)
	end

	local CLEANUP = "SQLite cleanup after failed admission was refused."
	for label, case in pairs({
		["closes"] = { close = function() return true end, said = 0 },
		["refuses to close"] = { close = function() return false end, said = 1 },
		["raises on closing"] = { close = function() error("busy") end, said = 1 },
	}) do
		World.it("when a refused store " .. label, function(w)
			local writer = require(WRITER)
			writer.register_device, writer.close_db = function() return false end, case.close
			local lines = restarted(w)
			helpers.assert_eq(said(lines, "error", CLEANUP), case.said)
			helpers.assert_eq(said(lines, "error", "Metrics capture blocked"), 1)
			helpers.assert_eq(said(lines, "info", "JSON fallback active"), 0)
		end)
	end

	World.it("naming its folder once it runs", function(w)
		local lines = restarted(w)
		helpers.assert_eq(said(lines, "success", "Keystats initial"), 1)
		helpers.assert_eq(said(lines, "success", Home.path("logs")), 1)
	end)

	World.it("when there is no SQLite at all", function(w)
		require(WRITER).open_db = function() return false, "sqlite_unavailable" end
		local lines = restarted(w)
		helpers.assert_eq(said(lines, "error", "Metrics capture blocked"), 0)
		helpers.assert_eq(said(lines, "info", "JSON fallback active"), 1)
	end)

	World.it("when categories already moved to their file stay in the old store", function(w)
		local text = "Legacy category scores were imported but not deleted"
		require("metrics.engine.reader.sqlite_reader").read_legacy_category_scores = function() return { editor = {} } end
		with("metrics.engine.apps.category_file", "import_legacy", function() return true end, function()
			for _, deleted in ipairs({ true, false }) do
				require(WRITER).drop_legacy_category_scores = function() return deleted end
				helpers.assert_eq(said(restarted(w), "warn", text), deleted and 0 or 1)
			end
		end)
	end)

	World.it("when the vault cannot be opened, and only then", function(w)
		local VAULT = "metrics.engine.privacy.vault"
		with(VAULT, "keyring", function() return nil end, function()
			with(VAULT, "open", function() return true end, function()
				helpers.assert_eq(said(restarted(w), "error", "Metrics vault not opened"), 0)
			end)
			with(VAULT, "open", function() error("no key store") end, function()
				helpers.assert_eq(said(restarted(w), "error", "Metrics vault not opened"), 1)
			end)
		end)
	end)
end)

helpers.describe("keystats says each change of what it may record once", function()
	World.it("for a suppression, a pause and the focused field", function(w)
		local lines = logged(function()
			w.kl.unsuppress()
			w.kl.suppress()
			w.kl.suppress()
			w.kl.unsuppress()
			w.kl.set_script_paused(false)
			w.kl.set_script_paused(true)
			w.kl.set_script_paused(true)
			w.kl.set_script_paused(false)
		end)
		helpers.assert_eq(said(lines, "debug", "Keystroke logging suppressed"), 1)
		helpers.assert_eq(said(lines, "debug", "Keystroke logging resumed"), 1)
		helpers.assert_eq(said(lines, "info", "Metrics collection paused with the driver."), 1)
		helpers.assert_eq(said(lines, "info", "Metrics collection resumed with the driver."), 1)
		local first = logged(function() w.kl.set_secure_field(false); w.kl.set_secure_field(true) end)
		helpers.assert_eq(said(first, "debug", "Focused field unknown or secure: metrics paused."), 1)
		helpers.assert_eq(said(first, "debug", "Focused field admitted: metrics recorded."), 0)
		local second = logged(function() w.kl.set_secure_field(true); w.kl.set_secure_field(false) end)
		helpers.assert_eq(said(second, "debug", "Focused field unknown or secure: metrics paused."), 0)
		helpers.assert_eq(said(second, "debug", "Focused field admitted: metrics recorded."), 1)
	end)

	World.it("names the filter whose change was refused", function(w)
		with("metrics.engine.preferences", "admit", function() return false end, function()
			for name, change in pairs({
				["Private-browsing"] = function() return w.kl.set_private_filter_enabled(false) end,
				["Excluded-applications"] = function() return w.kl.set_disabled_apps({ "bank" }) end,
				["Secure-field"] = function() return w.kl.set_secure_filter_enabled(false) end,
				["System-auth"] = function() return w.kl.set_system_auth_filter_enabled(false) end,
			}) do
				local answer
				local lines = logged(function() answer = change() end)
				helpers.assert_eq(answer, false, name)
				helpers.assert_eq(said(lines, "error", name .. " filter change refused"), 1, name)
			end
		end)
	end)

	World.it("blames the caller of a pause that is neither on nor off", function(w)
		local function caller() w.kl.set_script_paused("yes") end
		local ok, failure = pcall(caller)
		helpers.assert_eq(ok, false)
		helpers.assert_true(failure:find("test_keystats_says.lua", 1, true) ~= nil, failure)
		helpers.assert_true(failure:find("needs a boolean pause state", 1, true) ~= nil, failure)
	end)

	World.it("names what a part of the driver reported wrongly", function(w)
		for message, report in pairs({
			["not an events_network kind: teleport"] = function() w.kl.record_network_event("teleport") end,
			["not a window-topology or capture-presence kind: teleport"] = function()
				w.kl.record_topology_event("teleport")
			end,
			["a clipboard chord needs its time"] = function() w.kl.record_clipboard_chord(APP, "copy") end,
			["a pointer withdrawal is a function"] = function() w.kl.withdraw_for_pointer("no") end,
		}) do
			local ok, failure = pcall(report)
			helpers.assert_eq(ok, false, message)
			helpers.assert_true(failure:find(message, 1, true) ~= nil, failure)
		end
	end)

	World.it("names what a category edit lacks", function(w)
		for message, edit in pairs({
			["an application name is required"] = { "", "Work" },
			["a category is required for 'editor'"] = { APP, "" },
		}) do
			for _, missing in ipairs({ false, true }) do
				local app, category = edit[1], edit[2]
				if missing then app, category = app ~= "" and app or nil, category ~= "" and category or nil end
				local answer
				local lines = logged(function() answer = w.kl.set_app_category(app, category) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(said(lines, "error", message), 1, message)
			end
		end
	end)
end)

helpers.describe("keystats says which keys it cannot count", function()
	for label, answer in pairs({ ["unreadable"] = { nil, "error" }, ["read only in part"] = { "{}", "error" } }) do
		World.it("when the media catalogue is " .. label, function(w)
			with("core.fs.adapters.file_system", "read_with_status", function() return answer[1], answer[2] end, function()
				local loaded
				local lines = logged(function() loaded = w.kl.load_media_policy() end)
				helpers.assert_eq(loaded, false)
				helpers.assert_eq(said(lines, "error", "The media key catalogue was refused"), 1)
				helpers.assert_eq(said(lines, "error", "unreadable"), 1)
			end)
		end)
	end

	World.it("but not when the media catalogue is sound", function(w)
		local loaded
		local lines = logged(function() loaded = w.kl.load_media_policy() end)
		helpers.assert_eq(loaded, true)
		helpers.assert_eq(lines, {})
	end)

	World.it("when the media store is not open, once there is a key to keep", function(w)
		w.media_store = false
		local waits = "The media key store is not open"
		helpers.assert_eq(said(logged(function() w.type(APP, "a"); w.kl.flush() end), "warn", waits), 0)
		w.kl.record_media_press(APP, 164, "1")
		helpers.assert_eq(said(logged(function() w.kl.flush(); w.kl.flush() end), "warn", waits), 1)
	end)

	World.it("when the keys that end a typing burst are unreadable", function(w)
		local text = "Typing burst keys unreadable"
		helpers.assert_eq(said(logged(function() w.kl.record_physical_key(APP, 30, w.now) end), "error", text), 0)
		with("metrics.engine.wpm.typing_keys", "native_index", function() return nil, "EIO", true end, function()
			helpers.assert_eq(said(logged(function() w.kl.record_physical_key(APP, 30, w.now) end), "error", text), 1)
		end)
	end)
end)

helpers.describe("keystats says why a write or a dashboard request failed", function()
	--- Requests an operation and returns what is logged until it is answered.
	local function request(w, kind, complete)
		return logged(function()
			local answered = false
			w.kl.request_metrics_maintenance(kind, function()
				answered = true
				if complete then complete() end
			end)
			World.await(w, function() return answered end)
			helpers.assert_true(answered, "the request is answered")
		end)
	end

	World.it("when the writer cannot be observed", function(w)
		local text = "SQLite flush observation failed"
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(said(logged(function() w.kl.pump_flush() end), "error", text), 0)
		w.operations[1].pump = function() error("gone") end
		helpers.assert_eq(said(logged(function() w.kl.pump_flush() end), "error", text), 1)
	end)

	World.it("when a purge is done, refused or leaves a file behind", function(w)
		local lines = request(w, "purge")
		helpers.assert_eq(said(lines, "success", "Metrics purge done."), 1)
		helpers.assert_eq(said(lines, "error", "Metrics purge"), 0)
		with("metrics.engine.left_files", "sweep", function() return false end, function()
			lines = request(w, "purge")
			helpers.assert_eq(said(lines, "success", "Metrics purge done."), 0)
			helpers.assert_eq(said(lines, "error", "Metrics purge recorded, but a file"), 1)
			helpers.assert_eq(said(lines, "error", "Metrics purge refused"), 0)
		end)
		w.mode = "refuse"
		lines = request(w, "purge")
		helpers.assert_eq(said(lines, "error", "Metrics purge refused; the store is unchanged."), 1)
		helpers.assert_eq(said(lines, "error", "Metrics purge recorded"), 0)
	end)

	World.it("when the page that asked fails on the answer", function(w)
		local text = "completion callback raised"
		helpers.assert_eq(said(request(w, "purge"), "error", text), 0)
		helpers.assert_eq(said(request(w, "purge", function() error("page closed") end), "error", text), 1)
	end)

	World.it("when an export has nowhere to go", function(w)
		local getenv = os.getenv
		os.getenv = function(name)
			if name == "XDG_DOWNLOAD_DIR" or name == "HOME" then return nil end
			return getenv(name)
		end
		local ok, lines = pcall(request, w, "export")
		os.getenv = getenv
		helpers.assert_true(ok, tostring(lines))
		helpers.assert_eq(said(lines, "error", "Metrics export has no destination"), 1)
	end)
end)

helpers.describe("keystats says what a stop could not save", function()
	local REFUSED = "Final SQLite persistence was refused before acquisition"
	local UNSAVED = "Final session summary publication failed before shutdown."
	local WITHOUT_STORE = { writer = { open_db = function() return false, "sqlite_unavailable" end,
		is_available = function() return false end } }

	World.it("when the writer refuses the last write", function(w)
		w.type(APP, "a")
		w.mode = "refuse"
		helpers.assert_eq(said(logged(function() w.kl.stop() end), "error", REFUSED), 1)
	end)

	World.it("when the writer cannot start at all", function(w)
		w.type(APP, "a")
		w.transport = false
		local lines = logged(function() w.kl.stop() end)
		helpers.assert_eq(said(lines, "error", REFUSED), 0)
		helpers.assert_eq(said(lines, "warn", "SQLite flush transport unavailable"), 1)
	end)

	World.it("when the summary is saved instead of the history", function(w)
		w.type(APP, "a")
		local lines = logged(function() w.kl.stop() end)
		helpers.assert_eq(said(lines, "error", UNSAVED), 0)
		helpers.assert_eq(said(lines, "info", "Session summary saved"), 1)
	end, WITHOUT_STORE)

	for label, case in pairs({
		["read"] = { "read_with_status", function() return nil, "error", "EIO" end, "cannot read the previous summary" },
		["written"] = { "write_if_unchanged", function() return false, "disk full" end, "cannot publish the summary" },
	}) do
		World.it("when the summary cannot be " .. label, function(w)
			w.type(APP, "a")
			with("core.fs.adapters.file_system", case[1], case[2], function()
				local written = 0
				local lines = logged(function()
					if case[1] == "write_if_unchanged" then return w.kl.stop() end
					with("core.fs.adapters.file_system", "write_if_unchanged", function() written = written + 1 end,
						function() w.kl.stop() end)
				end)
				helpers.assert_eq(said(lines, "error", case[3]), 1)
				helpers.assert_eq(said(lines, "error", UNSAVED), 1)
				helpers.assert_eq(written, 0, "an unread summary is not replaced")
			end)
		end, WITHOUT_STORE)
	end

	World.it("when the summary cannot be encoded", function(w)
		w.type("bad\255app", "a")
		local lines = logged(function() w.kl.stop() end)
		helpers.assert_eq(said(lines, "error", "cannot encode session summary"), 1)
		helpers.assert_eq(said(lines, "error", UNSAVED), 1)
	end, WITHOUT_STORE)
end)
