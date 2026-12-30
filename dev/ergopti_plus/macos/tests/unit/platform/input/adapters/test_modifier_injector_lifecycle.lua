--- tests/unit/platform/input/adapters/test_modifier_injector_lifecycle.lua

--- ==============================================================================
--- MODULE: Modifier Injector Lifecycle
--- DESCRIPTION:
--- Arming succeeds only with a tap macOS confirms, and disarming only once that
--- tap is confirmed disabled. A tap that refuses to stop is kept for a retry, is
--- silent, and forbids a second one.
--- ==============================================================================

local helpers = require("tests.helpers")
local EventTap = require("tests.support.platform.input_adapters_eventtap")
local Injector = require("tests.support.platform.input_adapters_injector")

local with_injector, key = Injector.with_injector, Injector.key

helpers.describe("modifier injector: the flags it refuses", function()
	for _, case in ipairs({
		{ nil, "no flags" }, { "cmd", "a name" }, { {}, "an empty set" }, { { cmd = false }, "a set of false flags" },
	}) do
		helpers.it("arms nothing for " .. case[2], function()
			with_injector(function(world)
				helpers.assert_eq(world.injector.arm(case[1]), false)
				helpers.assert_eq(#world.eventtap.taps, 0)
				helpers.assert_eq(world.injector.is_armed(), false)
				helpers.assert_eq(world.logger.count("error"), 1)
			end)
		end)
	end
end)

--- Arms over a broken tap, checks the refusal, then arms over a healthy one.
--- @param hooks table<string, function> Steps that refuse.
--- @param cause string What the report must name.
local function check_refused_arm(hooks, cause)
	with_injector(function(world)
		world.eventtap.hooks = hooks
		helpers.assert_eq(world.injector.arm({ cmd = true }), false)
		helpers.assert_eq(world.injector.is_armed(), false)
		helpers.assert_true(world.logger.count("error", cause) >= 1, "the report names the cause: " .. cause)
		for _, tap in ipairs(world.eventtap.taps) do
			local event = key()
			helpers.assert_eq(tap.handler(event), false, "a refused tap lets the key pass")
			helpers.assert_eq(event.writes, 0, "a refused tap changes nothing")
		end
		world.eventtap.hooks = {}
		helpers.assert_eq(world.injector.arm({ ctrl = true }), true)
		local event = key()
		world.eventtap.taps[#world.eventtap.taps].handler(event)
		helpers.assert_eq(event.flags, { ctrl = true }, "a refused arm leaves no flag behind")
	end)
end

helpers.describe("modifier injector: a tap that does not start", function()
	helpers.it("refuses when macOS makes no tap", function()
		check_refused_arm({ new = EventTap.REFUSALS.raises }, "native eventtap raised")
		check_refused_arm({ new = EventTap.REFUSALS.answers_nothing }, "no handle")
		check_refused_arm({ new = EventTap.REFUSALS.answers_false }, "no handle")
	end)

	helpers.it("refuses when the start is not acknowledged, even on an enabled tap", function()
		for name, cause in pairs({
			raises = "native eventtap raised", answers_nothing = "returned nil", answers_false = "returned false",
		}) do
			check_refused_arm({ start = function(tap)
				tap.enabled = true
				return EventTap.REFUSALS[name]()
			end }, cause)
		end
	end)

	helpers.it("refuses when the tap is not proven enabled", function()
		check_refused_arm({ start = function(tap) return tap end }, "disabled")
		check_refused_arm({ isEnabled = function(tap)
			if tap.enabled then error("state raised") end
			return false
		end }, "state raised")
	end)

	helpers.it("releases the tap that did not start", function()
		with_injector(function(world)
			world.eventtap.hooks.start = function(tap) tap.enabled = true; return nil end
			world.injector.arm({ cmd = true })
			helpers.assert_eq(world.eventtap.taps[1].calls.stop, 1)
			helpers.assert_eq(world.eventtap.taps[1].enabled, false)
			helpers.assert_eq(world.injector.disarm(), true)
			helpers.assert_eq(world.eventtap.taps[1].calls.stop, 1, "nothing is left to stop")
		end)
	end)

	helpers.it("refuses without the Accessibility permission, and works after the grant", function()
		with_injector(function(world)
			local gate = require("keyboard.adapters.event_tap_gate")
			gate.close("test")
			local withheld, armed = world.injector.arm({ cmd = true }), world.injector.is_armed()
			gate.open("test")
			helpers.assert_eq({ withheld, armed }, { false, false }, "one key's flags are not kept for later")
			helpers.assert_eq(world.eventtap.taps[1].enabled, false, "the grant does not start the refused tap")
			helpers.assert_eq(world.injector.arm({ cmd = true }), true)
		end)
	end)

	helpers.it("ignores a key delivered while the tap starts", function()
		with_injector(function(world)
			local early = key()
			world.eventtap.hooks.start = function(tap)
				tap.enabled = true
				tap.handler(early)
				return tap
			end
			helpers.assert_eq(world.injector.arm({ cmd = true }), true)
			helpers.assert_eq(early.writes, 0)
			helpers.assert_eq(world.injector.is_armed(), true)
		end)
	end)

	helpers.it("does not arm a tap disarmed while it started", function()
		with_injector(function(world)
			world.eventtap.hooks.start = function(tap)
				helpers.assert_eq(world.injector.disarm(), true)
				tap.enabled = true
				return tap
			end
			helpers.assert_eq(world.injector.arm({ cmd = true }), false)
			helpers.assert_eq(world.injector.is_armed(), false)
			helpers.assert_eq(world.eventtap.taps[1].calls.stop, 1, "a released tap is not touched again")
		end)
	end)
end)

--- Arms, breaks the tap, and checks that it is kept until its stop is proven.
--- @param cause string What the report must name.
--- @param break_tap function Receives the eventtap and the tap; answers the repair.
local function check_retained(cause, break_tap)
	with_injector(function(world)
		world.injector.arm({ cmd = true })
		local tap = world.eventtap.taps[1]
		local repair = break_tap(world.eventtap, tap)
		helpers.assert_eq(world.injector.disarm(), false)
		helpers.assert_eq(world.logger.count("error", cause), 1, "the report names the cause: " .. cause)
		helpers.assert_eq(world.injector.is_armed(), false)
		local event = key()
		tap.handler(event)
		helpers.assert_eq(event.writes, 0, "a kept tap is silent")
		helpers.assert_eq(world.injector.arm({ ctrl = true }), false, "no second tap while the first may be live")
		helpers.assert_eq(world.logger.count("error", "refusing a successor arm"), 1)
		helpers.assert_eq(#world.eventtap.taps, 1)
		helpers.assert_eq(world.injector.is_armed(), false)
		repair()
		helpers.assert_eq(world.injector.arm({ ctrl = true }), true, "the same tap was released first")
		helpers.assert_eq(tap.enabled, false)
		helpers.assert_eq(#world.eventtap.taps, 2)
		world.eventtap.taps[2].handler(event)
		helpers.assert_eq(event.flags, { ctrl = true })
	end)
end

helpers.describe("modifier injector: a tap that does not stop", function()
	helpers.it("has nothing to disarm before an arm", function()
		with_injector(function(world)
			helpers.assert_eq(world.injector.disarm(), true)
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)

	helpers.it("disarms once and touches the tap no more", function()
		with_injector(function(world)
			world.injector.arm({ cmd = true })
			helpers.assert_eq(world.injector.disarm(), true)
			helpers.assert_eq(world.injector.disarm(), true)
			helpers.assert_eq(world.eventtap.taps[1].calls.stop, 1)
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)

	for name, cause in pairs({
		raises = "native eventtap raised", answers_nothing = "returned nil", answers_false = "returned false",
	}) do
		helpers.it("keeps a tap whose stop " .. name, function()
			check_retained(cause, function(eventtap)
				eventtap.hooks.stop = function(tap)
					tap.enabled = false
					return EventTap.REFUSALS[name]()
				end
				return function() eventtap.hooks.stop = nil end
			end)
		end)
	end

	helpers.it("keeps a tap that stays enabled", function()
		check_retained("enabled", function(eventtap)
			eventtap.hooks.stop = function(tap) return tap end
			return function() eventtap.hooks.stop = nil end
		end)
	end)

	helpers.it("keeps a tap whose state cannot be read", function()
		check_retained("native eventtap raised", function(eventtap)
			eventtap.hooks.isEnabled = EventTap.REFUSALS.raises
			return function() eventtap.hooks.isEnabled = nil end
		end)
		check_retained("enabled", function(eventtap)
			eventtap.hooks.isEnabled = EventTap.REFUSALS.answers_nothing
			return function() eventtap.hooks.isEnabled = nil end
		end)
	end)
end)

helpers.describe("modifier injector: a tap that cannot be driven", function()
	for method, cause in pairs({ stop = "stop is unavailable", isEnabled = "isEnabled is unavailable" }) do
		helpers.it("keeps a tap that lost its " .. method .. " method", function()
			check_retained(cause, function(_, tap)
				local native = tap[method]
				tap[method] = nil
				return function() tap[method] = native end
			end)
		end)
	end

	helpers.it("keeps a tap whose very handle raises", function()
		check_retained("stop is unavailable", function(_, tap)
			local native = tap.stop
			tap.stop = nil
			setmetatable(tap, { __index = function(_, name) error("dead handle: " .. name) end })
			return function() setmetatable(tap, nil); tap.stop = native end
		end)
	end)

	helpers.it("refuses a new arm on a disabled tap it cannot release", function()
		with_injector(function(world)
			world.injector.arm({ cmd = true })
			world.eventtap.taps[1].enabled = false
			world.eventtap.hooks.stop = EventTap.REFUSALS.answers_nothing
			helpers.assert_eq(world.injector.arm({ ctrl = true }), false)
			helpers.assert_eq(world.logger.count("error", "could not be released"), 1)
			helpers.assert_eq(world.injector.is_armed(), false)
			helpers.assert_eq(#world.eventtap.taps, 1)
		end)
	end)

	helpers.it("names the state query a starting tap does not have", function()
		with_injector(function(world)
			world.eventtap.hooks.start = function(tap)
				tap.enabled, tap.isEnabled = true, nil
				return tap
			end
			helpers.assert_eq(world.injector.arm({ cmd = true }), false)
			local named = 0
			for _, line in ipairs(world.logger.lines) do
				if line.text:find("did not commit", 1, true) and line.text:find("isEnabled is unavailable", 1, true) then
					named = named + 1
				end
			end
			helpers.assert_eq(named, 1, "the refused start gives its cause")
		end)
	end)
end)

helpers.describe("modifier injector: a successor armed inside a native step", function()
	helpers.it("keeps the arm made while the former tap stopped", function()
		with_injector(function(world)
			world.injector.arm({ cmd = true })
			world.eventtap.hooks.stop = function(tap)
				world.eventtap.hooks.stop, tap.enabled = nil, false
				helpers.assert_eq(world.injector.arm({ ctrl = true }), true)
				return tap
			end
			helpers.assert_eq(world.injector.disarm(), true)
			helpers.assert_eq(world.injector.is_armed(), true, "the successor is not forgotten")
			helpers.assert_eq(world.eventtap.taps[2].enabled, true)
		end)
	end)

	helpers.it("keeps the arm made while its own tap started", function()
		with_injector(function(world)
			world.eventtap.hooks.start = function(tap)
				world.eventtap.hooks.start = nil
				world.injector.disarm()
				helpers.assert_eq(world.injector.arm({ ctrl = true }), true)
				tap.enabled = true
				return tap
			end
			helpers.assert_eq(world.injector.arm({ cmd = true }), false, "the outer arm lost its tap")
			helpers.assert_eq(world.injector.is_armed(), true)
			helpers.assert_eq(world.eventtap.taps[2].enabled, true, "the successor stays live")
		end)
	end)
end)

--- Whether the garbage collector can take back a policy after a step.
local function forgets(prepare, step)
	local forgotten
	with_injector(function(world)
		local held = setmetatable({}, { __mode = "v" })
		prepare(world)
		do
			local payload = {}
			held.policy = function() return payload end
			world.injector.arm({ cmd = true }, held.policy)
		end
		step(world)
		collectgarbage()
		collectgarbage()
		forgotten = held.policy == nil
	end)
	return forgotten
end

helpers.describe("modifier injector: the policy it no longer needs", function()
	helpers.it("holds the policy of a live arm, and lets it go once disarmed", function()
		helpers.assert_eq(forgets(function() end, function() end), false)
		helpers.assert_eq(forgets(function() end, function(world) world.injector.disarm() end), true)
	end)

	helpers.it("lets the policy of a refused arm go", function()
		for _, refusal in pairs(EventTap.REFUSALS) do
			helpers.assert_eq(forgets(function(world) world.eventtap.hooks.new = refusal end, function() end), true)
		end
	end)
end)
