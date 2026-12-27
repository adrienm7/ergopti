--- tests/unit/keyboard/engine/watchers_input/test_watchers_layout_start.lua

--- ==============================================================================
--- MODULE: Layout Watcher Start
--- DESCRIPTION:
--- Starting the input-source watcher takes three things from macOS: the shared
--- notification, a repeating timer and its running state. Each way one of them
--- fails refuses the start, gives back what was taken, and says why in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")

local SUBSCRIBER = "keyboard.engine.runtime.watchers"
local BEGIN = { "trace: Registering input source watcher…", "debug: Initial layout: 'ABC'." }
local REGISTERED = "done: Input source watcher registered (poll every 2s after input, every 30s without)."
local STOPPED = { "trace: Stopping input source watcher…", "done: Input source watcher stopped." }

--- The lines of a start that begins, then says `rest`.
local function begun(...)
	return { BEGIN[1], BEGIN[2], ... }
end





-- ================================
-- ================================
-- ======= 1/ A Clean Start =======
-- ================================
-- ================================

helpers.describe("layout watcher: a start and a stop", function()
	helpers.it("subscribes, polls every two seconds, and gives everything back", function()
		Layout.run(function(w)
			helpers.assert_eq(w.start(), true)
			w.expect(begun(REGISTERED))
			helpers.assert_eq(w.subscriber, SUBSCRIBER)
			helpers.assert_eq({ #w.polls, w.polls[1].seconds, w.polls[1].live }, { 1, 2, true })
			helpers.assert_eq(#w.reads, 0, "nothing is read before the first tick")

			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			w.expect(STOPPED)
			helpers.assert_eq(w.unsubscribed, { SUBSCRIBER })
			helpers.assert_eq({ w.polls[1].stops, w.polls[1].live }, { 1, false })

			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true, "a second stop has nothing to do")
			helpers.assert_eq({ #w.unsubscribed, w.polls[1].stops }, { 1, 1 })
			w.expect(STOPPED)
			helpers.assert_eq(w.start(), true, "and the watcher starts again")
			helpers.assert_eq(#w.polls, 2)
		end)
	end)

	helpers.it("a second start while it runs is refused and touches nothing", function()
		Layout.run(function(w)
			w.start()
			w.take()
			helpers.assert_eq(w.start(), false)
			w.expect({ BEGIN[1],
				"warn: start_input_source_watcher() refused while prior cleanup is unsettled." })
			helpers.assert_eq({ #w.polls, #w.unsubscribed, w.polls[1].stops }, { 1, 0, 0 })
			w.tick()
			helpers.assert_eq(#w.reads, 1, "the running watcher still reads")
		end)
	end)

	helpers.it("a layout name macOS cannot give is no name", function()
		for _, case in ipairs({
			{ value = "", said = "debug: Initial layout: 'nil'." },
			{ value = 12, said = "debug: Initial layout: 'nil'." },
			{ raises = "no TIS", said = "debug: Initial layout: 'nil'.",
				error = "error: Cached input-layout read failed: no TIS." },
		}) do
			Layout.run(function(w)
				w.localized, w.localized_error = case.value, case.raises
				helpers.assert_eq(w.start(), true)
				local expected = { BEGIN[1], case.said, REGISTERED }
				if case.error then table.insert(expected, 2, case.error) end
				w.expect(expected)
			end)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ The Broker Refuses =======
-- =====================================
-- =====================================

helpers.describe("layout watcher: the notification broker", function()
	helpers.it("a refused subscription stops the start before any timer", function()
		for _, refusal in ipairs({
			function() error("no broker", 0) end,
			function() return false end,
			function() return "yes" end,
		}) do
			Layout.run(function(w)
				w.on_subscribe = refusal
				helpers.assert_eq(w.start(), false)
				w.expect(begun("error: Input source watcher registration failed at the shared broker."))
				helpers.assert_eq({ #w.polls, #w.unsubscribed }, { 0, 1 })
				w.on_subscribe = nil
				helpers.assert_eq(w.start(), true, "the refused start leaves no debt")
				helpers.assert_eq(#w.unsubscribed, 1)
			end)
		end
	end)

	helpers.it("a subscription that cannot be released is named, retried, then settled", function()
		for _, case in ipairs({
			{ detail = "stuck", refuse = function() error("stuck", 0) end },
			{ detail = "false", refuse = function() return false end },
			{ detail = "yes", refuse = function() return "yes" end },
		}) do
			Layout.run(function(w)
				w.on_subscribe = function() return false end
				w.on_unsubscribe = case.refuse
				helpers.assert_eq(w.start(), false)
				w.expect(begun("error: Input source watcher registration failed; "
					.. "input-source broker cleanup remains pending: " .. case.detail .. ".",
					"error: Input source watcher registration failed at the shared broker."))

				helpers.assert_eq(w.start(), false, "the debt is retried, and still refused")
				w.expect({ BEGIN[1], "error: Input-source watcher restart recovery; "
					.. "input-source broker cleanup remains pending: " .. case.detail .. ".",
					"warn: start_input_source_watcher() refused while prior cleanup is unsettled." })
				helpers.assert_eq({ #w.polls, #w.unsubscribed }, { 0, 2 })

				w.on_subscribe, w.on_unsubscribe = nil, nil
				helpers.assert_eq(w.start(), true, "a release that works lets the watcher start")
				w.expect(begun(REGISTERED))
				helpers.assert_eq({ #w.polls, #w.unsubscribed }, { 1, 3 })
			end)
		end
	end)
end)

helpers.describe("layout watcher: the notifications around a start", function()
	helpers.it("a callback the broker kept after a refusal reads nothing", function()
		Layout.run(function(w)
			w.on_subscribe = function() return false end
			w.start()
			local kept = w.notify
			w.on_subscribe = nil
			w.start()
			w.take()
			kept()
			w.expect({})
			helpers.assert_eq(#w.reads, 0)
			w.notify()
			w.expect({ "debug: Input source notification received — debouncing (250ms)…" })
			helpers.assert_eq(#w.reads, 1, "the callback of the running watcher reads")
		end)
	end)

	helpers.it("a notification during the subscription is read once the timer runs", function()
		Layout.run(function(w)
			w.on_subscribe = function(callback)
				callback()
				helpers.assert_eq(#w.reads, 0, "nothing is read before the start is complete")
				return true
			end
			helpers.assert_eq(w.start(), true)
			w.expect(begun("debug: Input source notification received — debouncing (250ms)…", REGISTERED))
			helpers.assert_eq(#w.reads, 1)
			w.answer("French")
			w.debounce()
			helpers.assert_eq(w.changes, { "French" }, "the switch it announced is reported")
		end)
	end)

	helpers.it("a deferred notification whose read cannot start says so, and the start holds", function()
		Layout.run(function(w)
			w.on_subscribe = function(callback) callback() return true end
			w.on_read_start = function() return false end
			helpers.assert_eq(w.start(), true)
			w.expect(begun("debug: Input source notification received — debouncing (250ms)…",
				"error: Layout read failed to start: false.",
				"warn: Deferred input source notification could not start a layout read.", REGISTERED))
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ The Timer Fails =======
-- ==================================
-- ==================================

--- A native timer object of another Lua type than a table.
local function userdata_poll(w, poll)
	local native = io.tmpfile()
	native:close()
	return debug.setmetatable(native, { __index = {
		start = function(self) poll:start() return self end,
		stop = function(self) poll:stop() return self end,
		running = function() if w.no_running then error("gone", 0) end return poll.live end,
	} })
end

helpers.describe("layout watcher: the poll timer", function()
	helpers.it("a timer macOS does not give refuses the start and releases the notification", function()
		local cases = {
			{ "no more timers", function() error("no more timers", 0) end },
			{ "timer unavailable", function() return nil end },
			{ "timer unavailable", function() return 5 end },
			{ "timer unavailable", function() return "timer" end },
			{ "timer unavailable", function(poll) poll.start = nil return poll end },
			{ "timer unavailable", function(poll) poll.stop = nil return poll end },
			{ "timer unavailable", function()
				return setmetatable({}, { __index = function() error("dead object", 0) end })
			end },
		}
		for index, case in ipairs(cases) do
			Layout.run(function(w)
				w.on_poll_new = case[2]
				helpers.assert_eq(w.start(), false, "case " .. index)
				w.expect(begun("error: Layout poll timer acquisition failed: " .. case[1] .. "."), "case " .. index)
				helpers.assert_eq(#w.unsubscribed, 1)
				w.on_unsubscribe = function() return false end
				helpers.assert_eq(w.start(), false)
				w.expect(begun("error: Layout poll timer acquisition failed; "
					.. "input-source broker cleanup remains pending: false.",
					"error: Layout poll timer acquisition failed: " .. case[1] .. "."))
				w.on_poll_new, w.on_unsubscribe = nil, nil
				helpers.assert_eq(w.start(), true, "the next start owns a timer")
			end)
		end
	end)

	helpers.it("a timer that is a native object polls and stops", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll) return userdata_poll(w, poll) end
			helpers.assert_eq(w.start(), true)
			w.tick()
			helpers.assert_eq(#w.reads, 1)
			w.answer("ABC")
			w.no_running = true
			w.take()
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), false,
				"a native timer that cannot say it stopped is kept")
			w.expect({ STOPPED[1], "error: Layout poll timer stop failed; retained for retry: gone." })
			w.no_running = false
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
		end)
	end)
end)

helpers.describe("layout watcher: a poll timer that does not run", function()
	-- What start() answered and what running() says, and the reason logged.
	local START_FAILURES = {
		{ "start raised", function(poll) function poll.start() error("start raised", 0) end end },
		{ "start returned a foreign value", function(poll)
			function poll:start() self.live = true return true end
		end },
		{ "running() returned false", function(poll) function poll:start() return self end end },
		{ "running() unavailable", function(poll) poll.running = "yes" end },
		{ "running() unavailable", function(poll) poll.running = nil end },
		{ "probe raised", function(poll) function poll.running() error("probe raised", 0) end end },
		{ "1", function(poll) function poll.running() return 1 end end },
		{ "running state was false", function(poll) poll.running = false end },
		{ "member raised", function(poll)
			poll.running = nil
			setmetatable(poll, { __index = function(_, key)
				if key == "running" then error("member raised", 0) end
			end })
		end },
	}

	helpers.it("a timer that does not run refuses the start, for the reason macOS gave", function()
		for index, case in ipairs(START_FAILURES) do
			Layout.run(function(w)
				w.on_poll_new = function(poll) case[2](poll) return poll end
				helpers.assert_eq(w.start(), false, "case " .. index)
				local lines = w.take()
				helpers.assert_eq(lines[#lines],
					"error: Layout poll timer start failed; cleanup may remain pending: " .. case[1] .. ".")
				helpers.assert_eq({ w.polls[1].stops, #w.unsubscribed }, { 1, 1 }, "both are given back")
				w.polls[1].callback()
				helpers.assert_eq(#w.reads, 0, "its ticks read nothing")
			end)
		end
	end)

	helpers.it("a timer whose state is a plain flag is believed", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll)
				poll.running = false
				function poll:start() self.running = true return self end
				local stop = poll.stop
				function poll:stop() self.running = w.keeps_running == true return stop(self) end
				return poll
			end
			helpers.assert_eq(w.start(), true)
			w.take()
			w.keeps_running = true
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), false)
			w.expect({ STOPPED[1],
				"error: Layout poll timer stop failed; retained for retry: running state was true." })
			w.keeps_running = false
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
		end)
	end)
end)

helpers.describe("layout watcher: the poll timer around a refusal", function()
	helpers.it("a refused start whose timer will not stop keeps it until it does", function()
		for _, case in ipairs({ { "throw", "the native stop raised" }, { "false", "stop returned false" } }) do
			Layout.run(function(w)
				w.on_poll_new = function(poll)
					poll.refuses, poll.refuse_by = 2, case[1]
					function poll:start() self.live = true return nil end
					return poll
				end
				w.on_unsubscribe = function() return false end
				helpers.assert_eq(w.start(), false)
				w.expect(begun("error: Rejected layout poll timer stop failed; retained for retry: " .. case[2] .. ".",
					"error: Layout poll timer start failed; input-source broker cleanup remains pending: false.",
					"error: Layout poll timer start failed; cleanup may remain pending: start returned a foreign value."))
				w.on_poll_new, w.on_unsubscribe = nil, nil
				helpers.assert_eq(w.start(), false, "a live timer bars a second one")
				helpers.assert_eq({ #w.polls, #w.unsubscribed }, { 1, 1 })

				helpers.assert_eq(w.watchers.stop_input_source_watcher(), false)
				helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
				helpers.assert_eq(w.polls[1].stops, 3, "the exact timer is retried")
				helpers.assert_eq(w.start(), true)
			end)
		end
	end)

	helpers.it("a tick delivered before the start is complete, or after it stopped, reads nothing", function()
		Layout.run(function(w)
			w.on_poll_new = function(poll)
				function poll:start() self.live = true self.callback() return self end
				return poll
			end
			helpers.assert_eq(w.start(), true)
			helpers.assert_eq(#w.reads, 0)
			w.tick()
			helpers.assert_eq(#w.reads, 1)
			w.answer("ABC")
			w.watchers.stop_input_source_watcher()
			w.start()
			w.polls[1].callback()
			helpers.assert_eq(#w.reads, 1, "a tick of the stopped timer is not the new one's")
		end)
	end)
end)
