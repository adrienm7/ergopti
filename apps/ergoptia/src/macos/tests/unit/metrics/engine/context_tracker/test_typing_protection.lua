--- tests/unit/metrics/engine/context_tracker/test_typing_protection.lua

--- ==============================================================================
--- MODULE: What Focus And Value Changes Keep Or Discard (macOS)
--- DESCRIPTION:
--- Drives the context tracker through its Accessibility observer: a password
--- field drops what was buffered and stops recording, leaving it resumes, and a
--- value that jumps without a keystroke is recorded once as an autocorrect.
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

local function buffered(state)
	state.buffer_events, state.buffer_text, state.rich_chunks = { 1, 2 }, "ab", { 3 }
	state.buffer_started_epoch = 5
end

local function dropped(state)
	return #state.buffer_events == 0 and state.buffer_text == "" and #state.rich_chunks == 0
		and state.buffer_started_epoch == nil
end

local function kept(state)
	return #state.buffer_events == 2 and state.buffer_text == "ab" and #state.rich_chunks == 1
		and state.buffer_started_epoch == 5
end

local FOCUS, VALUE = "AXFocusedUIElementChanged", "AXValueChanged"

helpers.describe("focus on a password field", function()
	helpers.it("drops the buffered input, and keeps it for any other field", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(text_field(""))
			buffered(world.state)
			world.notify(text_field(""), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, false)
			helpers.assert_true(kept(world.state), "an ordinary field keeps the run")
			local settled = world.settled
			world.notify(password_field(), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, true)
			helpers.assert_true(dropped(world.state), "nothing typed before detection survives")
			helpers.assert_eq(world.settled, settled + 1, "held modifiers are settled once")
			buffered(world.state)
			world.notify(password_field(), FOCUS)
			helpers.assert_true(kept(world.state), "a second notification changes nothing")
			helpers.assert_eq(world.settled, settled + 2)
			world.notify(text_field(""), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, false, "recording resumes")
			helpers.assert_true(kept(world.state))
			helpers.assert_eq(world.settled, settled + 3)
		end)
	end)

	helpers.it("is secure as soon as the observer attaches on one", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			buffered(world.state)
			helpers.assert_eq(world.attach(password_field()), true)
			helpers.assert_eq(world.state.is_secure_field, true)
			helpers.assert_true(dropped(world.state))
		end)
	end)

	helpers.it("treats a refused focus read as secure, but not an empty focus", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(nil)
			helpers.assert_eq(world.state.is_secure_field, false, "no focused element is not a refusal")
			function world.app_element:attributeValue() return nil, "cannot complete" end
			buffered(world.state)
			helpers.assert_eq(world.attach(nil), true)
			helpers.assert_eq(world.state.is_secure_field, true)
			helpers.assert_true(dropped(world.state))
		end)
	end)

	helpers.it("follows the application when the focus leaves every element", function()
		with_tracker(function(world)
			world.state.active_app_name = "Notes"
			world.attach(password_field())
			world.notify(nil, FOCUS)
			helpers.assert_eq(world.state.is_secure_field, false)
			world.state.active_app_name = "1Password"
			world.notify(nil, FOCUS)
			helpers.assert_eq(world.state.is_secure_field, true, "a vault stays secure without a field")
		end)
	end)
end)

helpers.describe("who may speak for the focused application", function()
	helpers.it("ignores another observer, a disabled recorder and unknown events", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(text_field(""))
			world.notify(password_field(), FOCUS, {})
			helpers.assert_eq(world.state.is_secure_field, false, "a foreign watcher")
			world.state.is_enabled = false
			world.notify(password_field(), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, false, "recording is off")
			world.state.is_enabled = true
			world.notify(password_field(), "AXWindowMoved")
			helpers.assert_eq(world.state.is_secure_field, false)
			world.notify(password_field(), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, true)
		end)
	end)

	helpers.it("watches only the element that has focus now", function()
		with_tracker(function(world)
			local first, second = text_field("abc"), text_field("abc")
			world.attach(first)
			world.notify(second, FOCUS)
			helpers.assert_nil(world.observer.watched[first])
			helpers.assert_eq(world.observer.watched[second], VALUE)
			first.attributes.AXValue = "abc and more"
			world.notify(first, VALUE)
			helpers.assert_eq(#world.rows, 0, "a former field records nothing")
		end)
	end)
end)

--- Changes the value of the watched field and notifies.
local function change(world, field, value)
	field.attributes.AXValue = value
	world.notify(field, VALUE)
end

helpers.describe("a value that changes without typing", function()
	helpers.it("records one autocorrect after the typed run is closed", function()
		with_tracker(function(world)
			local field = text_field("teh")
			world.state.session_app_name, world.state.session_win_title = "Notes", "Draft"
			world.attach(field)
			change(world, field, "the cat")
			helpers.assert_eq(table.concat(world.order, ","), "flush,sys_autocorrect")
			local row = world.rows[1]
			helpers.assert_eq(row.tag, "<sys_autocorrect_detected>")
			helpers.assert_eq(row.app, "Notes")
			helpers.assert_eq(row.title, "Draft")
			change(world, field, "the cat")
			helpers.assert_eq(#world.rows, 1, "the new value is the new reference")
		end)
	end)

	for _, case in ipairs({
		{ "one more character", "abc", "abcd", 0 },
		{ "one more accented character", "abc", "abcé", 0 },
		{ "one fewer character", "abc", "ab", 0 },
		{ "two more characters", "abc", "abcde", 1 },
		{ "two fewer characters", "abc", "a", 1 },
		{ "a field that was empty", "", "pasted", 0 },
		{ "a field that is cleared", "sent message", "", 0 },
		{ "a single character replaced by nothing", "a", "", 0 },
		{ "one character replaced by three", "a", "abc", 1 },
		{ "bytes that are not text", "\255\255", "\255\255\255\255", 1 },
	}) do
		helpers.it("counts " .. case[1] .. " correctly", function()
			with_tracker(function(world)
				local field = text_field(case[2])
				world.attach(field)
				change(world, field, case[3])
				helpers.assert_eq(#world.rows, case[4])
			end)
		end)
	end

	helpers.it("treats a change within 100 ms of a key as typing", function()
		for _, case in ipairs({ { 99, 0 }, { 100, 0 }, { 101, 1 } }) do
			with_tracker(function(world)
				local field = text_field("abc")
				world.attach(field)
				world.state.last_time = world.now_ms - case[1]
				change(world, field, "abcdefgh")
				helpers.assert_eq(#world.rows, case[2], "after " .. case[1] .. " ms")
			end)
		end
	end)

	helpers.it("records nothing while paused, and ignores a value that is not text", function()
		with_tracker(function(world)
			local field = text_field("abc")
			world.attach(field)
			world.paused = true
			change(world, field, "abcdefgh")
			helpers.assert_eq(#world.rows, 0)
			world.paused = false
			change(world, field, 12)
			helpers.assert_eq(#world.rows, 0)
			change(world, field, "abcde")
			helpers.assert_eq(#world.rows, 1, "the reference stayed at the last text read")
		end)
	end)
end)

helpers.describe("the reference read after typing", function()
	local function typed(world, field, value)
		world.state.last_time = world.now_ms
		change(world, field, value)
	end

	helpers.it("waits for the pause, then compares with what was typed", function()
		with_tracker(function(world)
			local field = text_field("abc")
			world.attach(field)
			typed(world, field, "abcd")
			typed(world, field, "abcdefgh")
			helpers.assert_eq(#world.timers, 1, "one read per burst")
			helpers.assert_eq(world.timers[1].delay, 0.1)
			world.now_ms = world.now_ms + 100
			world.timers[1].fn()
			helpers.assert_eq(#world.timers, 2, "still typing at 100 ms")
			world.now_ms = world.now_ms + 1
			world.timers[2].fn()
			helpers.assert_eq(#world.timers, 2)
			change(world, field, "abcdefghi")
			helpers.assert_eq(#world.rows, 0, "one character from the typed value")
			change(world, field, "abc")
			helpers.assert_eq(#world.rows, 1)
		end)
	end)

	helpers.it("is dropped once an untyped change was seen, or the script paused", function()
		with_tracker(function(world)
			local field = text_field("abc")
			world.attach(field)
			typed(world, field, "abcd")
			world.now_ms = world.now_ms + 500
			change(world, field, "abcd")
			helpers.assert_true(world.timers[1].cancelled)
			typed(world, field, "abcde")
			world.paused = true
			world.now_ms = world.now_ms + 500
			local reads = field.reads.AXValue
			world.timers[2].fn()
			helpers.assert_eq(field.reads.AXValue, reads, "a paused script reads no text")
		end)
	end)

	helpers.it("is not made for a field that lost the focus", function()
		with_tracker(function(world)
			local first, second = text_field("abc"), text_field("abc")
			world.attach(first)
			typed(world, first, "abcd")
			world.notify(second, FOCUS)
			world.now_ms = world.now_ms + 500
			local reads = first.reads.AXValue
			world.timers[1].fn()
			helpers.assert_eq(first.reads.AXValue, reads)
		end)
	end)

	helpers.it("says so when it cannot be scheduled, and tries at the next key", function()
		with_tracker(function(world)
			local field = text_field("abc")
			world.attach(field)
			world.refuse_timer = true
			typed(world, field, "abcd")
			helpers.assert_eq(world.warnings, 1)
			world.refuse_timer = false
			typed(world, field, "abcde")
			helpers.assert_eq(#world.timers, 1)
		end)
	end)
end)
