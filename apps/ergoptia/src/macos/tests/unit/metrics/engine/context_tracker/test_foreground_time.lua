--- tests/unit/metrics/engine/context_tracker/test_foreground_time.lua

--- ==============================================================================
--- MODULE: Foreground Time And Context Accounting (macOS)
--- DESCRIPTION:
--- Pins what an application switch, a stop and a midnight rollover store: the
--- typed run is closed first, each interval is credited once, to the right
--- application and day, and the new context is published for the next keys.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"metrics.engine.context_tracker", "core.logger.engine.logger", "core.events.timer_scheduler",
	"onboarding.adapters.accessibility_permission", "platform.focus.secure_field_detector",
	"core.i18n.engine.i18n",
}

--- Builds an Accessibility element over its attributes.
local function element(attributes)
	local self = { attributes = attributes or {}, reads = {} }
	function self:attributeValue(name)
		self.reads[name] = (self.reads[name] or 0) + 1
		return self.attributes[name]
	end
	function self:pid() return 42 end
	return self
end

local function text_field(value) return element({ AXRole = "AXTextField", AXSubrole = "", AXValue = value }) end
local function password_field() return element({ AXRole = "AXTextField", AXSubrole = "AXSecureTextField" }) end

--- An observer that records what it watches.
local function fake_observer()
	local observer = { watched = {} }
	function observer:addWatcher(target, name) self.watched[target] = name return self end
	function observer:removeWatcher(target) self.watched[target] = nil return self end
	function observer:callback(fn) self.fire = fn return self end
	function observer:start() return self end
	function observer:stop() self.stopped = true return self end
	return observer
end

--- Loads the tracker over a scripted Mac.
local function with_tracker(scenario)
	helpers.with_stub_scope(OWNED, function()
		local world = { now_ms = 100000, rows = {}, order = {}, switches = {}, timers = {}, askable = true,
			paused = false, settled = 0, warnings = 0, front = nil }
		local logger = helpers.make_logger_stub()
		logger.warn = function() world.warnings = world.warnings + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fn)
				if world.refuse_timer then return nil, false end
				local handle = { delay = delay, fn = fn }
				world.timers[#world.timers + 1] = handle
				return handle, true
			end,
			cancel = function(handle) handle.cancelled = true return true end,
		}
		local observer = fake_observer()
		world.observer = observer
		world.app_element = element({})
		local hs = {
			timer = { absoluteTime = function() return world.now_ms * 1000000 end },
			application = { watcher = { activated = 1 }, frontmostApplication = function() return world.front end },
			axuielement = {
				observer = { new = function() world.built = (world.built or 0) + 1 return observer end },
				applicationElement = function() return world.app_element end,
				applicationElementForPID = function() return world.app_element end,
				windowElement = function() return world.ax_window end,
			},
			window = { focusedWindow = function() world.window_reads = (world.window_reads or 0) + 1 return world.window end },
			processInfo = { processID = 999 },
		}
		-- The loader installs its own i18n and Accessibility modules: replace them,
		-- then require the tracker again so it binds these.
		helpers.load_with_stubs("metrics.engine.context_tracker", hs)
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
			return key == "keystats.category_private" and world.private_label or key
		end }
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			UNANSWERED_ERROR = "Messaging failed",
			frontmost_pid = function() return 42 end,
			is_askable = function() return world.askable end,
			note_read = function(_, seconds) world.read_seconds = seconds return world.slow end,
			mark_unanswered = function(pid) world.unanswered = pid end,
		}
		package.loaded["metrics.engine.context_tracker"] = nil
		local tracker = require("metrics.engine.context_tracker")
		local function note(name) world.order[#world.order + 1] = name end
		world.manager = {
			flush_buffer = function() note("flush") end,
			append_log = function(row) world.rows[#world.rows + 1] = row note(row.type) end,
			log_app_switch = function(...) world.switches[#world.switches + 1] = table.pack(...) note("switch") end,
		}
		world.state = { last_time = 0, is_enabled = true, buffer_events = {}, buffer_text = "", rich_chunks = {} }
		assert(tracker.init(world.state, world.manager, function() return world.paused end,
			function() world.settled = world.settled + 1 return not world.unsettled end))
		--- Delivers one Accessibility notification.
		function world.notify(target, event, watcher)
			observer.fire(watcher or observer, target, event, {})
		end
		--- Attaches the observer with `target` focused.
		function world.attach(target)
			world.app_element.attributes.AXFocusedUIElement = target
			return tracker.update_ax_observer(42)
		end
		--- A running application.
		function world.app(name, pid, bundle)
			return { name = function() return name end, pid = function() return pid or 42 end,
				bundleID = function() return bundle or ("id." .. name) end,
				path = function() return "/Applications/" .. name .. ".app" end }
		end
		--- Activates an application.
		function world.activate(name, pid)
			tracker.app_watcher_cb(name, 1, world.app(name, pid))
		end
		scenario(world, tracker)
	end)
end

helpers.describe("an application switch", function()
	helpers.it("closes the typed run, then credits the former application once", function()
		with_tracker(function(world)
			world.activate("Notes")
			helpers.assert_eq(#world.order, 0, "the first activation has no former application")
			helpers.assert_eq(world.state.focus_pending_at, 100000)
			helpers.assert_eq(world.state.focus_pending_app, "Notes")
			world.now_ms = 103000
			world.state.focus_pending_at = nil
			world.activate("Mail", 77)
			helpers.assert_eq(table.concat(world.order, ","), "flush,switch")
			local switch = world.switches[1]
			helpers.assert_eq(switch[1], "Notes")
			helpers.assert_eq(switch[2], "Mail")
			helpers.assert_eq(switch[3], 3000)
			helpers.assert_eq(world.state.active_app_name, "Mail")
			helpers.assert_eq(world.state.active_app_start, 103000)
			helpers.assert_eq(world.state.active_app_pid, 77)
			helpers.assert_eq(world.state.active_app_bundle, "id.Mail")
			helpers.assert_eq(world.state.active_app_path, "/Applications/Mail.app")
			helpers.assert_eq(world.state.focus_pending_at, 103000)
			helpers.assert_eq(world.state.foreground_refresh_pending, false)
		end)
	end)

	helpers.it("keeps the interval when the same application is activated again", function()
		with_tracker(function(world)
			world.activate("Notes")
			world.state.focus_pending_at, world.state.focus_pending_app = nil, nil
			world.state.roi_window_id = 7
			world.now_ms = 103000
			world.activate("Notes")
			helpers.assert_eq(#world.order, 0)
			helpers.assert_eq(world.state.active_app_start, 100000)
			helpers.assert_nil(world.state.focus_pending_at, "no second first-key sample")
		end)
	end)

	helpers.it("credits nothing for the time the screen was locked", function()
		with_tracker(function(world)
			world.activate("Notes")
			world.state.passive_kind = "lock"
			world.now_ms = 160000
			world.activate("loginwindow")
			helpers.assert_eq(world.switches[1][3], 0)
		end)
	end)

	helpers.it("credits nothing for an interval that was already closed", function()
		with_tracker(function(world)
			world.activate("Notes")
			world.state.active_app_start = nil
			world.now_ms = 160000
			world.activate("Mail")
			helpers.assert_eq(world.switches[1][3], 0)
			helpers.assert_eq(world.state.active_app_start, 160000)
		end)
	end)
end)

helpers.describe("activations that change nothing", function()
	helpers.it("changes nothing for other events, while paused, or without an application", function()
		with_tracker(function(world, tracker)
			world.activate("Notes")
			tracker.app_watcher_cb("Mail", 2, world.app("Mail"))
			world.paused = true
			world.activate("Mail")
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(#world.order, 0)
			world.paused = false
			tracker.app_watcher_cb("Mail", 1, nil)
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
			world.state.foreground_refresh_pending = false
			tracker.app_watcher_cb("", 1, world.app(""))
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
		end)
	end)

	helpers.it("guards a vault and releases an ordinary field", function()
		with_tracker(function(world)
			world.front = world.app("Notes")
			world.app_element.attributes.AXFocusedUIElement = text_field("")
			world.activate("Notes")
			helpers.assert_eq(world.state.is_secure_field, false)
			world.activate("1Password")
			helpers.assert_eq(world.state.is_secure_field, true)
		end)
	end)
end)

helpers.describe("the open interval", function()
	helpers.it("is closed once, with no destination application", function()
		with_tracker(function(world, tracker)
			world.activate("Notes")
			world.now_ms = 101500.9
			helpers.assert_eq(tracker.get_active_app_snapshot().duration_ms, 1500)
			helpers.assert_eq(tracker.close_active_app(), true)
			helpers.assert_eq(world.switches[1].n, 3)
			helpers.assert_eq(world.switches[1][1], "Notes")
			helpers.assert_nil(world.switches[1][2])
			helpers.assert_eq(world.switches[1][3], 1500)
			helpers.assert_eq(tracker.close_active_app(), false)
			helpers.assert_nil(tracker.get_active_app_snapshot())
			helpers.assert_eq(#world.switches, 1)
		end)
	end)

	helpers.it("stores nothing for an empty interval, and keeps a one millisecond one", function()
		with_tracker(function(world, tracker)
			world.activate("Notes")
			helpers.assert_eq(tracker.close_active_app(), false)
			helpers.assert_eq(#world.switches, 0)
			helpers.assert_nil(world.state.active_app_name)
			world.activate("Mail")
			world.now_ms = world.now_ms + 1
			helpers.assert_eq(tracker.close_active_app(), true)
			helpers.assert_eq(world.switches[1][3], 1)
		end)
	end)

	helpers.it("needs a named application and a start", function()
		with_tracker(function(world, tracker)
			for _, case in ipairs({ { "", 1 }, { nil, 1 }, { "Notes", nil } }) do
				world.state.active_app_name, world.state.active_app_start = case[1], case[2]
				helpers.assert_eq(tracker.close_active_app(), false)
				helpers.assert_nil(tracker.get_active_app_snapshot())
				helpers.assert_eq(tracker.split_active_app_at_midnight("2026-07-17"), false)
				helpers.assert_eq(world.state.active_app_start, case[2])
			end
			helpers.assert_eq(#world.switches, 0)
			world.state.active_app_name, world.state.active_app_start = "Notes", world.now_ms + 50
			helpers.assert_eq(tracker.get_active_app_snapshot().duration_ms, 0, "never negative")
		end)
	end)
end)

--- Runs `body` with the wall clock at `seconds` past midnight.
local function at_wall_time(seconds, body)
	local real_date = os.date
	os.date = function(format, ...)
		if format == "*t" then
			return { year = 2026, month = 10, day = 20, hour = 0, min = 0, sec = seconds }
		end
		return real_date(format, ...)
	end
	local ok, failure = pcall(body)
	os.date = real_date
	if not ok then error(failure, 0) end
end

helpers.describe("the midnight rollover", function()
	helpers.it("credits yesterday only with the time before midnight", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.active_app_start = "Notes", 93000
			at_wall_time(5, function()
				helpers.assert_eq(tracker.split_active_app_at_midnight("2026-10-19"), true)
			end)
			helpers.assert_eq(world.switches[1][1], "Notes")
			helpers.assert_nil(world.switches[1][2])
			helpers.assert_eq(world.switches[1][3], 2000)
			helpers.assert_eq(world.switches[1][4], "2026-10-19 23:59:59.999")
			helpers.assert_eq(world.state.active_app_start, 95000)
		end)
	end)

	helpers.it("leaves an interval opened today where it is", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.active_app_start = "Notes", 95000
			at_wall_time(5, function()
				helpers.assert_eq(tracker.split_active_app_at_midnight("2026-10-19"), false)
				world.state.active_app_start = 98000
				helpers.assert_eq(tracker.split_active_app_at_midnight("2026-10-19"), false)
			end)
			helpers.assert_eq(#world.switches, 0)
			helpers.assert_eq(world.state.active_app_start, 98000)
		end)
	end)

	helpers.it("refuses a date it cannot bucket", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.active_app_start = "Notes", 1
			for _, date in ipairs({ false, "2026-1-19", "x2026-10-19", "2026-10-19x", "yesterday" }) do
				helpers.assert_eq(tracker.split_active_app_at_midnight(date or nil), false, tostring(date))
			end
			helpers.assert_eq(#world.switches, 0)
			helpers.assert_eq(world.state.active_app_start, 1)
		end)
	end)
end)

helpers.describe("priming after a wake", function()
	helpers.it("captures the frontmost application, and only a usable one", function()
		with_tracker(function(world, tracker)
			helpers.assert_eq(tracker.capture_frontmost_app(), false, "none")
			world.front = world.app("")
			helpers.assert_eq(tracker.capture_frontmost_app(), false, "no name")
			helpers.assert_nil(world.state.active_app_name)
			world.front = world.app("Notes", 77)
			helpers.assert_eq(tracker.capture_frontmost_app(), true)
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(world.state.active_app_pid, 77)
		end)
	end)
end)
