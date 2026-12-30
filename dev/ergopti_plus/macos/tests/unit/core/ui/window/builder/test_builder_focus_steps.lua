--- tests/unit/core/ui/window/builder/test_builder_focus_steps.lua

--- ==============================================================================
--- MODULE: Webview Presentation Steps
--- DESCRIPTION:
--- Presenting a window as the ordered list of native calls, then the same list
--- cut at each call, once because the call raised and once because the window's
--- owner retired during it. A step run after either would raise the app over
--- whatever the user moved to, so what must not happen is asserted as exactly as
--- what must.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local OWNERS = { "core.ui.ui.builder", "core.logger.engine.logger", "core.fs.engine.paths",
	"core.timing.engine.deferred_work", "core.ui.adapters.first_paint", "core.events.timer_scheduler",
	"core.fs.adapters.json_codec", "core.ui.adapters.own_window", "core.i18n.engine.i18n",
	"core.i18n.engine.locale", "hs.spaces" }





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Loads the real builder over a recorded window system.
--- @param callback function Receives the builder and the record. record.on(event)
---        runs at each native call; record.answers[event] replaces its answer.
local function with_focus(callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { events = {}, logs = {}, debugs = {}, deferred = {}, answers = {}, lookups = 0 }
		local function native(event, default)
			record.events[#record.events + 1] = event
			if record.on then record.on(event) end
			local answer = record.answers[event]
			if answer ~= nil then return answer[1] end
			return default
		end
		local logger = Ports.logger({ "debug", "info", "warn", "error" }, function(level, owner, text)
			helpers.assert_eq(owner, "ui_builder")
			local list = level == "debug" and record.debugs or record.logs
			list[#list + 1] = level .. ": " .. text
		end)
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/Shared/" .. path end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(seconds, work, label)
			record.deferred[#record.deferred + 1] = { seconds, work, label }
			return native("schedule", true)
		end }
		for _, name in ipairs({ "core.ui.adapters.first_paint", "core.events.timer_scheduler",
			"core.fs.adapters.json_codec", "core.i18n.engine.i18n", "core.i18n.engine.locale" }) do
			package.loaded[name] = {}
		end
		local window = {}
		for _, method in ipairs({ "unminimize", "raise", "focus" }) do
			window[method] = function(self)
				helpers.assert_true(rawequal(self, window))
				return native(method, self)
			end
		end
		window.moveToScreen = function(self, screen) return native("move to " .. screen, self) end
		record.window, record.view = window, { show = function() return native("show") end }
		package.loaded["core.ui.adapters.own_window"] = { for_webview = function(view)
			helpers.assert_true(rawequal(view, record.view))
			record.lookups = record.lookups + 1
			native("lookup " .. record.lookups)
			return record.window
		end }
		package.loaded["hs.spaces"] = {
			activeSpaceOnScreen = function(screen) return native("space of " .. screen, 7) end,
			moveWindowToSpace = function(moved, space)
				helpers.assert_true(rawequal(moved, window))
				return native("move to space " .. space, true)
			end,
		}
		local previous = _G.hs
		_G.hs = { focus = function(all) return native("focus app " .. tostring(all)) end,
			screen = { mainScreen = function() native("screen"); return "main" end } }
		local ok, err = xpcall(function() callback(require("core.ui.ui.builder"), record) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- The calls that present a window which is already open.
local OPEN = { "lookup 1", "screen", "space of main", "move to space 7", "lookup 2", "screen", "move to main",
	"focus app true", "unminimize", "raise", "focus" }
--- The calls that present a new one.
local NEW = { "lookup 1", "screen", "move to main", "focus app true", "unminimize", "raise", "focus" }

local function first(list, count) return { table.unpack(list, 1, count) } end
local function failure(step) return { "error: WebView focus failed at " .. step .. "; further attempts suppressed." } end
local PRESENTED = { "info: Window presentation requested (attempt 1)." }





-- =============================
-- =============================
-- ======= 2/ Every Step =======
-- =============================
-- =============================

helpers.describe("webview presentation", function()
	helpers.it("moves an open window to the active Space, then raises and focuses it", function()
		for _, lifecycle in ipairs({ false, {}, "owner", { is_current = "yes" }, { is_current = function() return true end } }) do
			with_focus(function(Builder, record)
				helpers.assert_eq(Builder.force_focus(record.view, false, lifecycle or nil), true)
				helpers.assert_eq(record.events, OPEN)
				helpers.assert_eq(record.logs, PRESENTED)
				helpers.assert_eq(record.debugs, { "debug: Forcing window focus and teleporting to active space…",
					"debug: Window teleported via hs.spaces." })
			end)
		end
	end)

	helpers.it("leaves a new window on its Space", function()
		with_focus(function(Builder, record)
			helpers.assert_eq(Builder.force_focus(record.view, true), true)
			helpers.assert_eq(record.events, NEW)
		end)
	end)

	helpers.it("answers nothing without a window", function()
		with_focus(function(Builder, record)
			helpers.assert_eq(select("#", Builder.force_focus(nil, true)), 0)
			helpers.assert_eq({ record.events, record.logs, record.debugs }, { {}, {}, {} })
		end)
	end)

	helpers.it("stops at the call that raises and names it once", function()
		local steps = { "window lookup", "active space lookup", "active space lookup", "space move", "window lookup",
			"screen move", "screen move", "application focus", "window restore", "window raise", "window focus" }
		for index, step in ipairs(steps) do
			with_focus(function(Builder, record)
				record.on = function() if #record.events == index then error("private detail", 0) end end
				helpers.assert_eq(Builder.force_focus(record.view, false), false, OPEN[index])
				helpers.assert_eq(record.events, first(OPEN, index))
				helpers.assert_eq(record.logs, failure(step))
			end)
		end
	end)

	helpers.it("stops at the call during which its owner retired, without a word", function()
		for index = 1, #OPEN do
			for _, answer in ipairs({ false, 1 }) do
				with_focus(function(Builder, record)
					local current = true
					record.on = function() if #record.events == index then current = answer end end
					helpers.assert_eq(Builder.force_focus(record.view, false, { is_current = function() return current end }), false)
					-- The screen is read inside the Space lookup's own step.
					helpers.assert_eq(record.events, first(OPEN, index == 2 and 3 or index))
					helpers.assert_eq(#record.debugs, index <= 4 and 1 or 2, "a move is not claimed for a retired owner")
					helpers.assert_eq(record.logs, {})
				end)
			end
		end
	end)

	helpers.it("does nothing for an owner that already retired, and reports one that raises", function()
		with_focus(function(Builder, record)
			helpers.assert_eq(Builder.force_focus(record.view, false, { is_current = function() return false end }), false)
			helpers.assert_eq({ record.events, record.logs, record.debugs }, { {}, {}, {} })
			local asked = 0
			helpers.assert_eq(Builder.force_focus(record.view, false, { is_current = function()
				asked = asked + 1
				error("private detail", 0)
			end }), false)
			helpers.assert_eq({ record.events, record.logs, asked }, { {}, failure("owner validation"), 1 })
		end)
	end)

	helpers.it("accepts only a restore that says it worked", function()
		for _, answer in ipairs({ { nil }, { false } }) do
			with_focus(function(Builder, record)
				record.answers.unminimize = answer
				helpers.assert_eq(Builder.force_focus(record.view, true), false)
				helpers.assert_eq({ record.events, record.logs }, { first(NEW, 5), failure("window restore") })
			end)
		end
	end)
end)





-- =========================
-- =========================
-- ======= 3/ Spaces =======
-- =========================
-- =========================

helpers.describe("webview presentation across Spaces", function()
	helpers.it("still presents a window whose Space refused it, and says so", function()
		for _, answer in ipairs({ { nil }, { false }, { 1 } }) do
			with_focus(function(Builder, record)
				record.answers["move to space 7"] = answer
				helpers.assert_eq(Builder.force_focus(record.view, false), true)
				helpers.assert_eq(record.events, OPEN)
				helpers.assert_eq(record.logs,
					{ "warn: The Space refused the window; presenting it on its own Space.", PRESENTED[1] })
				helpers.assert_eq(#record.debugs, 1)
			end)
		end
	end)

	helpers.it("fails without an active Space, and skips a Space that is only false", function()
		with_focus(function(Builder, record)
			record.answers["space of main"] = { nil }
			helpers.assert_eq(Builder.force_focus(record.view, false), false)
			helpers.assert_eq({ record.events, record.logs }, { first(OPEN, 3), failure("active space lookup") })
		end)
		with_focus(function(Builder, record)
			record.answers["space of main"] = { false }
			helpers.assert_eq(Builder.force_focus(record.view, false), true)
			helpers.assert_eq({ record.events[3], record.events[4] }, { "space of main", "lookup 2" })
		end)
	end)

	helpers.it("presents without the Spaces extension, and stops if its owner retired while it loaded", function()
		for _, missing in ipairs({ "raises", "false" }) do
			for _, retires in ipairs({ false, true }) do
				with_focus(function(Builder, record)
					local current, preload = true, package.preload["hs.spaces"]
					package.loaded["hs.spaces"] = nil
					package.preload["hs.spaces"] = function()
						current = not retires
						if missing == "raises" then error("no extension", 0) end
						return false
					end
					local ok, answer = pcall(Builder.force_focus, record.view, false, { is_current = function() return current end })
					package.preload["hs.spaces"] = preload
					helpers.assert_eq({ ok, answer }, { true, not retires })
					helpers.assert_eq(record.events, retires and {} or NEW)
				end)
			end
		end
	end)

	helpers.it("looks for no window when its owner retired while the Spaces extension loaded", function()
		with_focus(function(Builder, record)
			local current, spaces, preload = true, package.loaded["hs.spaces"], package.preload["hs.spaces"]
			package.loaded["hs.spaces"] = nil
			package.preload["hs.spaces"] = function() current = false; return spaces end
			local ok, answer = pcall(Builder.force_focus, record.view, false, { is_current = function() return current end })
			package.preload["hs.spaces"] = preload
			helpers.assert_eq({ ok, answer, record.events, record.logs }, { true, false, {}, {} })
		end)
	end)

	helpers.it("leaves a window it cannot find yet to the retries", function()
		with_focus(function(Builder, record)
			local window = record.window
			record.window = nil
			helpers.assert_eq(Builder.force_focus(record.view, false), true)
			helpers.assert_eq(record.events, { "lookup 1", "lookup 2", "schedule" })
			record.window = window
			helpers.assert_eq(record.deferred[1][2](), true)
			helpers.assert_eq(record.logs, { "info: Window presentation requested (attempt 2)." })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 4/ Retries =======
-- ==========================
-- ==========================

--- Runs every retry the presentation schedules, and returns the last answer.
local function run_retries(record)
	local index, answer = 1, nil
	while record.deferred[index] do
		answer = record.deferred[index][2]()
		index = index + 1
		assert(index < 100, "the retries never end")
	end
	return answer
end

helpers.describe("webview presentation retries", function()
	helpers.it("looks for the window twenty times, a twentieth of a second apart, then shows it", function()
		for _, unusable in ipairs({ false, { focus = true } }) do
			with_focus(function(Builder, record)
				record.window = unusable or nil
				helpers.assert_eq(Builder.force_focus(record.view, true), true)
				helpers.assert_eq(run_retries(record), true)
				helpers.assert_eq({ #record.deferred, record.lookups }, { 20, 21 })
				for _, retry in ipairs(record.deferred) do
					helpers.assert_eq({ retry[1], retry[3] }, { 0.05, "webview focus retry" })
				end
				local count = #record.events
				helpers.assert_eq({ record.events[count - 2], record.events[count - 1], record.events[count] },
					{ "lookup 21", "focus app true", "show" })
				helpers.assert_eq(record.logs,
					{ "warn: Window presentation requested via show fallback after 20 attempts." })
			end)
		end
	end)

	helpers.it("stops the last resort at the call that raises or during which its owner retired", function()
		for event, step in pairs({ ["focus app true"] = "fallback application focus", show = "fallback window focus" }) do
			for _, retires in ipairs({ false, true }) do
				with_focus(function(Builder, record)
					local current = true
					record.window = nil
					record.on = function(name)
						if name ~= event then return end
						if retires then current = false else error("private detail", 0) end
					end
					Builder.force_focus(record.view, true, { is_current = function() return current end })
					helpers.assert_eq(run_retries(record), false)
					helpers.assert_eq(record.events[#record.events], event)
					helpers.assert_eq(record.logs, retires and {} or failure(step))
					local count = #record.events
					helpers.assert_eq(record.deferred[1][2](), false, "a late retry does nothing more")
					helpers.assert_eq({ #record.events, #record.logs }, { count, retires and 0 or 1 })
				end)
			end
		end
	end)
end)

helpers.describe("webview presentation retry scheduling", function()
	helpers.it("uses the owner's scheduler, and fails when no retry is accepted", function()
		for _, own in ipairs({ true, false }) do
			for _, case in ipairs({ { true, true }, { false, false }, { 1, false }, { "raise", false } }) do
				with_focus(function(Builder, record)
					record.window = nil
					local scheduled
					record.answers.schedule = { case[1] }
					if case[1] == "raise" then
						record.on = function(event) if event == "schedule" then error("private detail", 0) end end
					end
					local answer = Builder.force_focus(record.view, true, own and { schedule_after = function(...)
						scheduled = table.pack(...)
						if case[1] == "raise" then error("private detail", 0) end
						return case[1]
					end } or { schedule_after = "later" })
					helpers.assert_eq(answer, case[2])
					helpers.assert_eq(record.logs, case[2] and {} or failure("retry scheduling"))
					helpers.assert_eq(#record.deferred, own and 0 or 1)
					if own then
						helpers.assert_eq({ scheduled.n, scheduled[1], scheduled[3] }, { 3, 0.05, "webview focus retry" })
					end
				end)
			end
		end
	end)

	helpers.it("schedules nothing for an owner that retired since the window was looked for", function()
		with_focus(function(Builder, record)
			record.window = nil
			local asked = 0
			-- Asked at the start, before and after the lookup, then before scheduling.
			local answer = Builder.force_focus(record.view, true, { is_current = function() asked = asked + 1; return asked < 4 end })
			helpers.assert_eq({ answer, record.events, record.logs }, { false, { "lookup 1" }, {} })
		end)
	end)

	helpers.it("answers false, without an error, when its owner retired while a retry was scheduled", function()
		with_focus(function(Builder, record)
			local current = true
			record.window = nil
			record.answers.schedule = { false }
			record.on = function(event) if event == "schedule" then current = false end end
			helpers.assert_eq(Builder.force_focus(record.view, true, { is_current = function() return current end }), false)
			helpers.assert_eq(record.logs, {})
			helpers.assert_eq(record.deferred[1][2](), false)
			helpers.assert_eq(record.events, { "lookup 1", "schedule" })
		end)
	end)
end)

return true
