--- tests/unit/shortcuts/adapters/test_physical_observation_clock_binding.lua

--- ==============================================================================
--- MODULE: Observation clock binding (macOS)
--- DESCRIPTION:
--- The physical history reads one host clock. Unbound, it reads the live API;
--- bound, it reads the exact API captured at binding time, refuses any swap,
--- reentry or unusable sample, and frees the binding only once it is retired.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "shortcuts.adapters.physical_observation_clock"

--- Loads a clock over a modeled hs, runs the body, then puts hs and cache back.
local function with_clock(body, native)
	local previous, loaded = rawget(_G, "hs"), package.loaded[NAME]
	local ticks = { value = 100 }
	if native == nil then native = { timer = { absoluteTime = function() return ticks.value end } } end
	rawset(_G, "hs", native or nil)
	package.loaded[NAME] = nil
	local ok, reason = pcall(function() body(require(NAME), ticks, native) end)
	package.loaded[NAME] = loaded
	rawset(_G, "hs", previous)
	if not ok then error(reason, 0) end
end

--- Asserts that a call raises with a message.
local function raises(operation, message)
	local ok, reason = pcall(operation)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(reason):find(message, 1, true) ~= nil, tostring(reason))
end

--- A bound clock and its token.
local function bound(Clock)
	local owner = {}
	local capability, reason = Clock.bind_history_scope(owner)
	helpers.assert_eq(reason, nil)
	return capability, owner, capability.identity(owner)
end

helpers.describe("observation clock: unbound reads", function()
	helpers.it("(clock-unbound) reads the live nanoseconds, zero included", function()
		with_clock(function(Clock, ticks)
			helpers.assert_eq(Clock.now(), 100)
			ticks.value = 0
			helpers.assert_eq(Clock.now(), 0)
		end)
	end)

	helpers.it("(clock-unbound) refuses a sample that is no whole nanosecond count", function()
		with_clock(function(Clock, ticks)
			for _, value in ipairs({ -1, 2.0, "3", false }) do
				ticks.value = value or nil
				raises(Clock.now, "Invalid native observation clock representation")
			end
		end)
	end)

	helpers.it("(clock-unbound) refuses a missing host clock", function()
		for _, native in ipairs({ false, {}, { timer = {} }, { timer = { absoluteTime = 3 } } }) do
			with_clock(function(Clock)
				raises(Clock.now, "Missing native observation clock")
			end, native)
		end
	end)

	helpers.it("(clock-unbound) refuses binding from inside a read, and allows it after a failed one", function()
		local inner
		local Clock_under_test
		local fail = false
		with_clock(function(Clock)
			Clock_under_test = Clock
			helpers.assert_eq(Clock.now(), 7)
			helpers.assert_eq(inner, { nil, "clock_getter_inflight" })
			fail = true
			raises(Clock.now, "host clock refused")
			fail = false
			helpers.assert_true(Clock.bind_history_scope({}) ~= nil)
		end, { timer = { absoluteTime = function()
			if fail then error("host clock refused") end
			inner = inner or { Clock_under_test.bind_history_scope({}) }
			return 7
		end } })
	end)
end)

helpers.describe("observation clock: acquiring a binding", function()
	helpers.it("(clock-binding) requires an owner object", function()
		with_clock(function(Clock)
			raises(function() Clock.bind_history_scope("owner") end, "Invalid observation clock owner")
		end)
	end)

	helpers.it("(clock-binding) is unavailable without a host getter", function()
		for _, native in ipairs({ false, {}, { timer = {} }, { timer = { absoluteTime = "x" } } }) do
			with_clock(function(Clock)
				helpers.assert_eq({ Clock.bind_history_scope({}) }, { nil, "clock_binding_unavailable" })
			end, native)
		end
	end)

	helpers.it("(clock-binding) admits one subscriber until the first has detached", function()
		with_clock(function(Clock)
			local first, owner, token = bound(Clock)
			helpers.assert_eq({ Clock.bind_history_scope({}) }, { nil, "clock_subscription_busy" })
			helpers.assert_eq(first.detach(owner, token), true)
			local second = bound(Clock)
			helpers.assert_true(second ~= first)
			helpers.assert_eq({ Clock.bind_history_scope({}) }, { nil, "clock_subscription_busy" })
		end)
	end)

	helpers.it("(clock-binding) keeps identity and current to the exact owner and token", function()
		with_clock(function(Clock)
			local clock, owner, token = bound(Clock)
			helpers.assert_true(type(token) == "table")
			helpers.assert_eq(clock.identity({}), nil)
			helpers.assert_eq(clock.current(owner, token), true)
			helpers.assert_eq(clock.current({}, token), false)
			helpers.assert_eq(clock.current(owner, {}), false)
			helpers.assert_eq(clock.detach({}, token), false)
			helpers.assert_eq(clock.detach(owner, {}), false)
			helpers.assert_eq(clock.retired(owner, token), false)
			helpers.assert_eq(clock.current(owner, token), true)
		end)
	end)

	helpers.it("(clock-binding) tells the exact owner once its subscription is retired", function()
		with_clock(function(Clock)
			local clock, owner, token = bound(Clock)
			local told = 0
			helpers.assert_eq(clock.on_retired({}, token, function() told = told + 1 end), false)
			helpers.assert_eq(clock.on_retired(owner, token, function() told = told + 1 end), true)
			helpers.assert_eq(told, 0)
			helpers.assert_eq(clock.detach(owner, token), true)
			helpers.assert_eq(told, 1)
			helpers.assert_eq(clock.retired(owner, token), true)
		end)
	end)
end)

helpers.describe("observation clock: bound reads", function()
	helpers.it("(clock-read) returns the captured getter's sample to the exact owner", function()
		with_clock(function(Clock, ticks)
			local clock, owner, token = bound(Clock)
			ticks.value = 250
			helpers.assert_eq(clock.read(owner, token), 250)
			helpers.assert_eq(Clock.now(), 250)
			helpers.assert_eq({ clock.read({}, token) }, { nil, "clock_identity_refused" })
			helpers.assert_eq({ clock.read(owner, {}) }, { nil, "clock_identity_refused" })
		end)
	end)

	helpers.it("(clock-read) revokes a binding whose host API was swapped, for good", function()
		for _, swap in ipairs({
			function(native) rawset(_G, "hs", { timer = native.timer }) end,
			function(native) native.timer = { absoluteTime = native.timer.absoluteTime } end,
			function(native) native.timer.absoluteTime = function() return 1 end end,
		}) do
			with_clock(function(Clock, _, native)
				local clock, owner, token = bound(Clock)
				local timer, getter, root = native.timer, native.timer.absoluteTime, rawget(_G, "hs")
				swap(native)
				helpers.assert_eq(clock.current(owner, token), false)
				rawset(_G, "hs", root)
				native.timer, timer.absoluteTime = timer, getter
				helpers.assert_eq(clock.current(owner, token), false)
				helpers.assert_eq({ clock.read(owner, token) }, { nil, "clock_subscription_revoked" })
				raises(Clock.now, "clock_subscription_revoked")
			end)
		end
	end)

	helpers.it("(clock-read) names a swap found by the read itself", function()
		with_clock(function(Clock, _, native)
			local clock, owner, token = bound(Clock)
			local getter = native.timer.absoluteTime
			native.timer.absoluteTime = function() return 1 end
			helpers.assert_eq({ clock.read(owner, token) }, { nil, "clock_binding_changed" })
			native.timer.absoluteTime = getter
			helpers.assert_eq({ clock.read(owner, token) }, { nil, "clock_subscription_revoked" })
		end)
	end)

	helpers.it("(clock-read) goes back to the live clock once its subscription is retired", function()
		with_clock(function(Clock, ticks, native)
			local clock, owner, token = bound(Clock)
			helpers.assert_eq(clock.detach(owner, token), true)
			helpers.assert_eq({ clock.read(owner, token) }, { nil, "clock_subscription_detached" })
			native.timer.absoluteTime = function() return ticks.value + 1 end
			helpers.assert_eq(Clock.now(), 101)
		end)
	end)
end)

--- Runs a read whose getter performs the given step, then reports what it answered.
local function read_with(step, body)
	local state = {}
	with_clock(function(Clock)
		local clock, owner, token = bound(Clock)
		state.clock, state.owner, state.token, state.Clock = clock, owner, token, Clock
		body(state)
	end, { timer = { absoluteTime = function() return step(state) end } })
end

helpers.describe("observation clock: what happens during a read", function()
	helpers.it("(clock-frame) refuses a reentrant read and revokes", function()
		local inner
		read_with(function(state)
			if inner == nil then inner = false; inner = { state.clock.read(state.owner, state.token) } end
			return 5
		end, function(state)
			helpers.assert_eq({ state.clock.read(state.owner, state.token) }, { nil, "clock_subscription_revoked" })
			helpers.assert_eq(inner, { nil, "clock_reentrant_read" })
		end)
	end)

	helpers.it("(clock-frame) refuses a sample when the API changed or detached meanwhile", function()
		local native_getter
		read_with(function()
			rawset(_G, "hs", { timer = { absoluteTime = native_getter } })
			return 5
		end, function(state)
			helpers.assert_eq({ state.clock.read(state.owner, state.token) }, { nil, "clock_binding_changed" })
		end)
		read_with(function(state)
			state.detached = state.clock.detach(state.owner, state.token)
			state.retired_inside = state.clock.retired(state.owner, state.token)
			return 5
		end, function(state)
			helpers.assert_eq({ state.clock.read(state.owner, state.token) }, { nil, "clock_subscription_detached" })
			helpers.assert_eq({ state.detached, state.retired_inside }, { true, false })
			helpers.assert_eq(state.clock.retired(state.owner, state.token), true)
		end)
	end)

	helpers.it("(clock-frame) stays revoked when the API changed during a read comes back", function()
		local root
		read_with(function()
			root = rawget(_G, "hs")
			rawset(_G, "hs", { timer = {} })
			return 5
		end, function(state)
			helpers.assert_eq({ state.clock.read(state.owner, state.token) }, { nil, "clock_binding_changed" })
			rawset(_G, "hs", root)
			helpers.assert_eq(state.clock.current(state.owner, state.token), false)
			helpers.assert_eq({ state.clock.read(state.owner, state.token) }, { nil, "clock_subscription_revoked" })
		end)
	end)

	helpers.it("(clock-frame) raises the host's own error and an unusable sample, then releases the frame", function()
		local marker = {}
		for _, case in ipairs({
			{ step = function() error(marker, 0) end, check = function(reason) return rawequal(reason, marker) end },
			{ step = function() return -2 end, check = function(reason)
				return tostring(reason):find("Invalid native observation clock representation", 1, true) ~= nil end },
		}) do
			read_with(case.step, function(state)
				local ok, reason = pcall(state.clock.read, state.owner, state.token)
				helpers.assert_eq(ok, false)
				helpers.assert_true(case.check(reason), tostring(reason))
				helpers.assert_eq(state.clock.current(state.owner, state.token), false)
				helpers.assert_eq(state.clock.detach(state.owner, state.token), true)
				helpers.assert_eq(state.clock.retired(state.owner, state.token), true)
				helpers.assert_true(state.Clock.bind_history_scope({}) ~= nil)
			end)
		end
	end)
end)

helpers.describe("observation clock: what a read leaves behind", function()
	helpers.it("(clock-after) re-raises a failure unchanged, unbound or bound", function()
		local answer = function() error("host clock refused", 0) end
		with_clock(function(Clock)
			local ok, reason = pcall(Clock.now)
			helpers.assert_eq({ ok, reason }, { false, "host clock refused" })
			local clock, owner, token = bound(Clock)
			ok, reason = pcall(clock.read, owner, token)
			helpers.assert_eq({ ok, reason }, { false, "host clock refused" })
		end, { timer = { absoluteTime = function() return answer() end } })
		with_clock(function(Clock)
			local clock, owner, token = bound(Clock)
			local ok, reason = pcall(clock.read, owner, token)
			helpers.assert_eq({ ok, reason }, { false, "Invalid native observation clock representation" })
		end, { timer = { absoluteTime = function() return -1 end } })
	end)

	helpers.it("(clock-after) does not call a getter whose binding changed", function()
		local reads = 0
		with_clock(function(Clock, _, native)
			local clock, owner, token = bound(Clock)
			native.timer.absoluteTime = function() return 1 end
			helpers.assert_eq({ clock.read(owner, token) }, { nil, "clock_binding_changed" })
			helpers.assert_eq(reads, 0)
		end, { timer = { absoluteTime = function() reads = reads + 1 return 1 end } })
	end)

	helpers.it("(clock-after) still sees an unbound read in flight after a bound one", function()
		local Subject, inner, probe
		with_clock(function(Clock)
			Subject = Clock
			local clock, owner, token = bound(Clock)
			helpers.assert_eq(clock.read(owner, token), 3)
			helpers.assert_eq(clock.detach(owner, token), true)
			probe = true
			helpers.assert_eq(Clock.now(), 3)
			helpers.assert_eq(inner, { nil, "clock_getter_inflight" })
		end, { timer = { absoluteTime = function()
			if probe then inner = { Subject.bind_history_scope({}) } end
			return 3
		end } })
	end)
end)

helpers.describe("observation clock: repeated unbound reads", function()
	helpers.it("(clock-after) sees a read in flight after earlier reads ended", function()
		local Subject, inner, probe
		with_clock(function(Clock)
			Subject = Clock
			helpers.assert_eq(Clock.now(), 3)
			probe = true
			helpers.assert_eq(Clock.now(), 3)
			helpers.assert_eq(inner, { nil, "clock_getter_inflight" })
		end, { timer = { absoluteTime = function()
			if probe then inner = { Subject.bind_history_scope({}) } end
			return 3
		end } })
	end)

	helpers.it("(clock-after) raises the bare refusal reason once revoked", function()
		with_clock(function(Clock, _, native)
			bound(Clock)
			native.timer.absoluteTime = function() return 1 end
			pcall(Clock.now)
			local ok, reason = pcall(Clock.now)
			helpers.assert_eq({ ok, reason }, { false, "clock_subscription_revoked" })
		end)
	end)
end)
