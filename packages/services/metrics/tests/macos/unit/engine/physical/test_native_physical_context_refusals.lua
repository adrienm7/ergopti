--- tests/unit/metrics/engine/physical/test_native_physical_context_refusals.lua

--- The context owner decides what a physical-input proof may log: any doubt
--- about the focused window must stop the run, and each privacy filter applies.
local helpers = require("tests.helpers")

local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/hs274/target/hs274-context.lua")

local function window_double(state)
	local app = { name = function() return state.app_name end, pid = function() return state.app_pid end,
		bundleID = function() return state.bundle end, path = function() return "/Observed.app" end }
	-- A native window object keeps the id it was created with.
	local function win()
		local id = state.window_id
		return { application = function()
			return { pid = function() return state.window_pid end }
		end, title = function() return state.title end, id = function() return id end }
	end
	return app, win
end

local function element(values)
	return { attributeValue = function(_, name) return values[name] end }
end

local function native_double(state, app, win)
	local ax_app = element({ AXFocusedUIElement = element({ AXRole = "AXTextField", AXSubrole = "AXStandard" }) })
	return {
		accessibilityState = function() return "trusted" end,
		application = { frontmostApplication = function()
			if state.no_app then return nil end
			return app
		end },
		window = { focusedWindow = function()
			if state.no_window then return nil end
			return win()
		end },
		axuielement = {
			windowElement = function(window) return { window = window } end,
			applicationElementForPID = function(pid)
				assert(pid == state.window_pid, "asked about another process")
				return ax_app
			end,
		},
		timer = { absoluteTime = function() state.now = state.now + 10; return state.now end },
	}
end

local function install(state, app, win)
	_G.hs = native_double(state, app, win)
	package.loaded["metrics.engine.journal.timestamp"] = { now_epoch = function() return 1000 end, format_epoch = tostring }
	package.loaded["core.process.adapters.lifecycle"] = {
		onAppActivate = function(fn) state.on_app = fn end,
		onFocusChange = function(fn) state.on_focus = fn end,
		start = function() return not state.start_refused end,
		stop = function() return not state.lifecycle_refused end,
	}
	package.loaded["platform.focus.secure_field_detector"] = {
		inspectFocusedElement = function()
			if state.during_inspect then state.during_inspect() end
			return state.secure, "no focused element"
		end,
		isSecureApp = function(name) return name == state.secure_app end,
		watchFocusedElementChanges = function(pid, fn)
			local observer = { callback = fn, running = true, pid = pid, stops = 0, watched = {} }
			function observer:stop()
				self.stops = self.stops + 1
				if not state.still_running then self.running = false end
				if state.stop_answers_false then return false end
				return self
			end
			function observer:isRunning() return self.running end
			function observer:addWatcher(target, name)
				self.watched[#self.watched + 1] = { target, name }
				if state.watcher_answer ~= nil then return state.watcher_answer end
				return self
			end
			function observer:watching()
				return {
					[element({ AXRole = "AXWindow" })] = { "AXTitleChanged" },
					[element({ AXRole = "AXApplication" })] = { "AXFocusedUIElementChanged" },
				}
			end
			state.observers[#state.observers + 1] = observer
			return observer, "watch refused", true
		end,
	}
end

local function scope(callback)
	helpers.with_stub_scope({ "hs", "metrics.engine.journal.timestamp", "core.process.adapters.lifecycle",
		"platform.focus.secure_field_detector" }, function()
		local state = { now = 10, secure = false, app_name = "ObservedApp", app_pid = 42, window_pid = 42,
			window_id = 7, title = "Public", bundle = "test.observed", observers = {}, observations = {}, errors = {} }
		local app, win = window_double(state)
		install(state, app, win)
		local owner = assert(loadfile(FIXTURE))().new(8, state.observations,
			function(reason) state.errors[#state.errors + 1] = reason end)
		local view = { hswindow = function()
			return { id = function() return 3 end, title = function() return "Fixture" end }
		end }
		callback(owner, state, view)
	end)
end

local function refuses_start(prepare, fragment)
	scope(function(owner, state)
		prepare(owner, state)
		local ok, detail = pcall(owner.start)
		helpers.assert_eq(ok, false)
		local reason = state.errors[1] or tostring(detail)
		helpers.assert_true(reason:find(fragment, 1, true) ~= nil, reason)
		helpers.assert_eq(state.observations, {})
	end)
end

helpers.describe("native physical context refusals (hs274)", function()
	helpers.it("refuses an unstable foreground window", function()
		local reason = "no stable foreground window"
		refuses_start(function(_, state) state.no_app = true end, reason)
		refuses_start(function(_, state) state.no_window = true end, reason)
		refuses_start(function(_, state) state.window_pid = 43 end, reason)
	end)

	helpers.it("refuses an application without a name", function()
		for _, name in ipairs({ "", 5 }) do
			refuses_start(function(_, state) state.app_name = name end, "no application name")
		end
	end)

	helpers.it("refuses a foreground that changes while being observed", function()
		refuses_start(function(_, state)
			state.during_inspect = function() state.app_pid = 43 end
		end, "changed while being observed")
		refuses_start(function(_, state)
			state.during_inspect = function() state.window_id = state.window_id + 1 end
		end, "changed while being observed")
	end)

	helpers.it("refuses an observation revoked while it was made", function()
		refuses_start(function(owner, state)
			state.during_inspect = owner.stop
		end, "observation was revoked")
	end)

	helpers.it("refuses a notification that re-enters the observation", function()
		refuses_start(function(_, state)
			state.during_inspect = function()
				state.during_inspect = nil
				state.on_focus()
			end
		end, "re-entered")
	end)

	helpers.it("refuses a lifecycle or title watcher that does not start", function()
		refuses_start(function(_, state) state.start_refused = true end, "lifecycle refused startup")
		scope(function(owner, state)
			state.watcher_answer = false
			helpers.assert_eq(pcall(owner.start), false)
			helpers.assert_true(state.errors[1]:find("window-title observer refused setup", 1, true) ~= nil)
		end)
		scope(function(owner, state)
			state.watcher_answer = true
			owner.start()
			helpers.assert_eq(state.errors, {})
		end)
	end)

	helpers.it("watches the title of the observed window of the observed process", function()
		scope(function(owner, state)
			owner.start()
			local observer = state.observers[1]
			helpers.assert_eq(observer.pid, 42)
			helpers.assert_eq(#observer.watched, 1)
			helpers.assert_eq(observer.watched[1][1].window:id(), 7)
			helpers.assert_eq(observer.watched[1][2], "AXTitleChanged")
		end)
	end)

	helpers.it("observes again on a notification of the current observer", function()
		scope(function(owner, state)
			owner.start()
			state.observers[1].callback()
			helpers.assert_eq(#state.observations, 2)
			helpers.assert_eq(state.errors, {})
		end)
	end)
end)

helpers.describe("native physical context privacy and teardown (hs274)", function()
	helpers.it("refuses logging for each private situation and hides the application", function()
		local situations = {
			function(state) state.title = "Page — Incognito" end,
			function(state) state.secure = true end,
			function(state) state.secure_app = "ObservedApp" end,
			function(state) state.bundle = "com.apple.SecurityAgent" end,
		}
		for _, situation in ipairs(situations) do
			scope(function(owner, state)
				situation(state)
				owner.start()
				helpers.assert_eq(state.observations, { { observed_ns = "20", allowed = false } })
			end)
		end
		scope(function(owner, state)
			owner.start()
			helpers.assert_eq(state.observations[1].allowed, true)
			helpers.assert_eq(state.observations[1].app, "ObservedApp")
			helpers.assert_eq(state.observations[1].epoch, 1000)
		end)
	end)

	helpers.it("refuses a native observer that did not stop", function()
		for _, broken in ipairs({ "still_running", "stop_answers_false" }) do
			scope(function(owner, state)
				owner.start()
				state[broken] = true
				local ok, detail = pcall(owner.stop)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(detail):find("observer did not stop", 1, true) ~= nil)
			end)
		end
	end)

	helpers.it("refuses a lifecycle that did not stop", function()
		scope(function(owner, state)
			owner.start()
			state.lifecycle_refused = true
			local ok, detail = pcall(owner.stop)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("lifecycle did not stop", 1, true) ~= nil)
		end)
	end)

	helpers.it("releases the observer and the window on stop", function()
		scope(function(owner, state, view)
			owner.start()
			owner.stop()
			owner.stop()
			helpers.assert_eq(state.observers[1].stops, 1)
			local snapshot = owner.inspect(view)
			helpers.assert_eq(snapshot.observed_id, nil)
			helpers.assert_true(snapshot.error ~= nil)
		end)
	end)

	helpers.it("reports what it sees for a failed proof", function()
		scope(function(owner, _, view)
			local before = owner.inspect(view)
			helpers.assert_eq(before.active, false)
			helpers.assert_eq(before.generation, 0)
			helpers.assert_eq(before.observations, 0)
			helpers.assert_true(before.error ~= nil)
			owner.start()
			local snapshot = owner.inspect(view)
			table.sort(snapshot.watchers, function(a, b) return a.role < b.role end)
			helpers.assert_eq(snapshot, {
				active = true, generation = 1, observations = 1, accessibility = "trusted",
				fixture_id = 3, fixture_title = "Fixture", focused_id = 7, focused_title = "Public",
				observed_id = 7, observed_title = "Public", focused_role = "AXTextField",
				focused_subrole = "AXStandard", observer_running = true,
				watchers = {
					{ role = "AXApplication", notifications = { "AXFocusedUIElementChanged" } },
					{ role = "AXWindow", notifications = { "AXTitleChanged" } },
				},
			})
		end)
	end)
end)
