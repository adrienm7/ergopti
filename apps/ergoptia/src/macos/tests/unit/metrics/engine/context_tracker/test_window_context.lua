--- tests/unit/metrics/engine/context_tracker/test_window_context.lua

--- ==============================================================================
--- MODULE: What The Focused Window Contributes (macOS)
--- DESCRIPTION:
--- Pins the context read from the focused window and published for the next
--- keys: the private-window verdict, the title, the document path, the
--- fullscreen flag and the window switches recorded, and what a resume revokes.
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

--- A focused window with a title.
local function window(title, id, fullscreen)
	return {
		title = function() return title end, id = function() return id or 7 end,
		isFullScreen = function() return fullscreen end,
		application = function() return { pid = function() return 42 end } end,
	}
end

helpers.describe("the focused window", function()
	helpers.it("is private when its title says so, in any language", function()
		with_tracker(function(world, tracker)
			world.window = window("Bank — Private Browsing")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, true)
			helpers.assert_eq(world.settled, 1)
			world.window = window("Bank")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, false)
			world.private_label = "Fenêtre secrète"
			world.window = window("Bank — fenêtre secrète")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, true, "the menu's own wording counts")
		end)
	end)

	helpers.it("publishes title, fullscreen flag and document path", function()
		with_tracker(function(world, tracker)
			world.window = window("Report", 7, true)
			world.ax_window = element({ AXDocument = "file:///Users/a/My%20Notes+1.txt" })
			tracker.update_private_status()
			helpers.assert_eq(world.state.active_win_title, "Report")
			helpers.assert_eq(world.state.is_fullscreen, true)
			helpers.assert_eq(world.state.session_document_path, "/Users/a/My Notes+1.txt")
			helpers.assert_eq(world.state.roi_window_id, 7)
			world.window = window("Page", 0, nil)
			world.ax_window = element({ AXDocument = "https://example.org/a" })
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_nil(world.state.roi_window_id, "zero is no window identity")
		end)
	end)

	helpers.it("forgets the former window's details when there is none", function()
		with_tracker(function(world, tracker)
			world.window = window("Secret — Incognito", 7, true)
			world.ax_window = element({ AXDocument = "file:///a" })
			tracker.update_private_status()
			world.window = nil
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, false)
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_eq(world.settled, 2)
		end)
	end)
end)

helpers.describe("a window that is not read", function()
	helpers.it("is not read from an application that does not answer", function()
		with_tracker(function(world, tracker)
			world.window = window("Report")
			world.askable = false
			tracker.update_private_status()
			helpers.assert_nil(world.window_reads)
			helpers.assert_nil(world.state.active_win_title)
			world.askable, world.slow = true, true
			tracker.update_private_status()
			helpers.assert_eq(world.window_reads, 1)
			helpers.assert_nil(world.state.active_win_title, "details of a slow read are skipped")
		end)
	end)

	helpers.it("measures the window read in seconds", function()
		with_tracker(function(world, tracker)
			local original = hs.window.focusedWindow
			hs.window.focusedWindow = function() world.now_ms = world.now_ms + 1500 return original() end
			tracker.update_private_status()
			helpers.assert_eq(world.read_seconds, 1.5)
		end)
	end)

	helpers.it("is not read while the script is paused", function()
		with_tracker(function(world, tracker)
			world.window = window("Secret — Incognito")
			world.state.roi_window_id, world.state.is_private_window = 3, false
			world.paused = true
			tracker.update_private_status()
			helpers.assert_nil(world.window_reads)
			helpers.assert_eq(world.state.is_private_window, false)
			helpers.assert_nil(world.state.roi_window_id)
		end)
	end)
end)

helpers.describe("window switches inside one application", function()
	local function show(world, tracker, title, after_ms)
		world.now_ms = world.now_ms + after_ms
		world.window = window(title)
		tracker.update_private_status()
	end

	helpers.it("records how long the former window was in front", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name = "Safari"
			show(world, tracker, "One", 0)
			show(world, tracker, "Two", 1500.8)
			helpers.assert_eq(#world.rows, 1)
			local row = world.rows[1]
			helpers.assert_eq(row.type, "window_switch")
			helpers.assert_eq(row.app, "Safari")
			helpers.assert_eq(row.prev_title, "One")
			helpers.assert_eq(row.next_title, "Two")
			helpers.assert_eq(row.duration_ms, 1500)
			show(world, tracker, "Two", 5000)
			helpers.assert_eq(#world.rows, 1, "the same title is no switch")
			show(world, tracker, "Three", 1000)
			helpers.assert_eq(#world.rows, 1, "a one second glance is not recorded")
			show(world, tracker, "Four", 1001)
			helpers.assert_eq(world.rows[2].duration_ms, 1001)
			helpers.assert_eq(world.rows[2].prev_title, "Three")
		end)
	end)

	helpers.it("records none without a known application", function()
		with_tracker(function(world, tracker)
			show(world, tracker, "One", 0)
			show(world, tracker, "Two", 5000)
			helpers.assert_eq(#world.rows, 0)
		end)
	end)

	helpers.it("never carries a title across an application switch", function()
		with_tracker(function(world, tracker)
			world.window = window("Mail draft")
			world.activate("Mail")
			world.now_ms = world.now_ms + 5000
			world.window = window("Channel")
			world.activate("Chat")
			helpers.assert_eq(#world.rows, 0)
		end)
	end)
end)

helpers.describe("a resume", function()
	local function paused_context(world)
		world.paused = true
		world.state.active_win_title, world.state.session_document_path = "Old", "/old"
		world.state.is_fullscreen, world.state.is_secure_field = true, false
		world.state.foreground_refresh_pending = true
	end

	helpers.it("revokes the former labels and adopts the frontmost application", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			world.front = world.app("Notes", 77)
			world.window = window("Trip — Incognito")
			world.app_element.attributes.AXFocusedUIElement = text_field("")
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_nil(world.state.active_win_title)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_eq(world.state.is_private_window, true)
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(world.state.active_app_start, 100000)
			helpers.assert_eq(world.state.active_app_bundle, "id.Notes")
			helpers.assert_eq(world.state.active_app_pid, 77)
			helpers.assert_eq(world.state.foreground_refresh_pending, false)
			helpers.assert_eq(#world.order, 0, "nothing is stored by a resume")
		end)
	end)

	helpers.it("reads the whole window once the script runs again", function()
		with_tracker(function(world, tracker)
			world.front = world.app("Notes")
			world.window = window("Plan")
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_eq(world.state.active_win_title, "Plan")
		end)
	end)

	helpers.it("guards a vault it lands on", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			world.front = world.app("1Password")
			tracker.resync_context()
			helpers.assert_eq(world.state.is_secure_field, true)
		end)
	end)

	helpers.it("keeps recording refused until the context can be read", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			helpers.assert_eq(tracker.resync_context(), false)
			world.front = world.app("")
			helpers.assert_eq(tracker.resync_context(), false)
			world.front = world.app("Notes")
			world.window = window(nil)
			helpers.assert_eq(tracker.resync_context(), false, "an unreadable title is not public")
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
			world.window = window("Plan")
			world.front = world.app("Notes", 0)
			tracker.resync_context()
			helpers.assert_eq(world.state.foreground_refresh_pending, true, "no process identity")
		end)
	end)
end)
