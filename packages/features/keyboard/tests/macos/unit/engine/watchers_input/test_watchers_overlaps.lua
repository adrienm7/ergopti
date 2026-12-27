--- tests/unit/keyboard/engine/watchers_input/test_watchers_overlaps.lua

--- ==============================================================================
--- MODULE: Watcher Steps That Overlap
--- DESCRIPTION:
--- A native call that answers late, twice, or while another step runs: whatever
--- started meanwhile is still owned, so the next stop ends it, and an exit
--- already delivered is not waited for again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")
local Desk = require("tests.unit.keyboard.engine.watchers_input.desk_world")

helpers.describe("layout watcher: overlapping steps", function()
	helpers.it("a read started while the one before was refused is ended by the stop", function()
		Layout.run(function(w)
			w.running()
			w.on_read_start = function(read)
				w.on_read_start = nil
				read.answer(0, Layout.selected("ABC"))
				w.notify()
				return false
			end
			w.tick()
			helpers.assert_eq(#w.reads, 3)
			w.watchers.stop_input_source_watcher()
			helpers.assert_eq({ w.reads[2].terminations, w.reads[3].terminations }, { 0, 1 })
		end)
	end)

	helpers.it("a read that answered is not ended again by the stop, whatever it says of itself", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.reads[2].callback(0, Layout.selected("ABC"), "")
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.reads[2].terminations, 0)
		end)
	end)

	helpers.it("the watchdog of a read that did not start is canceled once", function()
		Layout.run(function(w)
			w.running()
			w.on_read_start = function() return false end
			w.tick()
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.timers[2].cancels, 1)
		end)
	end)

	helpers.it("an exit delivered by the termination itself is not waited for", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.reads[2].isSettled = function() error("the task is gone", 0) end
			w.on_terminate = function(read) read.callback(15, "", "") return true end
			w.timers[2].callback()
			w.tick()
			helpers.assert_eq({ #w.reads, w.reads[2].terminations }, { 3, 1 })
			helpers.assert_eq(w.start(), false, "the watcher still runs")
			w.on_terminate = nil
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
		end)
	end)

	helpers.it("a watcher started while the refused one stops keeps its timer", function()
		Layout.run(function(w)
			local restarted = false
			w.on_poll_new = function(poll)
				function poll.start() return false end
				function poll:stop()
					self.live = false
					if not restarted then
						restarted, w.on_poll_new = true, nil
						w.watchers.stop_input_source_watcher()
						helpers.assert_eq(w.start(), true)
					end
					return self
				end
				return poll
			end
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq({ #w.polls, w.polls[2].stops }, { 2, 0 })
			w.watchers.stop_input_source_watcher()
			helpers.assert_eq(w.polls[2].stops, 1)
		end)
	end)
end)

helpers.describe("layout watcher: a switch known by its localized name first", function()
	helpers.it("is reported once: the next poll adopts the other name quietly", function()
		Layout.run(function(w)
			w.running()
			w.localized = "French"
			w.notify()
			w.reads[2].answer(1, "")
			w.debounce()
			w.tick()
			w.take()
			w.answer("French_v2")
			w.expect({ "debug: Layout baseline adopted from HIToolbox: 'French_v2'." })
			helpers.assert_eq({ w.changes, #w.debounces }, { { "French" }, 1 })
		end)
	end)
end)

helpers.describe("layout watcher: its delay in the log", function()
	helpers.it("a notification names the delay of the timing registry", function()
		helpers.provide_timings()
		local Timings = require("core.timing.engine.timings")
		local shipped = Timings.sec
		Timings.sec = function(group, name)
			if name == "input_source_ms" then return 2 end
			return shipped(group, name)
		end
		local ran, err = pcall(Layout.run, function(w)
			w.start()
			w.take()
			w.notify()
			w.expect({ "debug: Input source notification received — debouncing (2000ms)…" })
		end)
		Timings.sec = shipped
		helpers.assert_true(ran, tostring(err))
	end)
end)

helpers.describe("app tracker: overlapping steps", function()
	helpers.it("a tracker started while the one before stops is ended by the next stop", function()
		Desk.run(function(w)
			w.watchers.start_alt_tab_apps_hotkey()
			local restarted = false
			local first = w.watchers_made[1]
			function first:stop()
				if not restarted then
					restarted = true
					w.watchers.start_alt_tab_apps_hotkey()
				end
				return self
			end
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true)
			helpers.assert_eq({ #w.watchers_made, w.watchers_made[2].stops }, { 2, 0 })
			w.watchers.stop_alt_tab_apps_tracker()
			helpers.assert_eq(w.watchers_made[2].stops, 1)
		end)
	end)
end)
