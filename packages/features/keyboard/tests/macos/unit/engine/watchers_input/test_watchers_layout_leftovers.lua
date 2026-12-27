--- tests/unit/keyboard/engine/watchers_input/test_watchers_layout_leftovers.lua

--- ==============================================================================
--- MODULE: What the Layout Watcher Leaves Behind
--- DESCRIPTION:
--- The moments between two steps: a notification after a refused start, a second
--- start during a read, a stop right after a failure. Nothing finished is asked
--- to end again, and nothing of a refused start is heard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")

local NOTIFIED = "debug: Input source notification received — debouncing (250ms)…"

helpers.describe("layout watcher: after a failure", function()
	helpers.it("a notification of a refused start is not heard", function()
		for _, refuse in ipairs({
			function(w) w.on_subscribe = function() return false end end,
			function(w) w.on_poll_new = function() return nil end end,
			function(w) w.on_poll_new = function(poll) function poll.start() return false end return poll end end,
		}) do
			Layout.run(function(w)
				refuse(w)
				helpers.assert_eq(w.start(), false)
				w.take()
				w.notify()
				w.expect({})
				helpers.assert_eq(#w.reads, 0)
			end)
		end
	end)

	helpers.it("a stop right after a read that did not start has no read to end", function()
		Layout.run(function(w)
			w.running()
			w.on_read_start = function() return false end
			w.tick()
			w.take()
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.reads[2].terminations, 0)
		end)
	end)

	helpers.it("a stop right after the late exit of a timed-out read has no read to end", function()
		Layout.run(function(w)
			w.running()
			w.on_terminate = function() return true end
			w.tick()
			w.reads[2].onSettled = function() return false end
			w.reads[2].isSettled = function() return false end
			w.timers[2].callback()
			w.reads[2].callback(15, "", "")
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq({ w.reads[2].terminations, w.timers[2].cancels }, { 1, 0 })
		end)
	end)
end)

helpers.describe("layout watcher: after the end of a read or a wait", function()
	helpers.it("a read that ended is not kept in memory", function()
		Layout.run(function(w)
			w.running()
			w.on_terminate = function() return true end
			w.tick()
			w.timers[2].callback()
			w.reads[2].settle()
			local kept = setmetatable({ w.reads[2] }, { __mode = "v" })
			w.reads[2] = nil
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(kept[1])
		end)
	end)

	helpers.it("a watchdog that fired is not canceled by the next read", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.timers[2].callback()
			w.tick()
			helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 3, 0 })
		end)
	end)

	helpers.it("a wait macOS refuses leaves no stopped wait behind", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.answer("French")
			_G.hs.timer.doAfter = function() error("no timer", 0) end
			w.tick()
			helpers.assert_eq(pcall(w.answer, "German"), false, "the native failure reaches the task runner")
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.debounces[1].stops, 1)
		end)
	end)
end)

helpers.describe("layout watcher: between two watchers", function()
	helpers.it("a notification delivered while the refused timer stops reads nothing", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll)
				function poll.start() return false end
				function poll.stop() w.take() w.notify() w.expect({}) return poll end
				return poll
			end
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(#w.reads, 0)
		end)
	end)

	helpers.it("a timer thrown instead of returned is no timer", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll) error(poll, 0) end
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq({ w.polls[1].live, #w.unsubscribed }, { false, 1 })
		end)
	end)

	helpers.it("a refused start whose subscription stayed is settled by the next start", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll) function poll.start() return false end return poll end
			w.on_unsubscribe = function() return false end
			helpers.assert_eq(w.start(), false)
			w.on_poll_new, w.on_unsubscribe = nil, nil
			helpers.assert_eq(w.start(), true)
			helpers.assert_eq(#w.unsubscribed, 2)
		end)
	end)

	helpers.it("the callback of the watcher before is not heard by the next one", function()
		Layout.run(function(w)
			w.start()
			local old = w.notify
			w.watchers.stop_input_source_watcher()
			w.start()
			w.take()
			old()
			w.expect({})
			helpers.assert_eq(#w.reads, 0)
		end)
	end)

	helpers.it("a switch announced during the start is logged as a notification", function()
		Layout.run(function(w)
			w.on_subscribe = function(callback) callback() return true end
			w.start()
			w.take()
			w.answer("French")
			w.expect({ "info: Layout notification detected change before its baseline: 'ABC' → 'French'." })
		end)
	end)

	helpers.it("every wait that would not stop is retried by one stop", function()
		Layout.run(function(w)
			w.running()
			for index, name in ipairs({ "French", "German", "Dutch" }) do
				w.tick()
				w.answer(name)
				w.debounces[index].refuses = index < 3 and 1 or 0
			end
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq({ w.debounces[1].stops, w.debounces[2].stops, w.debounces[3].stops }, { 2, 2, 1 })
		end)
	end)
end)

helpers.describe("layout watcher: what a stopped timer answers", function()
	helpers.it("anything but false is a stop, once the timer no longer runs", function()
		for _, answer in ipairs({ "true", "nothing" }) do
			Layout.run(function(w)
				w.on_poll_new = function(poll)
					function poll:stop() self.live = false if answer == "true" then return true end end
					return poll
				end
				w.start()
				helpers.assert_eq(w.watchers.stop_input_source_watcher(), true, answer)
			end)
		end
	end)
end)

helpers.describe("layout watcher: during a read", function()
	helpers.it("a second start is refused and the read goes on", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(w.reads[2].terminations, 0)
			w.answer("French")
			w.debounce()
			helpers.assert_eq(w.changes, { "French" })
		end)
	end)

	helpers.it("a notified read that outlives the baseline still reports the switch", function()
		Layout.run(function(w)
			w.running()
			w.localized = "French"
			w.notify()
			w.reads[2].answer(1, "")
			w.notify()
			w.debounce()
			w.take()
			w.answer("Ergopti_v2")
			w.expect({ "info: Layout notification detected change before its baseline: 'French' → 'Ergopti_v2'." })
			w.debounce()
			helpers.assert_eq(w.changes, { "French", "Ergopti_v2" })
			w.notify()
			w.expect({ NOTIFIED })
		end)
	end)
end)
