--- tests/unit/core/ui/adapters/test_ax_caret_observer_ownership.lua

--- ==============================================================================
--- MODULE: Caret Observer Ownership
--- DESCRIPTION:
--- The native observer's refusals, the retained debt, the bounded rate and the
--- release timer, over recorded observers, timers and an injected clock. A
--- second live observer or a lost timer leaves the tooltip behind the caret.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.ax_caret_observer", "core.logger.engine.logger",
	"onboarding.adapters.accessibility_permission", "core.timing.engine.timings" }

local UNANSWERED = "Messaging failed"

local function with_observer(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { now = 500, observers = {}, timers = {}, unanswered = {}, errors = 0, plan = {}, moves = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function() f.errors = f.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			UNANSWERED_ERROR = UNANSWERED,
			mark_unanswered = function(pid) f.unanswered[#f.unanswered + 1] = pid end,
		}
		package.loaded["core.timing.engine.timings"] = {
			ms = function(section, key)
				assert(section == "tooltip" and key == "caret_follow_min_interval_ms", "unexpected timing")
				return 40
			end,
			sec = function(section, key)
				assert(section == "tooltip" and key == "caret_layer_memory_ms", "unexpected timing")
				return 30
			end,
		}
		local function new_observer(pid)
			if f.plan.new then error(f.plan.new, 0) end
			local observer = { pid = pid, running = false, stops = 0 }
			function observer:callback(fn) self.notify = fn end
			function observer:addWatcher(element, name)
				if f.plan.watch then error(f.plan.watch, 0) end
				self.element, self.name = element, name
			end
			function observer:start() if not f.plan.dead then self.running = true end end
			function observer:isRunning() return self.running end
			function observer:stop()
				self.stops = self.stops + 1
				if f.plan.stop == "raise" then error("stop raised") end
				if f.plan.stop == "refuse" then return false end
				self.running = false
				return self
			end
			f.observers[#f.observers + 1] = observer
			return observer
		end
		local previous = rawget(_G, "hs")
		_G.hs = {
			axuielement = { observer = { new = new_observer } },
			timer = {
				absoluteTime = function() return f.now * 1e6 end,
				doAfter = function(delay, fn)
					local timer = { delay = delay, fn = fn, stopped = false }
					function timer:stop() self.stopped = true end
					f.timers[#f.timers + 1] = timer
					return timer
				end,
			},
		}
		local ok, err = xpcall(function()
			f.observer = require("core.ui.adapters.ax_caret_observer")
			f.element = {}
			f.listener = function(pid, element) f.moves[#f.moves + 1] = { pid, element } end
			f.watch = function(pid, element) return f.observer.watch(pid or 1, element or f.element, f.listener) end
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("caret observer: watching", function()
	helpers.it("watches the field's selection notification and reports its pid", function()
		with_observer(function(f)
			helpers.assert_eq(f.observer.now_ms(), 500)
			helpers.assert_nil(f.observer.watched_pid())
			helpers.assert_eq(f.watch(7), true)
			local native = f.observers[1]
			helpers.assert_eq(native.pid, 7)
			helpers.assert_eq(native.name, "AXSelectedTextChanged")
			helpers.assert_true(rawequal(native.element, f.element))
			helpers.assert_eq(f.observer.watched_pid(), 7)
		end)
	end)

	helpers.it("requires a process, an element and a listener", function()
		with_observer(function(f)
			for _, args in ipairs({ { "1", {}, f.listener }, { 1, nil, f.listener }, { 1, {}, "x" } }) do
				helpers.assert_eq(pcall(f.observer.watch, args[1], args[2], args[3]), false)
			end
			helpers.assert_eq(#f.observers, 0)
		end)
	end)

	helpers.it("keeps the observer of the same field and takes the new listener", function()
		with_observer(function(f)
			f.watch()
			local second = 0
			helpers.assert_eq(f.observer.watch(1, f.element, function() second = second + 1 end), true)
			helpers.assert_eq(#f.observers, 1)
			f.observers[1].notify()
			f.timers[1].fn()
			helpers.assert_eq(second, 1)
			helpers.assert_eq(f.moves, {})
		end)
	end)

	helpers.it("replaces it for another pid or another field", function()
		with_observer(function(f)
			f.watch(1)
			f.watch(2)
			f.watch(2, {})
			helpers.assert_eq(#f.observers, 3)
			helpers.assert_eq(f.observers[1].stops, 1)
			helpers.assert_eq(f.observers[2].stops, 1)
		end)
	end)
end)

helpers.describe("caret observer: refusals and debt", function()
	local refusals = { { "a refused creation", { new = "no" } }, { "a refused notification", { watch = "no" } },
		{ "an observer that does not start", { dead = true } } }
	for _, case in ipairs(refusals) do
		helpers.it("remembers the field after " .. case[1], function()
			with_observer(function(f)
				f.plan = case[2]
				helpers.assert_eq(f.watch(1), false)
				helpers.assert_nil(f.observer.watched_pid())
				helpers.assert_eq(f.unanswered, {})
				helpers.assert_eq(f.errors, 0)
				f.plan = {}
				local made = #f.observers
				helpers.assert_eq(f.watch(1), false)
				helpers.assert_eq(#f.observers, made)
				helpers.assert_eq(f.watch(2), true, "another application is asked")
				f.watch(1, {})
				helpers.assert_eq(f.observer.watched_pid(), 1, "another field is asked")
				helpers.assert_eq(f.watch(1), true, "a success forgets the refusal")
			end)
		end)
	end

	helpers.it("marks an application that left the registration unanswered", function()
		with_observer(function(f)
			f.plan.watch = "AX: " .. UNANSWERED
			f.watch(9)
			helpers.assert_eq(f.unanswered, { 9 })
		end)
	end)

	helpers.it("retries a refused observer it could not stop before starting another", function()
		with_observer(function(f)
			f.plan = { watch = "no", stop = "refuse" }
			f.watch(1)
			helpers.assert_eq(f.errors, 1)
			f.plan = { stop = "raise" }
			helpers.assert_eq(f.watch(2), false)
			helpers.assert_eq(#f.observers, 1)
			f.plan = {}
			helpers.assert_eq(f.watch(2), true)
			helpers.assert_eq(f.observers[1].stops, 3)
		end)
	end)

	helpers.it("stop() answers false while the native observer refuses, then true", function()
		with_observer(function(f)
			helpers.assert_eq(f.observer.stop(), true)
			f.watch(1)
			f.plan.stop = "refuse"
			helpers.assert_eq(f.observer.stop(), false)
			helpers.assert_eq(f.errors, 1)
			helpers.assert_nil(f.observer.watched_pid())
			helpers.assert_eq(f.observer.stop(), false)
			f.plan = {}
			helpers.assert_eq(f.observer.stop(), true)
			helpers.assert_eq(f.observers[1].stops, 3)
		end)
	end)
end)

helpers.describe("caret observer: moves", function()
	helpers.it("runs the first move on the next turn, later ones at the bounded rate", function()
		with_observer(function(f)
			f.watch(3)
			f.observers[1].notify()
			f.observers[1].notify()
			helpers.assert_eq(#f.timers, 1)
			helpers.assert_eq(f.timers[1].delay, 0)
			helpers.assert_eq(f.moves, {})
			f.timers[1].fn()
			helpers.assert_eq(#f.moves, 1)
			helpers.assert_eq(f.moves[1][1], 3)
			helpers.assert_true(rawequal(f.moves[1][2], f.element))
			for index, case in ipairs({ { 10, 0.03 }, { 40, 0 }, { 100, 0 } }) do
				f.now = f.now + case[1]
				f.observers[1].notify()
				helpers.assert_eq(f.timers[index + 1].delay, case[2], case[1] .. " ms after the last move")
				f.timers[index + 1].fn()
			end
		end)
	end)

	helpers.it("ignores a late notification of a replaced observer", function()
		with_observer(function(f)
			f.watch(1)
			f.watch(2)
			f.observers[1].notify()
			helpers.assert_eq(#f.timers, 0)
			f.observer.stop()
			f.observers[2].notify()
			helpers.assert_eq(#f.timers, 0)
		end)
	end)

	helpers.it("drops the pending move on stop", function()
		with_observer(function(f)
			f.watch(1)
			f.observers[1].notify()
			f.observer.stop()
			helpers.assert_eq(f.timers[1].stopped, true)
			f.timers[1].fn()
			helpers.assert_eq(f.moves, {})
		end)
	end)

	helpers.it("logs a raising listener and keeps following", function()
		with_observer(function(f)
			f.observer.watch(1, f.element, function() error("listener") end)
			f.observers[1].notify()
			f.timers[1].fn()
			helpers.assert_eq(f.errors, 1)
			f.observers[1].notify()
			helpers.assert_eq(#f.timers, 2)
		end)
	end)
end)

helpers.describe("caret observer: release", function()
	helpers.it("stops the watch when no tooltip returns, keeping it until then", function()
		with_observer(function(f)
			f.watch(1)
			f.observers[1].notify()
			f.observer.idle()
			f.observer.idle()
			helpers.assert_eq(f.timers[1].stopped, true, "no move is drawn while nothing is on screen")
			helpers.assert_eq(#f.timers, 2, "one release timer")
			helpers.assert_eq(f.timers[2].delay, 30)
			helpers.assert_eq(f.observer.watched_pid(), 1)
			f.observers[1].notify()
			helpers.assert_eq(#f.timers, 3, "a later move is scheduled again")
			f.timers[2].fn()
			helpers.assert_nil(f.observer.watched_pid())
			helpers.assert_eq(f.observers[1].stops, 1)
			f.watch(1)
			f.observer.idle()
			helpers.assert_eq(f.timers[#f.timers].delay, 30, "a new release timer after the first fired")
		end)
	end)

	helpers.it("cancels the release when a tooltip comes back", function()
		with_observer(function(f)
			f.watch(1)
			f.observer.idle()
			f.watch(1)
			helpers.assert_eq(f.timers[1].stopped, true)
			f.observer.idle()
			helpers.assert_eq(#f.timers, 2)
			f.observer.stop()
			helpers.assert_eq(f.timers[2].stopped, true)
		end)
	end)

	helpers.it("arms no release without a watch", function()
		with_observer(function(f)
			f.observer.idle()
			helpers.assert_eq(#f.timers, 0)
		end)
	end)
end)

return true
