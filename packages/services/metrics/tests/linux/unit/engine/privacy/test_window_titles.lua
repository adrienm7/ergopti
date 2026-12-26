--- tests/unit/metrics/engine/privacy/test_window_titles.lua

--- ==============================================================================
--- MODULE: Which Window The Work Happened In
--- DESCRIPTION:
--- The per-application-day window-title counters, and the filters that decide
--- whether a title is recorded at all.
---
--- WHAT WAS MISSING:
--- The focus-change callback received the window title and discarded it. The
--- apps dashboard groups a day by window — the difference between "four hours in
--- the editor" and "four hours across three files" — and this driver had nothing
--- to group by, so agg_app_day_titles was one more table empty by construction.
---
--- WHY THE GATE MATTERS MORE HERE THAN FOR KEYSTROKES:
--- A title is often MORE revealing than the text typed under it: a browser tab
--- names the page. So it passes exactly the filters a keystroke does — a private
--- window, a secure field, a disabled application, metrics switched off — and a
--- weaker gate would leak past every filter the user set on the text itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.metrics.preferences_fixture").it

local Fakes = helpers.load_module("tests.fakes")

--- Runs a body against a fresh keystats over the shared writer double.
--- @param body function Receives the keystats.
--- @return table The double.
local function with_writer(body)
	local writer_name = "metrics.engine.journal.sqlite_writer"
	local logger_name = "metrics.engine.keystats"
	local previous_writer = package.loaded[writer_name]
	local previous_logger = package.loaded[logger_name]

	local writer = Fakes.sqlite_writer()
	package.loaded[writer_name] = writer
	package.loaded[logger_name] = nil

	local ok, err = pcall(function()
		local keystats = require(logger_name)
		keystats.init({ sqlite_path = "/tmp/ergopti_titles_probe.sqlite" })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		body(keystats)
	end)

	package.loaded[writer_name] = previous_writer
	package.loaded[logger_name] = previous_logger
	helpers.assert_true(ok, "the flush must complete: " .. tostring(err))
	return writer
end

--- Every title row the writer was handed.
--- @param writer table
--- @return table title → { c, ms }
local function written_titles(writer)
	local out = {}
	for _, entry in ipairs(writer.titles) do
		local row = entry.row
		local prior = out[row.title] or { c = 0, ms = 0 }
		out[row.title] = { c = prior.c + (row.c or 0), ms = prior.ms + (row.ms or 0) }
	end
	return out
end




-- =================================================================
-- =================================================================
-- ======= 1/ The counters =========================================
-- =================================================================
-- =================================================================

helpers.describe("window titles: what is counted", function()
	it("attributes typing to the admitted window already foreground at startup", function()
		local writer = with_writer(function(keystats)
			local source_file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
			local source = assert(source_file:read("*a")); assert(source_file:close())
			local helper_start = assert(source:find("\tlocal function publish_admitted_focus()", 1, true))
			local helper_end = assert(source:find("\n\tlocal function refresh_admitted_focus", helper_start, true))
			local first = assert(source:find("\t\tlocal foreground = process_lifecycle.getForegroundApp()", 1, true))
			local last = assert(source:find("\n\t\tprocess_lifecycle.start()", first, true))
			local code = source:sub(helper_start, helper_end - 1) .. "\nreturn function()\n"
				.. source:sub(first, last + #"\n\t\tprocess_lifecycle.start()" - 1) .. "\nend"
			local env = setmetatable({
				process_lifecycle = { getForegroundApp = function() return { appId = "code", windowTitle = "Startup document" } end,
					start = function() return true end },
				privacy_owners = { startup_checkpoint = function() return true end },
				_polled_window = {},
				secure_focus_guard = { prime = function() return true end, blocks_text = function() return false end,
					current_context = function() return { app_id = "code", title = "Startup document" } end },
				Monotonic = { now_ms = function() return 1000 end },
				keystats = keystats,
			}, { __index = _G })
			local chunk
			if loadstring then chunk = assert(loadstring(code)); setfenv(chunk, env)
			else chunk = assert(load(code, "daemon startup focus", "t", env)) end
			chunk()()
			keystats.on_keydown("a", 1100, "code")
			keystats.flush()
		end)
		helpers.assert_eq(written_titles(writer)["Startup document"].c, 1)
	end)

	--- Runs Main's own focus callback over controlled dependencies.
	--- @param dependencies table The names the callback reads.
	local function run_focus_callback(dependencies)
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local source = assert(file:read("*a")); assert(file:close())
		local first = assert(source:find("\t\tprocess_lifecycle.onFocusChange(function(appName, windowTitle, moved)", 1, true))
		local last = assert(source:find("\n\t\tend)", first, true))
		local code = "return function()\n" .. source:sub(first, last + #"\n\t\tend)" - 1) .. "\nend"
		local env = setmetatable(dependencies, { __index = _G })
		local chunk
		if loadstring then chunk = assert(loadstring(code)); setfenv(chunk, env)
		else chunk = assert(load(code, "daemon focus callback", "t", env)) end
		chunk()()
	end

	-- An editor renames its window at the first key: the preview and the
	-- prediction offered for that key left the screen with the old title.
	it("a new title of an admitted field keeps what is offered for its text (focus-retitle)", function()
		for _, case in ipairs({ { moved = false, hidden = 0 }, { moved = true, hidden = 2 } }) do
			with_writer(function(keystats)
				local hidden = 0
				local function hide() hidden = hidden + 1 end
				run_focus_callback({
					process_lifecycle = { onFocusChange = function(callback) callback("code", "*notes", case.moved) end },
					wrap_on_type = { end_selection_window = function() end },
					engine = { reset = function() end }, keystats = keystats,
					tooltip_preview = { hide = hide }, llm_overlay = { hide = hide },
					_polled_window = {}, _navigation = { last = false },
					secure_focus_guard = { prime = function() return false end,
						window_changed = function() end, text_automation = function() return true end },
					Monotonic = { now_ms = function() return 1000 end },
				})
				helpers.assert_eq(hidden, case.hidden, case.moved and "another window hides both" or "a retitle hides neither")
			end)
		end
	end)

	it("does not persist a tentative title when secure-field admission is denied", function()
		local writer = with_writer(function(keystats)
			run_focus_callback({
				process_lifecycle = { onFocusChange = function(callback) callback("code", "Protected field title") end },
				wrap_on_type = { end_selection_window = function() end },
				engine = { reset = function() end }, keystats = keystats,
				_polled_window = {}, _navigation = { last = false },
				secure_focus_guard = { prime = function() keystats.set_secure_field(true); return false end,
					-- Denied, as the field is: a title-only change keeps the word
					-- only for an admitted field.
					window_changed = function() end, text_automation = function() return false end },
				Monotonic = { now_ms = function() return 1000 end },
			})
			keystats.set_secure_field(false)
			keystats.flush()
		end)
		helpers.assert_nil(written_titles(writer)["Protected field title"])
	end)

	it("counts a keystroke against the window it was typed into", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "main.lua — projet", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.on_keydown("b", 1200, "code")
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_not_nil(titles["main.lua — projet"],
			"this table was empty by construction: the title arrived at the daemon "
				.. "and was discarded, so the apps panel had nothing to group by")
		helpers.assert_eq(titles["main.lua — projet"].c, 2)
	end)

	it("keeps two windows of one application apart", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "premier.lua", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.set_window_title("code", "second.lua", 1200)
			keystats.on_keydown("b", 1300, "code")
			keystats.on_keydown("c", 1400, "code")
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_eq(titles["premier.lua"].c, 1)
		helpers.assert_eq(titles["second.lua"].c, 2,
			"grouping by application alone is the number that already existed; the "
				.. "whole point of this table is the finer one")
	end)

	it("credits the time spent under a title when it changes", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "premier.lua", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.set_window_title("code", "second.lua", 6000)
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_true(titles["premier.lua"].ms >= 5000,
			"the interval is closed when the NEXT title arrives, because the time "
				.. "already spent under it was earned before the switch")
	end)

	it("writes only the increment on a second flush", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "main.lua", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.flush()
			keystats.on_keydown("b", 1200, "code")
			keystats.flush()
		end)

		helpers.assert_eq(written_titles(writer)["main.lua"].c, 2,
			"the rows add on conflict, so flushing the cumulative total again would "
				.. "count every earlier keystroke once more per flush — and the daemon "
				.. "flushes every few seconds")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 2/ And when it must not be recorded =====================
-- =================================================================
-- =================================================================

helpers.describe("window titles: the gate", function()

	it("records nothing while metrics are switched off", function()
		local writer = with_writer(function(keystats)
			keystats.set_enabled(false)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "quelque chose de privé", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.flush()
			keystats.set_enabled(true)
		end)

		helpers.assert_eq(#writer.titles, 0,
			"a title is often more revealing than the text typed under it — a "
				.. "browser tab names the page — so it must pass exactly the filters a "
				.. "keystroke passes, not a weaker one")
	end)

	it("ignores an empty title rather than storing a blank row", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.flush()
		end)
		helpers.assert_eq(#writer.titles, 0,
			"a window with no title is a window the panel cannot name, and a blank "
				.. "row would collect every such window under one heading")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 3/ The title belongs to an application ==================
-- =================================================================
-- =================================================================

helpers.describe("window titles: the owner of the interval (title-owner)", function()

	it("title-owner: a cross-app title change credits the owning application", function()
		-- Regression: the interval closed against the INCOMING application,
		-- whose titles table has no such row, so the time vanished — and every
		-- later keystroke missed its count the same way.
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "Doc", 1000)
			keystats.on_app_focus("shell", 2000)
			keystats.set_window_title("shell", "Terminal", 2000)
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_not_nil(titles["Doc"],
			"the Doc interval must be credited to code when focus moves to shell")
		helpers.assert_true(titles["Doc"].ms >= 1000,
			"the full interval earned under Doc must survive the switch")
	end)

	it("title-owner: the daemon title-then-focus order keeps attribution", function()
		-- The daemon sends set_window_title and on_app_focus together, title
		-- first. Closing the title on every focus change would orphan the
		-- window it just named and unattributed the keystrokes after it.
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "Doc", 1000)
			keystats.on_keydown("a", 1100, "code")
			keystats.set_window_title("shell", "Terminal", 2000)
			keystats.on_app_focus("shell", 2000)
			keystats.on_keydown("b", 2100, "shell")
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_eq(titles["Doc"].c, 1,
			"keystrokes before the switch stay with the old window")
		helpers.assert_eq(titles["Terminal"].c, 1,
			"keystrokes after the title-then-focus pair belong to the new window, "
				.. "not to no window at all")
	end)

	it("title-owner: a switch with no new title still credits the owner at switch time", function()
		local writer = with_writer(function(keystats)
			keystats.on_app_focus("code", 1000)
			keystats.set_window_title("code", "Doc", 1000)
			keystats.on_app_focus("shell", 2000)
			keystats.flush()
		end)

		local titles = written_titles(writer)
		helpers.assert_not_nil(titles["Doc"],
			"the Doc interval must close at the switch even when no new title follows")
		helpers.assert_true(titles["Doc"].ms >= 1000,
			"and it must be credited to code, the application that owned it")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 4/ Privacy Changes End Open Intervals ====================
-- =================================================================
-- =================================================================

helpers.describe("window titles: privacy changes without a window change", function()
	local policies = {
		{ name = "disabled", close = function(k) k.set_enabled(false) end, open = function(k) k.set_enabled(true) end },
		-- The driver's own pause (EDD-1, paused-records-no-keys).
		{ name = "driver-paused", close = function(k) k.set_script_paused(true) end, open = function(k) k.set_script_paused(false) end },
		{ name = "suppressed", close = function(k) k.suppress() end, open = function(k) k.unsuppress() end },
		{ name = "private", close = function(k) k.set_private_window(true) end, open = function(k) k.set_private_window(false) end },
		{ name = "secure", close = function(k) k.set_secure_field(true) end, open = function(k) k.set_secure_field(false) end },
		{ name = "excluded", close = function(k) k.set_disabled_apps({ "code" }) end, open = function(k) k.set_disabled_apps({}) end },
	}
	for _, policy in ipairs(policies) do
		it("privacy-open-interval: " .. policy.name .. " cannot backfill a stationary window", function()
			local clock = require("core.logger.engine.monotonic")
			local previous_now, now = clock.now_ms, 1000
			clock.now_ms = function() return now end
			local ok, err = pcall(function()
				local writer = with_writer(function(keystats)
					keystats.on_app_focus("code", now)
					keystats.set_window_title("code", "Doc", now)
					now = 2000
					policy.close(keystats)
					now = 5000
					helpers.assert_eq(keystats.get_app_stats().code.focus_time_ms, 0,
						"a closed privacy gate must retire the open focus interval before any new focus callback")
					helpers.assert_true(keystats.flush())
					now = 6000
					policy.open(keystats)
					keystats.set_window_title("code", "Doc", now)
					keystats.on_app_focus("code", now)
					now = 7000
					keystats.set_window_title("code", "Other", now)
					keystats.on_app_focus("shell", now)
					helpers.assert_eq(keystats.get_app_stats().code.focus_time_ms, 1000,
						"only the newly admitted interval may count after collection resumes")
					helpers.assert_true(keystats.flush())
				end)
				helpers.assert_eq(written_titles(writer).Doc.ms, 1000,
					"title duration cannot include the interval that crossed a privacy closure")
				helpers.assert_eq(#writer.window_switches, 1)
				helpers.assert_eq(writer.window_switches[1].row.duration_ms, 1000,
					"a reopened identical title starts a new window-switch interval")
				local focused = 0
				for _, row in ipairs(writer.app_days) do
					if row.app == "code" then focused = focused + (row.fields.app_time_ms or 0) end
				end
				helpers.assert_eq(focused, 1000, "the persisted app-day must exclude forbidden focus time too")
			end)
			clock.now_ms = previous_now
			if not ok then error(err, 0) end
		end)
	end
end)
