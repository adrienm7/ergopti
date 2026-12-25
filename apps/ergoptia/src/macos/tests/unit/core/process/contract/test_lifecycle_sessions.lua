--- tests/unit/core/process/contract/test_lifecycle_sessions.lua

--- ==============================================================================
--- MODULE: Process Lifecycle Sessions
--- DESCRIPTION:
--- Which events reach the subscribers, which native handle is stopped after each
--- refusal, and the exact lines a start and a stop write.
---
--- WHY:
--- The metrics and the per-application settings follow these events. A watcher
--- lost while it runs counts every launch twice until the app is restarted, and
--- one that is never told dead keeps the settings of the previous application.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local ADAPTER = "core.process.adapters.lifecycle"
local PREFIX = " " .. ADAPTER .. ": "
local STARTING, STARTED = "start" .. PREFIX .. "Starting process lifecycle watchers…",
	"success" .. PREFIX .. "Process lifecycle watchers started."
local STOPPING, STOPPED = "start" .. PREFIX .. "Stopping process lifecycle watchers…",
	"success" .. PREFIX .. "Process lifecycle watchers stopped."

local function boom() error("boom", 0) end

--- Runs a body over the real adapter: f.calls lists the native calls, f.on[name]
--- answers one in its place, f.app and f.focus deliver an event to the newest one.
local function with_adapter(body)
	helpers.with_stub_scope({ ADAPTER, TaskLog.MODULE }, function()
		local f = { take = TaskLog.install(), calls = {}, on = {} }
		local function call(name, default)
			return function(...)
				f.calls[#f.calls + 1] = name
				if f.on[name] then return f.on[name](...) end
				return default(...)
			end
		end
		local function itself(self) return self end
		_G.hs = {
			application = { watcher = { launched = "up", terminated = "down", activated = "front",
				new = call("app new", function(callback)
					f.app = callback
					return { start = call("app start", itself), stop = call("app stop", itself) }
				end) } },
			window = { focusedWindow = function() return f.window end, filter = { windowFocused = "focused",
				new = call("win new", function()
					return { unsubscribeAll = call("win stop", itself), subscribe = call("win start", function(self, event, callback)
						assert(event == "focused", "another event")
						f.focus = callback
						return self
					end) }
				end) } },
		}
		function f.took()
			local calls = f.calls
			f.calls = {}
			return calls
		end
		body(require(ADAPTER), f)
	end)
end

--- A window whose reads answer these values, or raise.
local function window_of(title, name)
	return { title = function() return title end, application = function() return { name = function() return name end } end }
end

helpers.describe("process lifecycle: the events", function()
	helpers.it("reach the subscribers of their kind, in order, past one that raises", function()
		with_adapter(function(adapter, f)
			local heard, object = {}, {}
			local function hear(kind) return function(...) heard[#heard + 1] = { kind, ... } end end
			for _, kind in ipairs({ "onAppLaunch", "onAppQuit", "onAppActivate", "onFocusChange" }) do
				adapter[kind](boom)
				adapter[kind](hear(kind))
			end
			helpers.assert_eq(adapter.start(), true)
			f.take()
			for _, event in ipairs({ "up", "down", "front", "other" }) do f.app("Editor", event, object) end
			f.focus(window_of("Page", "Browser"))
			helpers.assert_eq(heard, { { "onAppLaunch", "Editor" }, { "onAppQuit", "Editor" },
				{ "onAppActivate", "Editor", object }, { "onFocusChange", "Browser", "Page" } })
			helpers.assert_eq(f.take(), { "error" .. PREFIX .. "Application launch subscriber raised: boom",
				"error" .. PREFIX .. "Application quit subscriber raised: boom",
				"error" .. PREFIX .. "Application activation subscriber raised: boom",
				"error" .. PREFIX .. "Window focus subscriber raised: boom" })
		end)
	end)

	helpers.it("stop with the session, even between two subscribers, and stay out of the next one", function()
		with_adapter(function(adapter, f)
			local heard = 0
			adapter.onAppLaunch(function() adapter.stop() end)
			adapter.onAppLaunch(function() heard = heard + 1 end)
			adapter.onFocusChange(function() heard = heard + 1 end)
			adapter.start()
			local first_app, first_focus = f.app, f.focus
			first_app("Editor", "up")
			first_focus(window_of("Page", "Browser"))
			helpers.assert_eq(heard, 0)
			adapter.start()
			first_focus(window_of("Page", "Browser"))
			helpers.assert_eq(heard, 0)
			f.focus(window_of("Page", "Browser"))
			helpers.assert_eq(heard, 1)
		end)
	end)

	helpers.it("are not read from a window once the session ended", function()
		with_adapter(function(adapter, f)
			local reads = 0
			adapter.onFocusChange(function() end)
			adapter.start()
			adapter.stop()
			f.focus({ title = function() reads = reads + 1 end, application = function() reads = reads + 1 end })
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("refuse a subscriber that is no function, by the name of its list", function()
		with_adapter(function(adapter, f)
			for _, kind in ipairs({ "onFocusChange", "onAppLaunch", "onAppQuit", "onAppActivate" }) do
				adapter[kind]("text")
				helpers.assert_eq(f.take(), { "warn" .. PREFIX .. kind .. "(): argument is not a function — ignored." })
			end
		end)
	end)
end)

helpers.describe("process lifecycle: the focused window", function()
	helpers.it("is named by what can be read of it", function()
		with_adapter(function(adapter, f)
			for _, case in ipairs({
				{ window_of("Page", "Browser"), "Browser", "Page" }, { nil, "", "" }, { window_of(5, 5), "", "" },
				{ { title = boom, application = boom }, "", "" }, { { title = function() return "Page" end, application = function() end }, "", "Page" },
			}) do
				f.window = case[1]
				helpers.assert_eq(adapter.getForegroundApp(), { appId = case[2], windowTitle = case[3] })
			end
			helpers.assert_eq(f.take(), {})
			_G.hs.window.focusedWindow = boom
			helpers.assert_eq(adapter.getForegroundApp(), { appId = "", windowTitle = "" })
			helpers.assert_eq(f.take(), { "error" .. PREFIX .. "getForegroundApp(): unexpected error — boom" })
		end)
	end)
end)

helpers.describe("process lifecycle: a start", function()
	helpers.it("builds what the subscribers need, once", function()
		with_adapter(function(adapter, f)
			helpers.assert_eq(adapter.start(), true)
			helpers.assert_eq({ f.took(), f.take() }, { { "app new", "app start" }, { STARTING, STARTED } })
			helpers.assert_eq(adapter.start(), true)
			helpers.assert_eq({ f.took(), f.take() }, { {}, {} })
			adapter.onFocusChange(function() end)
			helpers.assert_eq(adapter.start(), true)
			helpers.assert_eq(f.took(), { "win new", "win start" })
			helpers.assert_eq({ adapter.start(), f.took() }, { true, {} })
		end)
	end)

	helpers.it("gives back what it built when a step fails, and says which", function()
		for _, case in ipairs({
			{ "app new", boom, "Application watcher creation failed: boom", {} },
			{ "app new", function() end, "Application watcher creation failed: nil.", {} },
			{ "app start", boom, "Application watcher start failed: boom", { "app stop" } },
			{ "app start", function() return true end, "Application watcher start failed: true.", { "app stop" } },
			{ "win new", boom, "Window filter creation failed: boom", { "app stop" } },
			{ "win new", function() end, "Window filter creation failed: nil.", { "app stop" } },
			{ "win start", boom, "Window filter subscription failed: boom", { "win stop", "app stop" } },
			{ "win start", function() return true end, "Window filter subscription failed: true.", { "win stop", "app stop" } },
		}) do
			with_adapter(function(adapter, f)
				adapter.onFocusChange(function() end)
				f.on[case[1]] = case[2]
				helpers.assert_eq(adapter.start(), false, case[3])
				helpers.assert_eq(f.take(), { STARTING, "error" .. PREFIX .. case[3] })
				local calls, stops = f.took(), {}
				for _, name in ipairs(calls) do if name:find("stop") then stops[#stops + 1] = name end end
				helpers.assert_eq(stops, case[4], case[3])
				helpers.assert_eq({ adapter.stop(), f.took() }, { true, {} })
			end)
		end
	end)

	helpers.it("keeps the application watcher that already ran when the window filter fails", function()
		with_adapter(function(adapter, f)
			adapter.start()
			adapter.onFocusChange(function() end)
			f.took()
			f.on["win start"] = boom
			helpers.assert_eq({ adapter.start(), f.took() }, { false, { "win new", "win start", "win stop" } })
			f.on = {}
			helpers.assert_eq({ adapter.start(), f.took() }, { true, { "win new", "win start" } })
		end)
	end)
end)

helpers.describe("process lifecycle: a stop", function()
	helpers.it("does nothing before a start, and releases both watchers after it", function()
		with_adapter(function(adapter, f)
			helpers.assert_eq({ adapter.stop(), f.take() }, { true, {} })
			adapter.onFocusChange(function() end)
			adapter.start()
			f.took(); f.take()
			helpers.assert_eq({ adapter.stop(), f.took(), f.take() }, { true, { "app stop", "win stop" }, { STOPPING, STOPPED } })
			helpers.assert_eq({ adapter.stop(), f.took() }, { true, {} })
		end)
	end)

	helpers.it("retries the exact watcher that refused, before anything new is built", function()
		for _, case in ipairs({
			{ "app stop", "Application watcher", "application-watcher", "win stop" },
			{ "win stop", "Window filter", "window-filter", "app stop" },
		}) do
			for _, refusal in ipairs({ boom, function() return true end }) do
				with_adapter(function(adapter, f)
					adapter.onFocusChange(function() end)
					adapter.start()
					f.took(); f.take()
					f.on[case[1]] = refusal
					helpers.assert_eq({ adapter.stop(), f.took() }, { false, { "app stop", "win stop" } })
					local lines = f.take()
					helpers.assert_contains(lines[2], "error" .. PREFIX .. case[2] .. " stop failed; retaining the exact handle for retry: ")
					helpers.assert_eq({ #lines, lines[3] }, { 3, "error" .. PREFIX .. "stop(): native watcher cleanup remains pending." })
					helpers.assert_eq({ adapter.start(), f.took() }, { false, { case[1] } })
					helpers.assert_eq(f.take()[3], "error" .. PREFIX .. "start(): prior " .. case[3] .. " cleanup is still pending.")
					f.on = {}
					helpers.assert_eq(adapter.start(), true)
					helpers.assert_eq(f.took(), { case[1], "app new", "app start", "win new", "win start" })
				end)
			end
		end
	end)
end)

return true
