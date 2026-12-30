--- tests/unit/metrics/engine/context_tracker/test_focus_and_value_edges.lua

--- ==============================================================================
--- MODULE: Focus and Value Edges (macOS)
--- DESCRIPTION:
--- Without these, text typed in a Mac that has run for weeks is stored as an
--- autocorrect, a field that cannot be read is compared as if it held text, or a
--- context that could not be settled is taken for a settled one.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local Log = require("tests.support.metrics.engine.captured_log")
local TriggerRoi = require("metrics.engine.privacy.trigger_roi")
local text_field, password_field, with_tracker = fixture.text_field, fixture.password_field, fixture.with_tracker

local FOCUS, VALUE = "AXFocusedUIElementChanged", "AXValueChanged"
local WEEKS_MS = 2000000000

--- Changes the value of a field and notifies.
local function change(world, field, value)
	field.attributes.AXValue = value
	world.notify(field, VALUE)
end

--- The same change, made by a key pressed now.
local function typed(world, field, value)
	world.state.last_time = world.now_ms
	change(world, field, value)
end

helpers.describe("focus: what it settles and says", function()
	helpers.it("hands over a refused settlement as it is", function()
		with_tracker(function(world, tracker)
			world.unsettled = true
			local ok, failure = pcall(tracker.update_private_status)
			helpers.assert_eq({ ok, failure }, { false, "Secure context modifier settlement remains pending" })
		end)
	end)

	helpers.it("takes a settlement that raises for a refused one", function()
		with_tracker(function(world)
			package.loaded["metrics.engine.context_tracker"] = nil
			local fresh = require("metrics.engine.context_tracker")
			helpers.assert_eq(fresh.init(world.state, world.manager, function() return false end,
				function() error(true, 0) end), true)
			local ok, failure = pcall(fresh.update_private_status)
			helpers.assert_eq({ ok, failure }, { false, "Secure context modifier settlement remains pending" })
		end)
	end)

	helpers.it("settles in silence when nothing has the focus, and says when a password field does", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.attach(text_field(""))
			local lines, settled = Log.record("debug"), world.settled
			world.notify(password_field(), FOCUS)
			world.notify(text_field(""), FOCUS)
			world.notify(password_field(), FOCUS)
			world.notify(nil, FOCUS)
			helpers.assert_eq(lines, { "Secure text field detected — buffer cleared, logging suppressed.",
				"Focus moved away from secure field — logging resumed.",
				"Secure text field detected — buffer cleared, logging suppressed." })
			helpers.assert_eq(world.settled, settled + 4)
		end)
	end)

	helpers.it("drops the word in progress when the observer lands on a password field", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			world.state.trigger_roi = TriggerRoi.new(0, true)
			world.state.trigger_roi.word = { "s", "e" }
			world.attach(password_field())
			helpers.assert_eq(world.state.trigger_roi.word, {})
		end)
	end)

	helpers.it("names an observer that has no stop and keeps it", function()
		with_tracker(function(world, tracker)
			world.observer.stop = false
			local lines = Log.record("error")
			helpers.assert_eq(tracker.update_ax_observer(42), false)
			helpers.assert_eq(lines, { "Accessibility observer rollback failed: observer does not implement stop().",
				"Accessibility observer cleanup remains pending." })
			helpers.assert_true(rawequal(world.state.ax_observer, world.observer))
			helpers.assert_eq(tracker.update_ax_observer(42), false, "no second observer over the first")
			helpers.assert_eq(world.built, 1)
		end)
	end)
end)

helpers.describe("value: the reference after typing", function()
	helpers.it("ignores a read asked before the focus came back", function()
		with_tracker(function(world)
			local first, second = text_field("abc"), text_field("abc")
			world.attach(first)
			typed(world, first, "abcd")
			world.notify(second, FOCUS)
			world.notify(first, FOCUS)
			typed(world, first, "abcde")
			world.now_ms = world.now_ms + 500
			local reads = first.reads.AXValue
			world.timers[1].fn()
			helpers.assert_eq(first.reads.AXValue, reads)
			typed(world, first, "abcdef")
			helpers.assert_eq(#world.timers, 2, "the read asked last is still waited for")
		end)
	end)

	helpers.it("keeps the last text when the field answers none", function()
		with_tracker(function(world)
			local field = text_field("abc")
			local read = field.attributeValue
			world.attach(field)
			for index, answer in ipairs({ function() return 12345678 end, function() error("field gone") end }) do
				typed(world, field, "abc")
				world.now_ms = world.now_ms + 500
				field.attributeValue = answer
				world.timers[index].fn()
				world.notify(field, VALUE)
				field.attributeValue = read
				change(world, field, "abcd")
				helpers.assert_eq(#world.rows, 0, "one character more, read " .. index)
				change(world, field, "abc")
			end
		end)
	end)

	helpers.it("is dropped with the observer", function()
		with_tracker(function(world, tracker)
			local field = text_field("abc")
			world.attach(field)
			typed(world, field, "abcd")
			tracker.update_ax_observer(nil)
			helpers.assert_eq(world.timers[1].cancelled, true)
		end)
	end)

	helpers.it("tells typing from a substitution on a Mac that has run for weeks", function()
		with_tracker(function(world)
			world.now_ms = WEEKS_MS
			local field = text_field("abc")
			world.attach(field)
			local lines = Log.record("debug")
			world.state.session_app_name = "Notes"
			typed(world, field, "abcdefgh")
			world.now_ms = WEEKS_MS + 100
			world.notify(field, VALUE)
			helpers.assert_nil(world.timers[1].cancelled, "still typing after exactly 100 ms")
			world.now_ms = WEEKS_MS + 101
			world.timers[1].fn()
			helpers.assert_eq(#world.timers, 1, "read at once, the pause has come")
			change(world, field, "abc")
			helpers.assert_eq({ #world.rows, lines },
				{ 1, { "Native autocorrect detected in 'Notes' — flushing buffer." } })
		end)
	end)
end)

helpers.describe("value: the reference after a focus change", function()
	--- Moves the focus from a field that held "abc" to one with this value.
	local function move_to(world, value)
		local first, second = text_field("abc"), text_field(value)
		world.attach(first)
		return first, second
	end

	helpers.it("is the text of the new field, or none when it gives none", function()
		for _, case in ipairs({ { "abc", "abcdef", 1 }, { nil, "a pasted text", 0 }, { 12, "abcd", 0 } }) do
			with_tracker(function(world)
				local _, second = move_to(world, case[1])
				world.notify(second, FOCUS)
				change(world, second, case[2])
				helpers.assert_eq(#world.rows, case[3], tostring(case[1]))
			end)
		end
	end)

	helpers.it("is none when reading the new field fails", function()
		with_tracker(function(world)
			local _, second = move_to(world, "abc")
			local read = second.attributeValue
			second.attributeValue = function(self, name)
				if name == "AXValue" then error("field gone") end
				return read(self, name)
			end
			world.notify(second, FOCUS)
			second.attributeValue = read
			change(world, second, "abcdef")
			helpers.assert_eq(#world.rows, 0)
		end)
	end)

	helpers.it("starts anew with each application", function()
		with_tracker(function(world)
			local first, second, released = text_field("abc"), text_field(nil), 0
			world.attach(first)
			world.attach(second)
			change(world, second, "a pasted text")
			helpers.assert_eq(#world.rows, 0, "compared with nothing of the former one")
			world.attach(nil)
			world.observer.removeWatcher = function() released = released + 1; return true end
			world.notify(first, FOCUS)
			helpers.assert_eq(released, 0, "the former field left with its observer")
		end)
	end)

	helpers.it("follows the password field even when the former field cannot be released", function()
		with_tracker(function(world)
			world.state.is_secure_field = false
			local first = move_to(world, "")
			world.observer.removeWatcher = function() return false end
			world.notify(password_field(), FOCUS)
			helpers.assert_eq(world.state.is_secure_field, true)
			change(world, first, "abcdefgh")
			helpers.assert_eq(#world.rows, 0, "the former field is no longer listened to")
		end)
	end)

	helpers.it("asks nothing of an empty focus", function()
		with_tracker(function(world)
			world.attach(text_field("abc"))
			local errors = Log.record("error")
			world.notify(nil, FOCUS)
			helpers.assert_eq(errors, {})
		end)
	end)
end)
