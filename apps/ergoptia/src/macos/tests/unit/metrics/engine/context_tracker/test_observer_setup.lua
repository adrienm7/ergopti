--- tests/unit/metrics/engine/context_tracker/test_observer_setup.lua

--- ==============================================================================
--- MODULE: Accessibility Observer Setup And Release (macOS)
--- DESCRIPTION:
--- Pins what attaching to an application answers: attached only when every
--- native step succeeds, never on a silent application, and released when
--- the foreground changes.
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

helpers.describe("attaching the observer", function()
	helpers.it("releases the former one and accepts no application", function()
		with_tracker(function(world, tracker)
			helpers.assert_eq(world.attach(text_field("")), true)
			helpers.assert_eq(tracker.update_ax_observer(nil), true)
			helpers.assert_eq(world.observer.stopped, true)
			helpers.assert_nil(world.state.ax_observer)
			helpers.assert_eq(world.built, 1)
		end)
	end)

	helpers.it("skips a silent application, but never skips its own process", function()
		with_tracker(function(world, tracker)
			world.askable = false
			helpers.assert_eq(tracker.update_ax_observer(42), false)
			helpers.assert_nil(world.built)
			helpers.assert_eq(tracker.update_ax_observer(999), true)
			helpers.assert_eq(world.built, 1)
		end)
	end)

	for _, method in ipairs({ "addWatcher", "removeWatcher", "callback", "start", "stop" }) do
		helpers.it("refuses an observer without " .. method, function()
			with_tracker(function(world, tracker)
				world.observer[method] = false
				helpers.assert_eq(tracker.update_ax_observer(42), false)
				if method ~= "stop" then helpers.assert_nil(world.state.ax_observer) end
			end)
		end)
	end

	for _, method in ipairs({ "addWatcher", "callback", "start" }) do
		helpers.it("releases an observer whose " .. method .. " is refused", function()
			with_tracker(function(world, tracker)
				world.observer[method] = function() return false end
				helpers.assert_eq(tracker.update_ax_observer(42), false)
				helpers.assert_nil(world.state.ax_observer)
				helpers.assert_eq(world.observer.stopped, true)
			end)
		end)
	end

	helpers.it("keeps a refused release for a later attempt", function()
		with_tracker(function(world, tracker)
			world.attach(text_field(""))
			world.observer.stop = function() return false end
			helpers.assert_eq(tracker.update_ax_observer(43), false)
			helpers.assert_true(world.state.ax_observer == world.observer)
			helpers.assert_eq(world.built, 1, "no second observer beside an unreleased one")
		end)
	end)

	helpers.it("counts the watcher outcomes it met", function()
		with_tracker(function(world, tracker)
			local before = tracker.ax_value_watch_counts()
			function world.observer:addWatcher(_, name)
				if name == "AXValueChanged" then error("Notification has already been registered", 0) end
				return self
			end
			world.attach(text_field(""))
			helpers.assert_eq(tracker.ax_value_watch_counts().already_watched, before.already_watched + 1)
			helpers.assert_eq(tracker.ax_value_watch_counts().failed, before.failed)
			function world.observer:addWatcher(_, name)
				if name == "AXValueChanged" then error("something else", 0) end
				return self
			end
			world.attach(text_field(""))
			helpers.assert_eq(tracker.ax_value_watch_counts().already_watched, before.already_watched + 1)
			helpers.assert_eq(tracker.ax_value_watch_counts().failed, before.failed + 1)
		end)
	end)
end)

helpers.describe("the tracker before and at initialization", function()
	helpers.it("answers nothing until it is initialized", function()
		helpers.with_stub_scope(OWNED, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local tracker = helpers.load_with_stubs("metrics.engine.context_tracker", {
				application = { watcher = { activated = 1 } },
			})
			helpers.assert_eq(tracker.is_initialized(), false)
			helpers.assert_eq(tracker.update_ax_observer(1), false)
			helpers.assert_eq(tracker.close_active_app(), false)
			helpers.assert_eq(tracker.capture_frontmost_app(), false)
			helpers.assert_eq(tracker.resync_context(), false)
			helpers.assert_eq(tracker.split_active_app_at_midnight("2026-01-01"), false)
			helpers.assert_nil(tracker.get_active_app_snapshot())
			tracker.app_watcher_cb("Notes", 1, {})
			local pause = function() return false end
			helpers.assert_eq(tracker.init(nil, {}, pause), false)
			helpers.assert_eq(tracker.init({}, nil, pause), false)
			helpers.assert_eq(tracker.init({}, {}, nil), false)
			helpers.assert_eq(tracker.init({}, {}, pause, "settle"), false)
			helpers.assert_eq(tracker.is_initialized(), false)
			local state, manager = {}, {}
			helpers.assert_eq(tracker.init(state, manager, pause), true)
			helpers.assert_eq(tracker.is_initialized(), true)
			helpers.assert_eq(tracker.init(state, manager, pause), true)
			helpers.assert_eq(tracker.init({}, manager, pause), false)
			helpers.assert_eq(tracker.init(state, {}, pause), false)
			helpers.assert_eq(tracker.init(state, manager, function() return false end), false)
			helpers.assert_eq(tracker.init(state, manager, pause, pause), false)
		end)
	end)
end)
