--- tests/unit/core/events/test_idle_wait_policy.lua

--- ==============================================================================
--- MODULE: Event Loop Idle Wait Policy Tests
--- DESCRIPTION:
--- The length of one idle sleep: short around input or a callback that needs
--- the cadence, long after the quiet delay, and always cut to the first
--- deadline the policy can see. The clock and libuv's handles are given.
--- ==============================================================================

local helpers = require("tests.helpers")
local IdleWait = require("core.events.idle_wait")

local SHORT_MS, QUIET_AFTER_MS, QUIET_MS = 8, 100, 250

--- Builds a policy over a controlled clock.
--- @param options table|nil { luv?, next_after_ms? }
--- @return table policy, table clock
local function policy_with(options)
	local clock = { now = 1000 }
	options = options or {}
	return IdleWait.new({ luv = options.luv, next_after_ms = options.next_after_ms, now_ms = function() return clock.now end,
		short_ms = SHORT_MS, quiet_after_ms = QUIET_AFTER_MS, quiet_ms = QUIET_MS }), clock
end

--- A libuv double listing some handles, each { type, active, due }.
local function libuv(rows)
	return {
		walk = function(visit) for _, row in ipairs(rows) do visit(row) end end,
		handle_get_type = function(handle) return handle[1] end,
		is_active = function(handle) return handle[2] end,
		timer_get_due_in = function(handle) return (assert(handle[3], "only a timer has a deadline")) end,
	}
end

--- The wait of a loop that has been quiet for the whole delay.
--- @param luv table|nil
--- @param deferred table|nil
--- @return number milliseconds
local function quiet_wait(luv, deferred)
	local policy, clock = policy_with({ luv = luv })
	policy.next_ms(false, {})
	clock.now = clock.now + QUIET_AFTER_MS
	return policy.next_ms(false, deferred or {})
end

helpers.describe("idle wait policy", function()
	helpers.it("grows exactly when the quiet delay has passed since the first wait after input", function()
		local policy, clock = policy_with({ luv = libuv({}) })
		local function wait_at(now, cadence)
			clock.now = now
			return policy.next_ms(cadence or false, {})
		end
		helpers.assert_eq({ wait_at(1000), wait_at(1099), wait_at(1100) }, { SHORT_MS, SHORT_MS, QUIET_MS })
		helpers.assert_eq(wait_at(1100, true), SHORT_MS, "a callback that draws on the cadence keeps it")
		helpers.assert_eq(wait_at(1101), QUIET_MS)
		policy.note_input()
		helpers.assert_eq({ wait_at(5000), wait_at(5099), wait_at(5100) }, { SHORT_MS, SHORT_MS, QUIET_MS })
	end)

	helpers.it("cuts a short wait to the scheduler's next one-shot, and leaves libuv's handles unread", function()
		local asked = {}
		local policy = policy_with({ luv = { walk = function() error("too costly at each short wait") end },
			next_after_ms = function(longest) asked[#asked + 1] = longest; return 3 end })
		helpers.assert_eq(policy.next_ms(false, {}), 3)
		helpers.assert_eq(asked, { SHORT_MS })
	end)

	helpers.it("cuts a long wait to the first active libuv timer", function()
		helpers.assert_eq(quiet_wait(libuv({ { "timer", true, 90 }, { "timer", true, 40 }, { "timer", true, 60 } })), 40)
		helpers.assert_eq(quiet_wait(libuv({ { "timer", false, 5 }, { "pipe", true }, { "timer", true, 300 } })), QUIET_MS)
	end)

	helpers.it("keeps the short wait when libuv's timers cannot be read", function()
		helpers.assert_eq(quiet_wait(nil), SHORT_MS)
		helpers.assert_eq(quiet_wait({ walk = function() end }), SHORT_MS)
		local broken = libuv({})
		broken.walk = function() error("walk refused") end
		helpers.assert_eq(quiet_wait(broken), SHORT_MS)
	end)

	helpers.it("cuts either wait to the first deferred callback, rounded up and never below zero", function()
		local policy, clock = policy_with()
		helpers.assert_eq(policy.next_ms(false, { { due_ms = clock.now + 6 }, { due_ms = clock.now + 4 }, { due_ms = clock.now + 5 } }), 4)
		helpers.assert_eq(policy.next_ms(false, { { due_ms = clock.now + 2.2 } }), 3, "waking early would only wait again")
		helpers.assert_eq(policy.next_ms(false, { { due_ms = clock.now } }), 0)
		helpers.assert_eq(policy.next_ms(false, { { due_ms = clock.now - 5 } }), 0)
		helpers.assert_eq(policy.next_ms(false, { { due_ms = clock.now + 500 } }), SHORT_MS)
		helpers.assert_eq(quiet_wait(libuv({}), { { due_ms = 1100 + 70 } }), 70)
	end)
end)
