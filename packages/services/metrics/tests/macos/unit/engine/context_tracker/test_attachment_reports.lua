--- tests/unit/metrics/engine/context_tracker/test_attachment_reports.lua

--- ==============================================================================
--- MODULE: Focus Observer Attachment Reports (macOS)
--- DESCRIPTION:
--- Without these, an application whose password fields go unobserved leaves no
--- trace in the log, one that never answers is asked again at every activation,
--- or an error text is watched as if it were a text field.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local Log = require("tests.support.metrics.engine.captured_log")
local text_field, password_field, with_tracker = fixture.text_field, fixture.password_field, fixture.with_tracker

local FOCUS = "AXFocusedUIElementChanged"
local OWN_PROCESS = 999

--- Makes one watcher mutation of the observer raise for every element but the application.
local function refuse_watch(world, method, message)
	local real = world.observer[method]
	world.observer[method] = function(self, target, name)
		if target ~= world.app_element then error(message) end
		return real(self, target, name)
	end
end

helpers.describe("attachment: applications that do not answer", function()
	helpers.it("are named, and not asked again at once", function()
		with_tracker(function(world, tracker)
			local lines = Log.record_levels("debug", "warn")
			world.askable = false
			helpers.assert_eq(tracker.update_ax_observer(42), false)
			world.askable = true
			local new = hs.axuielement.observer.new
			for _, broken in ipairs({ function() return nil end, function() error("no server") end }) do
				hs.axuielement.observer.new = broken
				helpers.assert_eq(tracker.update_ax_observer(42), false)
			end
			hs.axuielement.observer.new = new
			local failed = "warn: Failed to create AX observer for PID 42."
			helpers.assert_eq(lines, { "debug: Accessibility observer not attached to PID 42: it left a read unanswered "
				.. "moments ago; the next activation attaches again.", failed, failed })
		end)
	end)

	helpers.it("are remembered when the watch itself was not answered", function()
		with_tracker(function(world)
			world.observer.addWatcher = function() error("Messaging failed") end
			helpers.assert_eq(world.attach(text_field("a")), false)
			helpers.assert_eq(world.unanswered, 42)
		end)
	end)

	helpers.it("are remembered by their process, never by an error", function()
		with_tracker(function(world)
			local field = text_field("a")
			refuse_watch(world, "addWatcher", "Messaging failed")
			field.pid = function() error("field gone") end
			world.attach(field)
			helpers.assert_nil(world.unanswered)
			field.pid = function() return 42 end
			world.attach(field)
			helpers.assert_eq(world.unanswered, 42)
		end)
	end)

	helpers.it("start with no watcher outcome", function()
		with_tracker(function()
			package.loaded["metrics.engine.context_tracker"] = nil
			helpers.assert_eq(require("metrics.engine.context_tracker").ax_value_watch_counts(),
				{ already_watched = 0, failed = 0 })
		end)
	end)
end)

helpers.describe("attachment: what the log says of the watch", function()
	helpers.it("tells an element that cannot be watched from one already watched and from a failure", function()
		local label = "Initial AXValueChanged watcher setup"
		local expectations = {
			["Notification has already been registered"] = "debug: " .. label
				.. ": the element is already watched by this observer.",
			["Something else"] = "error: " .. label .. " failed: ",
		}
		for _, message in ipairs({ "Illegal argument", "Notification unsupported", "AXUIElementRef is invalid",
			"Messaging failed" }) do
			expectations[message] = "debug: " .. label .. " skipped: the element cannot be watched (" .. message .. ")."
		end
		for message, expected in pairs(expectations) do
			with_tracker(function(world)
				refuse_watch(world, "addWatcher", message)
				local lines = Log.record_levels("debug", "error")
				world.attach(text_field("a"))
				helpers.assert_eq(lines[1]:sub(1, #expected), expected)
			end)
		end
	end)

	helpers.it("tells an element released without an answer", function()
		with_tracker(function(world)
			world.attach(text_field("a"))
			refuse_watch(world, "removeWatcher", "AXUIElementRef is invalid")
			local lines = Log.record_levels("debug", "error")
			world.notify(text_field("b"), FOCUS)
			helpers.assert_eq(lines, { "debug: Previous AXValueChanged watcher cleanup: the element is released "
				.. "without a confirmed removal (AXUIElementRef is invalid)." })
		end)
	end)

	helpers.it("comes from the context tracker", function()
		with_tracker(function(world, tracker)
			local source
			package.loaded["core.logger.engine.logger"].warn = function(name) source = name end
			world.observer.callback = false
			tracker.update_ax_observer(42)
			helpers.assert_eq(source, "keystats.context_tracker")
		end)
	end)

	helpers.it("names the method an observer lacks", function()
		with_tracker(function(world, tracker)
			world.observer.callback = false
			local lines = Log.record("warn")
			tracker.update_ax_observer(42)
			helpers.assert_eq(lines, { "Accessibility observer setup failed: observer does not implement callback." })
		end)
	end)

	helpers.it("says that Ergopti's own window stays observed when its release is refused", function()
		for _, refused in ipairs({ true, false }) do
			with_tracker(function(world, tracker)
				hs.axuielement.applicationElement = function() return nil end
				if refused then world.observer.stop = function() return false end end
				local lines = Log.record("error")
				helpers.assert_eq(tracker.update_ax_observer(OWN_PROCESS), false)
				helpers.assert_eq(lines, refused and { "Accessibility observer rollback failed: false.",
					"Accessibility observer cleanup remains pending." } or {})
			end)
		end
	end)
end)

helpers.describe("attachment: the field in focus", function()
	helpers.it("is none when it cannot be read, and the application is still observed", function()
		with_tracker(function(world, tracker)
			world.state.is_secure_field = false
			world.app_element.attributeValue = function() error("field gone", 0) end
			local lines = Log.record("warn")
			helpers.assert_eq(tracker.update_ax_observer(42), true)
			helpers.assert_eq(lines, { "Failed to read AXFocusedUIElement for PID 42." })
			helpers.assert_eq(world.observer.watched, { [world.app_element] = FOCUS })
			helpers.assert_eq(world.state.is_secure_field, false)
		end)
	end)

	helpers.it("lends no reference text when it gives none or fails", function()
		for _, answer in ipairs({ function() return 12 end, function() error("field gone") end }) do
			with_tracker(function(world)
				local field = text_field("")
				local read = field.attributeValue
				field.attributeValue = function(self, name)
					if name == "AXValue" then return answer() end
					return read(self, name)
				end
				world.attach(field)
				field.attributeValue, field.attributes.AXValue = read, "abcd"
				world.notify(field, "AXValueChanged")
				helpers.assert_eq(#world.rows, 0)
			end)
		end
	end)

	helpers.it("is not judged by the observer of the application left behind", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(text_field(""))
			local former = { observer = world.observer, fire = world.observer.fire }
			local current = setmetatable({}, { __index = former.observer })
			hs.axuielement.observer.new = function() return current end
			helpers.assert_eq(world.attach(text_field("")), true)
			former.fire(former.observer, password_field(), FOCUS, {})
			helpers.assert_eq(world.state.is_secure_field, false)
			current.fire(current, password_field(), FOCUS, {})
			helpers.assert_eq(world.state.is_secure_field, true)
		end)
	end)

	helpers.it("is not judged by a notification that comes before the observer has started", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			function world.observer:start()
				world.notify(password_field(), FOCUS)
				return self
			end
			helpers.assert_eq(world.attach(text_field("")), true)
			helpers.assert_eq(world.state.is_secure_field, false)
		end)
	end)
end)
