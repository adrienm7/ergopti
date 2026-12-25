--- tests/unit/platform/focus/secure_field/test_focus_observer.lua

--- ==============================================================================
--- MODULE: Focused Element Observer Ownership Tests
--- DESCRIPTION:
--- The observer is handed over only once it runs. A start that fails leaves
--- either nothing or the observer that could not be stopped, and says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.secure_field_detector"
local METHODS = { "callback", "addWatcher", "start", "stop", "isRunning" }
local object, raises, nothing = World.object, World.raises, World.nothing

--- A native observer that records its calls; answers replace single methods,
--- and a method given as false does not exist.
local function observer_double(answers)
	local state = { stops = 0 }
	local methods = {
		callback = function(self, fn) state.fire = fn; return self end,
		addWatcher = function(self) return self end,
		start = function(self) state.running = true; return self end,
		stop = function(self) state.stops = state.stops + 1; return self end,
		isRunning = function() return state.running == true end,
	}
	for name, answer in pairs(answers or {}) do methods[name] = answer or nil end
	return object(methods), state
end

--- The Accessibility calls that build this observer.
local function native_for(observer)
	return { applicationElementForPID = function() return object({}) end,
		observer = { new = function() return observer end } }
end

--- Runs body over a detector with these Accessibility calls; false removes them.
local function with_detector(axuielement, body)
	World.with_adapter(MODULE, { native = {} }, function(detector, reported, native)
		native.axuielement = axuielement or nil
		body(detector.watchFocusedElementChanges, reported)
	end)
end

--- Asserts that text starts with a reason, before any stack trace.
local function assert_starts(text, reason, promise)
	helpers.assert_eq(tostring(text):sub(1, #reason), reason, promise)
end

helpers.describe("focus observer: what it needs", function()
	helpers.it("builds nothing without a callback, a process or the native calls", function()
		local built = 0
		local complete = { applicationElementForPID = nothing,
			observer = { new = function() built = built + 1 end } }
		local cases = {
			{ complete, 42, nil, "callback", "no callback" }, { complete, nil, nothing, "PID", "no process" },
			{ false, 42, nothing, "API", "no namespace" },
			{ { applicationElementForPID = nothing }, 42, nothing, "API", "no observer namespace" },
			{ { applicationElementForPID = nothing, observer = {} }, 42, nothing, "API", "no constructor" },
			{ { observer = complete.observer }, 42, nothing, "API", "no element lookup" },
		}
		for _, case in ipairs(cases) do
			with_detector(case[1], function(watch)
				local owner, detail, committed = watch(case[2], case[3])
				helpers.assert_nil(owner, case[5] .. ": no observer")
				helpers.assert_contains(detail, case[4], case[5] .. ": the reason")
				helpers.assert_nil(committed, case[5] .. ": nothing to clean up")
			end)
		end
		helpers.assert_eq(built, 0, "no native observer was built")
	end)
end)

helpers.describe("focus observer: a start that succeeds", function()
	helpers.it("hands over the running observer and forwards each change", function()
		local observer, state = observer_double()
		with_detector(native_for(observer), function(watch, reported)
			local changes = 0
			local owner, detail, committed = watch(object({ pid = 42 }), function() changes = changes + 1 end)
			helpers.assert_true(rawequal(owner, observer), "the caller owns the native observer")
			helpers.assert_nil(detail, "no failure")
			helpers.assert_eq(committed, true, "it is committed")
			state.fire(); state.fire()
			helpers.assert_eq(changes, 2, "each change is forwarded")
			helpers.assert_eq(state.stops, 0, "a running observer is left running")
			helpers.assert_eq(reported(), {}, "nothing to report")
		end)
	end)

	helpers.it("ignores a change delivered before the caller owns the observer", function()
		local observer, state
		observer, state = observer_double({ start = function(self) state.running = true; state.fire(); return self end })
		with_detector(native_for(observer), function(watch)
			local changes = 0
			local owner = watch(42, function() changes = changes + 1 end)
			helpers.assert_eq(changes, 0, "nobody owned the observer yet")
			helpers.assert_true(rawequal(owner, observer), "it still starts")
		end)
	end)

	helpers.it("reports a callback that raises without letting it reach the system", function()
		local observer, state = observer_double()
		with_detector(native_for(observer), function(watch, reported)
			watch(42, raises)
			helpers.assert_eq(pcall(state.fire), true, "the system sees no error")
			helpers.assert_eq(reported(), { "error " .. MODULE }, "the failure is reported")
		end)
	end)
end)

helpers.describe("focus observer: a start that fails", function()
	--- Watches with one observer and asserts that nothing is handed over.
	local function assert_refused(axuielement, reason, promise)
		with_detector(axuielement, function(watch)
			local owner, detail, committed = watch(42, nothing)
			helpers.assert_nil(owner, promise .. ": no observer is handed over")
			assert_starts(detail, reason, promise .. ": the reason comes first")
			helpers.assert_eq(committed, false, promise .. ": it is not committed")
		end)
	end

	helpers.it("names the method an observer lacks", function()
		for _, method in ipairs(METHODS) do
			local observer = observer_double({ [method] = false })
			assert_refused(native_for(observer), "Accessibility observer does not implement " .. method, method)
		end
	end)

	helpers.it("names what the system did not build", function()
		assert_refused(native_for(nil), "Accessibility observer construction returned nil", "no observer")
		local observer, state = observer_double()
		local native = native_for(observer)
		native.applicationElementForPID = nothing
		assert_refused(native, "Accessibility application element is unavailable", "no application element")
		helpers.assert_eq(state.stops, 1, "the built observer is stopped")
	end)

	helpers.it("stops an observer that does not run", function()
		local observer, state = observer_double({ start = function(self) return self end })
		assert_refused(native_for(observer), "Accessibility observer did not start", "an idle observer")
		helpers.assert_eq(state.stops, 1, "stopped once")
	end)

	helpers.it("hands back the observer it could not stop, with both reasons", function()
		for _, case in ipairs({ { raises, "native refusal" }, { function() return false end, "false" } }) do
			local observer = observer_double({ start = raises, stop = case[1] })
			with_detector(native_for(observer), function(watch)
				local owner, detail, committed = watch(42, nothing)
				helpers.assert_true(rawequal(owner, observer), "the caller must finish the cleanup")
				helpers.assert_eq(committed, false, "it is a debt, not a watcher")
				assert_starts(detail, "native refusal", "why it did not start")
				helpers.assert_contains(detail, "; Accessibility observer cleanup failed: " .. case[2], "why it did not stop")
			end)
		end
	end)
end)
