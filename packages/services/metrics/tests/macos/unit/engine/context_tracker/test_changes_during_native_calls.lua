--- tests/unit/metrics/engine/context_tracker/test_changes_during_native_calls.lua

--- ==============================================================================
--- MODULE: What Changes During a Native Call (macOS)
--- DESCRIPTION:
--- Without these, a key typed while macOS reads a field is stored as an
--- autocorrect, an observer that has not started yet already decides what is a
--- password, or a field left before the metrics stopped is read again after it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local TriggerRoi = require("metrics.engine.privacy.trigger_roi")
local text_field, password_field, with_tracker = fixture.text_field, fixture.password_field, fixture.with_tracker

local FOCUS, VALUE = "AXFocusedUIElementChanged", "AXValueChanged"

--- What a stop of the engine does to the tracker: it stops the observer itself.
local function stop_engine(world) world.state.ax_observer = nil end

helpers.describe("value: a key typed while the field is read", function()
	helpers.it("is typing up to 100 ms after it, an autocorrect beyond", function()
		for _, case in ipairs({ { 0, 0 }, { 100, 0 }, { 101, 1 } }) do
			with_tracker(function(world)
				local field = text_field("abc")
				world.attach(field)
				local read = field.attributeValue
				field.attributeValue = function(self, name)
					world.state.last_time = world.now_ms
					world.now_ms = world.now_ms + case[1]
					return read(self, name)
				end
				field.attributes.AXValue = "abcdefgh"
				world.notify(field, VALUE)
				helpers.assert_eq(#world.rows, case[2], case[1] .. " ms after the key")
			end)
		end
	end)
end)

helpers.describe("value: a notification without a field", function()
	helpers.it("asks for nothing while no field has the focus", function()
		for _, former in ipairs({ false, true }) do
			with_tracker(function(world)
				if former then world.attach(text_field("abc")) end
				world.attach(nil)
				world.state.last_time = world.now_ms
				world.notify(nil, VALUE)
				helpers.assert_eq(#world.timers, 0, former and "a field was left" or "no field yet")
			end)
		end
	end)
end)

helpers.describe("observer: around a stop of the metrics", function()
	helpers.it("decides nothing before it has started", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(text_field("abc"))
			stop_engine(world)
			world.observer.start = function(self)
				world.notify(password_field(), FOCUS)
				return self
			end
			helpers.assert_eq(world.attach(text_field("abc")), true)
			helpers.assert_eq(world.state.is_secure_field, false)
		end)
	end)

	helpers.it("reads no field left before the stop", function()
		with_tracker(function(world)
			local former = text_field("abc")
			world.attach(former)
			world.state.last_time = world.now_ms
			world.notify(former, VALUE)
			local reads = former.reads.AXValue
			stop_engine(world)
			world.attach(text_field("abc"))
			world.now_ms = world.now_ms + 500
			world.timers[1].fn()
			helpers.assert_eq(former.reads.AXValue, reads)
		end)
	end)

	helpers.it("keeps the observer attached while the former one stopped", function()
		with_tracker(function(world, tracker)
			world.attach(text_field("abc"))
			local second = {}
			for _, name in ipairs({ "addWatcher", "removeWatcher", "callback", "start", "stop" }) do
				second[name] = function(self) return self end
			end
			hs.axuielement.observer.new = function() return second end
			local nested = false
			world.observer.stop = function()
				if not nested then
					nested = true
					tracker.update_ax_observer(43)
				end
				return true
			end
			tracker.update_ax_observer(nil)
			helpers.assert_true(rawequal(world.state.ax_observer, second), "it still has an owner to stop it")
		end)
	end)
end)

helpers.describe("window: none in front", function()
	helpers.it("drops the word in progress at once", function()
		with_tracker(function(world, tracker)
			world.state.trigger_roi = TriggerRoi.new(0, true)
			world.state.trigger_roi.word = { "s", "e" }
			tracker.update_private_status()
			helpers.assert_eq(world.state.trigger_roi.word, {})
		end)
	end)
end)
