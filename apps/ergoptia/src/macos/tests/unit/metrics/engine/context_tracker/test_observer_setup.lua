--- tests/unit/metrics/engine/context_tracker/test_observer_setup.lua

--- ==============================================================================
--- MODULE: Accessibility Observer Setup And Release (macOS)
--- DESCRIPTION:
--- Pins what attaching to an application answers: attached only when every
--- native step succeeds, never on a silent application, and released when
--- the foreground changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local OWNED = fixture.OWNED
local text_field = fixture.text_field
local with_tracker = fixture.with_tracker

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
