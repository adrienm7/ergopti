--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_fence.lua

--- ==============================================================================
--- MODULE: Fencing A Poisoned Karabiner Lease
--- DESCRIPTION:
--- A writer that hung may still change Karabiner after it was told to stop, so its
--- exact lease must end. The waiting callbacks learn the outcome once: fenced, or
--- the reason why no fence could be had after three attempts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local with_bridge = Fixture.with_bridge
local STOP = "stop variable-writer-poison:writer-timeout"
local FENCED = "settled first false writer-fenced r2"
local FAILED = "settled first false writer-fence-failed r2"

local function retrying(attempt)
	return ("warn: Retrying exact Karabiner writer fence for A in 0.25 s (attempt %d/3)."):format(attempt)
end

--- Runs a scenario on a lease whose first writer is about to time out as timer 1.
local function with_hung_writer(scenario)
	with_bridge(function(bridge, world)
		bridge.set("capsword", 1, world.settles("first"))
		world.forget()
		scenario(bridge, world)
	end)
end

--- Times the writer out and forgets the poison itself, common to every case.
--- @return table effects, table lines What followed the announcement of the poison.
local function time_out(world)
	world.deliver(1)
	local effects, lines = world.take("effects"), world.take("lines")
	helpers.assert_eq(table.move(effects, 1, 3, 1, {}), { "cancel 1", "terminate 1", "recover A writer-timeout" })
	helpers.assert_eq(#lines >= 2, true)
	return table.move(effects, 4, #effects, 1, {}), table.move(lines, 3, #lines, 1, {})
end





-- =================================
-- =================================
-- ======= 1/ Stop Requested =======
-- =================================
-- =================================

helpers.describe("karabiner variables: the fence of a poisoned lease", function()
	helpers.it("settles on the accepted stop and logs its completion", function()
		with_hung_writer(function(_, world)
			helpers.assert_eq({ time_out(world) }, { { STOP, FENCED }, {} })
			world.stops[1](true, "stopped")
			helpers.assert_eq(world.take("lines"), { "info: Poisoned Karabiner writer lease A fenced." })
			helpers.assert_eq(world.take("effects"), {})
		end)
	end)

	helpers.it("asks again when the accepted stop later fails", function()
		with_hung_writer(function(_, world)
			time_out(world)
			world.stops[1](false, "worker silent")
			helpers.assert_eq(world.take("effects"), { "arm 2 for 0.25 s" })
			helpers.assert_eq(world.take("lines"),
				{ "error: Poisoned Karabiner writer lease A fence failed: worker silent", retrying(2) })
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { STOP })
			world.stops[2](false, "worker silent")
			world.deliver(3)
			world.forget()
			world.stops[3](false, "worker silent")
			helpers.assert_eq(world.take("lines"), {
				"error: Poisoned Karabiner writer lease A fence failed: worker silent",
				"error: Exact Karabiner writer fence exhausted 3 attempts for A.",
			})
			helpers.assert_eq(world.take("effects"), {})
		end)
	end)

	helpers.it("cancels the retry that a late completion makes useless", function()
		with_hung_writer(function(_, world)
			time_out(world)
			world.stops[1](false, "worker silent")
			world.forget()
			world.stops[1](true, "stopped")
			helpers.assert_eq(world.take("effects"), { "cancel 2" })
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), {})
			helpers.assert_eq(#world.stops, 1)
		end)
	end)

	helpers.it("arms one retry for two failures", function()
		with_hung_writer(function(_, world)
			time_out(world)
			world.stops[1](false, "worker silent")
			world.stops[1](false, "worker silent")
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	helpers.it("contains a stop reason that cannot be printed", function()
		with_hung_writer(function(_, world)
			time_out(world)
			world.stops[1](false, setmetatable({}, { __tostring = function() error("no text", 0) end }))
			helpers.assert_eq(world.take("lines"), { "error: Karabiner writer fence callback threw: no text" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Stop Refused =======
-- ===============================
-- ===============================

helpers.describe("karabiner variables: a fence that is refused", function()
	helpers.it("holds the callback over three attempts, then says the fence failed", function()
		for _, refusal in ipairs({
			{ "throw", "stop broke" }, { false, "false" }, { function() return nil end, "nil" },
		}) do
			with_hung_writer(function(_, world)
				world.stop_plan = { refusal[1], refusal[1], refusal[1] }
				local refused = "error: Could not request exact Karabiner writer fence for A: " .. refusal[2]
				helpers.assert_eq({ time_out(world) }, { { STOP, "arm 2 for 0.25 s" }, { refused, retrying(2) } })
				world.deliver(2)
				helpers.assert_eq(world.take("lines"), { refused, retrying(3) })
				helpers.assert_eq(world.take("effects"), { STOP, "arm 3 for 0.25 s" })
				world.deliver(3)
				helpers.assert_eq(world.take("lines"),
					{ refused, "error: Exact Karabiner writer fence exhausted 3 attempts for A." })
				helpers.assert_eq(world.take("effects"), { STOP, FAILED })
			end)
		end
	end)

	helpers.it("ignores a fence retry delivered twice", function()
		with_hung_writer(function(_, world)
			world.stop_plan = { false, false }
			time_out(world)
			world.deliver(2)
			world.forget()
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), {})
			helpers.assert_eq(#world.stops, 2)
		end)
	end)

	helpers.it("says at once that the fence failed when no retry can be armed", function()
		for _, step in ipairs({
			{ "throw", "timer broke", false },
			{ function() return "handle", true end, "timer unavailable", false },
			{ function(timer) return timer, false end, "timer unavailable", true },
			{ function(timer) timer.fired = true return timer, true end, "timer unavailable", true },
			{ function(timer) timer.callback() return timer, true end, "timer unavailable", true },
		}) do
			with_hung_writer(function(_, world)
				world.stop_plan[1] = false
				world.timer_plan[2] = step[1]
				local expected = { STOP, "arm 2 for 0.25 s" }
				if step[3] then expected[#expected + 1] = "cancel 2" end
				expected[#expected + 1] = FAILED
				helpers.assert_eq({ time_out(world) }, { expected, {
					"error: Could not request exact Karabiner writer fence for A: false",
					"error: Could not arm exact Karabiner writer-fence retry: " .. step[2],
				} })
				-- The timer that was never owned arrives: nothing is asked again.
				world.deliver(2)
				helpers.assert_eq(#world.stops, 1)
			end)
		end
	end)

	helpers.it("does not add a timer while an older one refuses to stop", function()
		with_hung_writer(function(_, world)
			world.stop_plan[1] = false
			world.cancel_plan = { false, false }
			world.deliver(1)
			helpers.assert_eq(world.take("effects"),
				{ "cancel 1", "terminate 1", "recover A writer-timeout", STOP, "cancel 1",
					"settled first false writer-fence-cleanup-pending r2" })
			local lines = world.take("lines")
			helpers.assert_eq(lines[#lines],
				"error: Exact Karabiner writer fence retry blocked by timer cleanup debt.")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Lease Re-read =======
-- ================================
-- ================================

helpers.describe("karabiner variables: a poisoned lease read again before its fence", function()
	helpers.it("retries a status that raises, up to the third attempt", function()
		with_hung_writer(function(_, world)
			world.status_plan = { [3] = "throw", [4] = "throw", [5] = "throw" }
			local unread = "error: Could not revalidate poisoned Karabiner lease A: status broke"
			helpers.assert_eq({ time_out(world) }, { { "arm 2 for 0.25 s" }, { unread, retrying(2) } })
			world.deliver(2)
			helpers.assert_eq(world.take("lines"), { unread, retrying(3) })
			world.deliver(3)
			helpers.assert_eq(world.take("lines"),
				{ unread, "error: Exact Karabiner writer fence exhausted 3 attempts for A." })
			helpers.assert_eq(world.take("effects"), { "arm 3 for 0.25 s", FAILED })
			helpers.assert_eq(#world.stops, 0)
		end)
	end)

	helpers.it("leaves the replacement of a retired lease alone", function()
		for _, case in ipairs({
			{ { token = Fixture.TOKEN_B }, "B" }, { {}, "nil" }, { "text", "nil" },
		}) do
			with_hung_writer(function(_, world)
				world.status_plan[3] = function() return "active", case[1] end
				helpers.assert_eq({ time_out(world) }, { { FENCED }, {
					"debug: Poisoned Karabiner writer token A is already retired; replacement "
						.. case[2] .. " remains untouched.",
				} })
				helpers.assert_eq(#world.stops, 0)
			end)
		end
	end)

	helpers.it("settles the callback held by a refused fence once its lease is retired", function()
		with_hung_writer(function(_, world)
			world.stop_plan[1] = false
			time_out(world)
			world.token = Fixture.TOKEN_B
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { FENCED })
		end)
	end)
end)
