--- tests/unit/platform/input/keyboard_hook/dispatch/test_one_shot_retry.lua

--- ==============================================================================
--- MODULE: A One-Shot Arm Refused, Then Asked Again
--- DESCRIPTION:
--- The lease a combination's action holds may try to arm Shift until one try is
--- accepted: a refused try answers so and spends nothing, a try from inside
--- another one is refused, and the engine's own check follows the guard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, ARM = 30, "one_shot_shift"

--- Runs `act(session, lease)` inside the action of a combination on A, then
--- `after(session)` while the capture still runs.
local function in_action(before, act, after)
	local session, ran = nil, false
	local engine = Engines.new({ process = function(_, code, value)
		if code ~= A or value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end })
	local failure
	Dispatch.session({ engine = engine, before = function(s) session = s; before(s) end, on_tap = function()
		local ok, err = pcall(act, session, session.hook.capture_input_owner())
		ran, failure = true, not ok and err or nil
	end }, function(s)
		s.type({ A, 1, 5000 })
		if after then after(s) end
	end)
	assert(ran, "the action ran")
	if failure then error(failure, 0) end
end

helpers.describe("one-shot lease: trying again", function()
	helpers.it("is refused while the issuer refuses or fails, then accepted once", function()
		local tries = 0
		in_action(function(s)
			s.on.issuer.arm_one_shot = function(base, ...)
				tries = tries + 1
				if tries == 1 then return false end
				if tries == 2 then error("the issuer failed") end
				if tries == 3 then return "armed" end
				return base(...)
			end
		end, function(s, lease)
			for try = 1, 3 do
				assert_eq(s.hook.arm_one_shot(lease), false, "try " .. try)
				assert_eq(s.hook.input_owner_current(lease), true, "a refused try spends nothing")
			end
			assert_eq(s.hook.arm_one_shot(lease), true)
			assert_eq({ s.hook.arm_one_shot(lease), tries }, { false, 4 }, "and one arm is all it gives")
		end)
	end)

	helpers.it("is refused from inside another try", function()
		local inside, asked
		in_action(function(s)
			s.on.issuer.arm_one_shot = function(base, ...)
				if asked then return base(...) end
				asked = true
				inside = s.hook.arm_one_shot(s.lease)
				return base(...)
			end
		end, function(s, lease)
			s.lease = lease
			assert_eq(s.hook.arm_one_shot(lease), true)
		end)
		assert_eq(inside, false)
	end)

	helpers.it("lets the engine see at once that the guard refuses", function()
		local allowed = true
		in_action(function(s)
			s.on.issuer.capture_input_guard = function() return function() return allowed end end
		end, function(s, lease)
			assert_eq(s.hook.arm_one_shot(lease), true)
			assert_eq(s.armed.current(), true)
			allowed = false
			assert_eq(s.armed.current(), false)
		end)
	end)
end)

helpers.describe("one-shot lease: an issuer that guards nothing", function()
	helpers.it("gives no lease at all", function()
		for name, guard in pairs({ none = function() return nil end, ["not a function"] = function() return true end,
			failed = function() error("the issuer failed") end }) do
			in_action(function(s) s.on.issuer.capture_input_guard = guard end, function(_, lease) assert_eq(lease, nil, name) end)
		end
	end)
end)

helpers.describe("one-shot lease: outside its action", function()
	helpers.it("asks the engine for nothing once the action is over", function()
		local lease
		in_action(function() end, function(_, granted) lease = granted end, function(s)
			assert(s.hook.isRunning())
			assert_eq({ s.hook.arm_one_shot(lease), s.armed == nil, s.cleared == nil }, { false, true, true })
		end)
	end)

	helpers.it("takes the arm back when the engine was replaced while it was published", function()
		in_action(function(s)
			s.on.issuer.arm_one_shot = function(base, ...)
				local published = base(...)
				assert(s.hook.set_remapper(Engines.new()))
				return published
			end
		end, function(s, lease)
			assert_eq({ s.hook.arm_one_shot(lease), s.cleared }, { false, 1 })
			assert_eq(s.hook.input_owner_current(lease), false)
		end)
	end)
end)
