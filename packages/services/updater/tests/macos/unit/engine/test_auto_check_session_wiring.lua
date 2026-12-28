--- tests/unit/updater/engine/test_auto_check_session_wiring.lua

--- ==============================================================================
--- MODULE: Automatic Check Session Wiring (macOS)
--- DESCRIPTION:
--- The menu session's owner over the production ports: its transports, wake
--- watcher, stop, refused start and the new-release notification.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local MODULES = { "updater.engine.auto_check", "core.events.timer_scheduler", "core.fs.adapters.storage",
	"core.events.wake_watcher", "core.network.adapters.managed_http_worker", "core.ui.engine.notifications",
	"core.i18n.engine.i18n", "updater.adapters.update_launcher" }

local NO_START = "the automatic update checks could not start"

--- Installs the production ports' doubles.
local function install(world)
	local loaded = package.loaded
	loaded["core.events.timer_scheduler"] = {
		after = function(_, fn) return { fn = fn }, world.timer_committed ~= false end,
		cancel = function() return world.timer_cancel ~= false end,
	}
	local values = {}
	loaded["core.fs.adapters.storage"] = {
		get = function(key, default)
			if values[key] == nil then return default end
			return values[key]
		end,
		read_exact = function(key)
			if world.read_raises then error("broken storage") end
			return true, values[key]
		end,
		set = function(key, value)
			if world.write_raises then error("disk gone") end
			values[key] = value
			return true
		end,
	}
	loaded["core.events.wake_watcher"] = { new = function(on_wake)
		world.on_wake = on_wake
		return {
			start = function()
				if world.watcher_start == "raise" then error("no watcher") end
				return world.watcher_start ~= false
			end,
			stop = function()
				world.watcher_stops = world.watcher_stops + 1
				if world.watcher_stop == "raise" then error("stuck") end
				return world.watcher_stop ~= false
			end,
		}
	end }
	loaded["core.network.adapters.managed_http_worker"] = { new = function(options)
		world.workers[#world.workers + 1] = options
		return { get = function() return true end }
	end }
	loaded["core.ui.engine.notifications"] = { notify = function(title, body, kind, on_click)
		world.notified = { title = title, body = body, kind = kind, on_click = on_click }
		if world.refuse_notice then return false, "do not disturb" end
		return true
	end }
	loaded["core.i18n.engine.i18n"] = { get = function(key)
		if key == "updater.tray_new_version_body" then return world.body end
		return key
	end }
	loaded["updater.adapters.update_launcher"] = { request_check = function(channel)
		world.requested = channel
	end }
end

--- Runs a case over the doubles; world.start() starts one menu session.
local function with_session(case)
	Log.with_recorded_log(MODULES, function(lines)
		local world = { workers = {}, watcher_stops = 0, body = "Version {1} is out.", state = {} }
		install(world)
		world.AutoCheck = require("updater.engine.auto_check")
		function world.start()
			return world.AutoCheck.start_session({ state = world.state, save = function() return true end,
				channel = function() return "dev" end, is_paused = function() return false end,
				on_available = function() return true end, on_checked = function() end })
		end
		case(world, lines)
	end)
end

helpers.describe("automatic check: the menu session", function()
	helpers.it("gives each check kind its own worker with the shared timeout and contract", function()
		with_session(function(world, lines)
			local owner = world.start()
			local timeout = world.AutoCheck.load_config().timeout_sec
			helpers.assert_eq(#world.workers, 2)
			for _, options in ipairs(world.workers) do
				helpers.assert_eq(options.timeout_sec, timeout)
				helpers.assert_eq(type(options.classify({ backend = "curl" }).cause), "string")
			end
			helpers.assert_eq(type(owner.check_now), "function")
			helpers.assert_eq(world.watcher_stops, 0)
			helpers.assert_eq(Log.texts(lines, "error"), {})
		end)
	end)

	helpers.it("stops the watcher and the schedule, and says whether both did", function()
		for _, case in ipairs({ { expect = true }, { watcher_stop = false, expect = false },
			{ watcher_stop = "raise", expect = false }, { timer_cancel = false, expect = false } }) do
			with_session(function(world)
				local owner = world.start()
				world.watcher_stop, world.timer_cancel = case.watcher_stop, case.timer_cancel
				helpers.assert_eq(owner.stop(), case.expect)
				helpers.assert_eq(world.watcher_stops, 1)
			end)
		end
	end)

	for _, start in ipairs({ false, "raise" }) do
		helpers.it("runs without a wake watcher that did not start (" .. tostring(start) .. ")", function()
			with_session(function(world, lines)
				world.watcher_start = start
				helpers.assert_true(world.start() ~= nil)
				helpers.assert_eq(Log.texts(lines, "error"),
					{ "The wake watcher did not start; a wake is caught at the next bounded re-evaluation." })
			end)
		end)
	end

	for label, fault in pairs({ refused = { timer_committed = false }, raised = { read_raises = false,
		write_raises = true } }) do
		helpers.it("raises and cleans up when the schedule cannot start (" .. label .. ")", function()
			with_session(function(world)
				for key, value in pairs(fault) do world[key] = value end
				local ok, err = pcall(world.start)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, NO_START)
				helpers.assert_eq(world.watcher_stops, 1)
				world.timer_committed, world.write_raises = nil, nil
				world.start()
				helpers.assert_eq(world.watcher_stops, 1, "a cleaned session is not stopped again")
			end)
		end)
	end

	helpers.it("keeps a session it could not clean until a later start stops it", function()
		with_session(function(world)
			world.timer_committed, world.timer_cancel = false, false
			helpers.assert_eq(select(2, pcall(world.start)), NO_START)
			local ok, err = pcall(world.start)
			helpers.assert_eq({ ok, err }, { false, "the previous update session still needs cleanup" })
			world.watcher_stop = "raise"
			helpers.assert_eq(select(2, pcall(world.start)), "the previous update session still needs cleanup")
			world.watcher_stop, world.timer_cancel, world.timer_committed = nil, nil, nil
			helpers.assert_true(world.start() ~= nil)
			local stops = world.watcher_stops
			world.start()
			helpers.assert_eq(world.watcher_stops, stops)
		end)
	end)
end)

helpers.describe("automatic check: the new-release notification", function()
	helpers.it("names the tag where the translation puts it and asks Sparkle on click", function()
		for _, case in ipairs({
			{ body = "Version {1} is out.", tag = "v2%1", expected = "Version v2%1 is out." },
			{ body = "{1}: new", tag = "v2", expected = "v2: new" },
			{ body = "New version:", tag = "v2", expected = "New version: v2" },
		}) do
			with_session(function(world)
				world.body = case.body
				helpers.assert_eq(world.AutoCheck.announce({ tag = case.tag, channel = "main" }), true)
				helpers.assert_eq(world.notified.body, case.expected)
				helpers.assert_eq(world.notified.title, "updater.tray_new_version_label")
				helpers.assert_eq(world.notified.kind, "info")
				helpers.assert_nil(world.requested)
				world.notified.on_click()
				helpers.assert_eq(world.requested, "main")
			end)
		end
	end)

	helpers.it("logs a refused notification", function()
		with_session(function(world, lines)
			world.refuse_notice = true
			helpers.assert_eq(world.AutoCheck.announce({ tag = "v2", channel = "main" }), false)
			helpers.assert_eq(Log.texts(lines, "error"),
				{ "The new-release notification was refused: do not disturb." })
		end)
	end)
end)
