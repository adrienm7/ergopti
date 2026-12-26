--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_variables_writer.lua

--- ==============================================================================
--- MODULE: One Karabiner Variable Writer, From Launch To Exit
--- DESCRIPTION:
--- A write is one child of karabiner_cli under a watchdog. A child that never ran
--- is refused with its own reason and leaves nothing behind; a state that cannot
--- be guarded or encoded ends its lease; a failed exit is tried three times.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ke_variables_fixture")

local with_bridge = Fixture.with_bridge
local QUEUED = "debug: Queued exact-generation Karabiner runtime variable capsword=1."
local SPAWN = " /test/karabiner_cli --set-variables ergopti_capsword_A=1"

--- Names the debug line of one launch.
local function starting(attempt, count)
	return ("debug: Starting serialized Karabiner variable write (%d value(s), attempt %d/3)."):format(count or 1, attempt)
end





-- ==================================
-- ==================================
-- ======= 1/ Completed Write =======
-- ==================================
-- ==================================

helpers.describe("karabiner variables: a write that completes", function()
	helpers.it("guards the child, settles once and leaves the writer free", function()
		with_bridge(function(bridge, world)
			helpers.assert_eq({ bridge.set("capsword", 1, world.settles("first")) }, { true, 2 })
			helpers.assert_eq(world.take("effects"), { "spawn 1" .. SPAWN, "arm 1 for 5.00 s", "start 1" })
			world.finish(1, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "settled first true written r2" })
			helpers.assert_eq(world.take("lines"),
				{ QUEUED, starting(1), "debug: Serialized Karabiner variable write completed (1 value(s))." })
			helpers.assert_eq({ bridge.set("layer_active", 0) }, { true, 1 })
			helpers.assert_eq(#world.children, 2)
		end)
	end)

	helpers.it("ignores a second exit and a watchdog delivered after the exit", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("first"))
			world.finish(1, 0)
			world.forget()
			world.finish(1, 0)
			helpers.assert_eq(world.take("lines"), { "debug: Ignoring detached Karabiner variable-writer completion." })
			world.deliver(1)
			helpers.assert_eq(world.take("lines"), {})
			helpers.assert_eq(world.take("effects"), {})
		end)
	end)

	helpers.it("accepts a child that exits inside its own start", function()
		with_bridge(function(bridge, world)
			world.start_plan[1] = function() world.finish(1, 0) return false end
			helpers.assert_eq({ bridge.set("capsword", 1, world.settles("first")) }, { true, 2 })
			helpers.assert_eq(world.take("effects"),
				{ "spawn 1" .. SPAWN, "arm 1 for 5.00 s", "start 1", "cancel 1", "settled first true written r2" })
			helpers.assert_eq(bridge.capsword_known_active(), true)
		end)
	end)

	helpers.it("logs a settlement callback that raises, then starts what waits", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, function() error("callback broke", 0) end)
			bridge.set("layer_active", 1)
			world.forget()
			world.finish(1, 0)
			helpers.assert_eq(world.take("lines"), {
				"debug: Serialized Karabiner variable write completed (1 value(s)).",
				"error: Karabiner variable callback threw: callback broke",
				starting(1),
			})
			helpers.assert_eq(#world.children, 2)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Child Never Runs =======
-- ===================================
-- ===================================

--- Asserts a first write refused with one reason, then a second one accepted.
--- @param case table { plan, step, reason, line, effects } of the injected refusal.
local function assert_launch_refused(case)
	with_bridge(function(bridge, world)
		world[case.plan][1] = case.step
		helpers.assert_eq({ bridge.set("capsword", 1, world.settles("first")) }, { false, 2 })
		local effects = { "spawn 1" .. SPAWN }
		for _, effect in ipairs(case.effects) do effects[#effects + 1] = effect end
		effects[#effects + 1] = "settled first false " .. case.reason .. " r2"
		helpers.assert_eq(world.take("effects"), effects)
		local lines = world.take("lines")
		helpers.assert_eq(lines[#lines], case.line)
		helpers.assert_eq(bridge.capsword_known_active(), false)
		helpers.assert_eq({ bridge.set("capsword", 1) }, { true, 3 })
		helpers.assert_eq(world.take("lines"), { QUEUED, starting(1) })
	end)
end

helpers.describe("karabiner variables: a child that never runs", function()
	helpers.it("answers spawn-failed for each unusable task", function()
		local noop = function() end
		for _, case in ipairs({
			{ "throw", "spawn broke" },
			{ false, "false" },
			{ function() return { start = noop } end, "table" },
			{ function() return { terminate = noop } end, "table" },
		}) do
			assert_launch_refused({ plan = "spawn_plan", step = case[1], reason = "spawn-failed", effects = {},
				line = "error: Could not create Karabiner variable writer: " .. case[2] })
		end
	end)

	helpers.it("answers start-refused and releases the watchdog and the task", function()
		for _, case in ipairs({
			{ "throw", "start broke" }, { false, "false" }, { function() return nil end, "nil" },
		}) do
			assert_launch_refused({ plan = "start_plan", step = case[1], reason = "start-refused",
				effects = { "arm 1 for 5.00 s", "start 1", "cancel 1", "terminate 1" },
				line = "error: Could not run '/test/karabiner_cli' — is Karabiner-Elements installed? ("
					.. case[2] .. ")" })
		end
	end)

	helpers.it("ignores the watchdog of a refused start", function()
		with_bridge(function(bridge, world)
			world.start_plan[1] = false
			bridge.set("capsword", 1)
			world.forget()
			world.deliver(1)
			helpers.assert_eq({ world.take("lines"), world.take("effects") }, { {}, {} })
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Unguarded State =======
-- ==================================
-- ==================================

--- Asserts a write that ends its lease before any child ran.
local function assert_poisoned(plan, step, reason, detail, effects)
	with_bridge(function(bridge, world)
		world[plan][1] = step
		helpers.assert_eq({ bridge.set("capsword", 1, world.settles("first")) }, { false, 2 })
		effects[#effects + 1] = "recover A " .. reason
		effects[#effects + 1] = "stop variable-writer-poison:" .. reason
		effects[#effects + 1] = "settled first false writer-fenced r2"
		helpers.assert_eq(world.take("effects"), effects)
		local lines = world.take("lines")
		helpers.assert_eq({ lines[#lines - 1], lines[#lines] },
			{ detail, "error: Karabiner variable writer poisoned exact lease A: " .. reason })
		helpers.assert_eq({ bridge.set("capsword", 1) }, { false, nil })
	end)
end

helpers.describe("karabiner variables: a state that cannot be encoded or guarded", function()
	helpers.it("ends the lease with the encoder's own detail", function()
		local prefix = "error: Could not encode Karabiner variable state: "
		assert_poisoned("encode_plan", "throw", "encode-failed", prefix .. "encoder broke", {})
		for _, payload in ipairs({ false, "", 12 }) do
			assert_poisoned("encode_plan", function() return payload, "unsupported value" end,
				"encode-failed", prefix .. "unsupported value", {})
		end
	end)

	helpers.it("ends the lease when no watchdog can be armed, without starting the child", function()
		local prefix = "error: Could not arm Karabiner variable-writer watchdog: "
		local steps = {
			{ "throw", "timer broke", false },
			{ function() return "handle", true end, "timer unavailable", false },
			{ function(timer) return timer, false end, "timer unavailable", true },
			{ function(timer) return timer, nil end, "timer unavailable", true },
			{ function(timer) timer.fired = true return timer, true end, "timer unavailable", true },
			{ function(timer) timer.callback() return timer, true end, "timer unavailable", true },
		}
		for _, step in ipairs(steps) do
			local effects = { "spawn 1" .. SPAWN, "arm 1 for 5.00 s", "terminate 1" }
			if step[3] then effects[#effects + 1] = "cancel 1" end
			assert_poisoned("timer_plan", step[1], "watchdog-unavailable", prefix .. step[2], effects)
		end
	end)

	helpers.it("ends the lease when the child outlives its watchdog", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("first"))
			world.forget()
			world.deliver(1)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "terminate 1", "recover A writer-timeout",
				"stop variable-writer-poison:writer-timeout", "settled first false writer-fenced r2" })
			helpers.assert_eq(world.take("lines"), {
				"error: Karabiner variable writer timed out after 5.0 s; fencing exact lease A.",
				"error: Karabiner variable writer poisoned exact lease A: writer-timeout",
			})
			-- The state of the ended lease is forgotten, and its revision moves on.
			helpers.assert_eq({ bridge.capsword_known_active(), bridge.capsword_revision() }, { false, 3 })
		end)
	end)

	helpers.it("ends the lease when the watchdog arrives inside the start", function()
		with_bridge(function(bridge, world)
			world.start_plan[1] = function() world.deliver(1) return true end
			helpers.assert_eq({ bridge.set("capsword", 1, world.settles("first")) }, { true, 2 })
			local effects = world.take("effects")
			helpers.assert_eq(effects[#effects], "settled first false writer-fenced r2")
			helpers.assert_eq(#world.stops, 1)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Failed Exits =======
-- ===============================
-- ===============================

local function failed_exit(code, stderr)
	return ("error: Serialized Karabiner variable write failed (exit %d): %s"):format(code, stderr)
end

local function retrying(reason)
	return "warn: Retrying serialized Karabiner variable write in 0.25 s after " .. reason .. "."
end

helpers.describe("karabiner variables: a child that fails", function()
	helpers.it("tries three times, a quarter of a second apart, then ends the lease", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1, world.settles("first"))
			world.forget()
			world.finish(1, 9, "busy")
			helpers.assert_eq(world.take("effects"), { "cancel 1", "arm 2 for 0.25 s" })
			helpers.assert_eq(world.take("lines"), { failed_exit(9, "busy"), retrying("nonzero-exit-9") })
			world.deliver(2)
			helpers.assert_eq(world.take("effects"), { "spawn 2" .. SPAWN, "arm 3 for 5.00 s", "start 2" })
			helpers.assert_eq(world.take("lines"), { starting(2) })
			world.finish(2, 7, "busy")
			world.deliver(4)
			world.forget()
			world.finish(3, 1, "gone")
			helpers.assert_eq(world.take("lines"), {
				failed_exit(1, "gone"),
				"error: Karabiner variable writer exhausted 3 attempts for exact lease A.",
				"error: Karabiner variable writer poisoned exact lease A: retry-exhausted:nonzero-exit-1",
			})
			helpers.assert_eq(world.take("effects"), { "cancel 5", "recover A retry-exhausted:nonzero-exit-1",
				"stop variable-writer-poison:retry-exhausted:nonzero-exit-1", "settled first false writer-fenced r2" })
			helpers.assert_eq(#world.children, 3)
		end)
	end)

	helpers.it("ends the lease when the retry cannot be armed", function()
		for _, step in ipairs({
			{ "throw", "timer broke", false },
			{ function() return "handle", true end, "timer unavailable", false },
			{ function(timer) return timer, false end, "timer unavailable", true },
			{ function(timer) timer.fired = true return timer, true end, "timer unavailable", true },
			{ function(timer) timer.callback() return timer, true end, "timer unavailable", true },
		}) do
			with_bridge(function(bridge, world)
				world.timer_plan[2] = step[1]
				bridge.set("capsword", 1, world.settles("first"))
				world.forget()
				world.finish(1, 9, "busy")
				local effects = { "cancel 1", "arm 2 for 0.25 s" }
				if step[3] then effects[#effects + 1] = "cancel 2" end
				effects[#effects + 1] = "recover A retry-timer-unavailable"
				effects[#effects + 1] = "stop variable-writer-poison:retry-timer-unavailable"
				effects[#effects + 1] = "settled first false writer-fenced r2"
				helpers.assert_eq(world.take("effects"), effects)
				helpers.assert_eq(world.take("lines"), {
					failed_exit(9, "busy"),
					"error: Could not arm Karabiner variable-writer retry timer: " .. step[2],
					"error: Karabiner variable writer poisoned exact lease A: retry-timer-unavailable",
				})
				helpers.assert_eq(#world.children, 1)
			end)
		end
	end)

	helpers.it("ignores a retry delivered twice", function()
		with_bridge(function(bridge, world)
			bridge.set("capsword", 1)
			world.finish(1, 9)
			world.deliver(2)
			world.finish(2, 9)
			world.forget()
			world.deliver(2)
			helpers.assert_eq({ world.take("lines"), world.take("effects") }, { {}, {} })
		end)
	end)

	helpers.it("retries the waiting state that could not launch", function()
		with_bridge(function(bridge, world)
			world.start_plan[2] = false
			bridge.set("layer_active", 1)
			bridge.set("capsword", 1, world.settles("second"))
			world.forget()
			world.finish(1, 0)
			local lines = world.take("lines")
			helpers.assert_eq({ lines[#lines - 1], lines[#lines] }, {
				"error: Pending Karabiner variable state could not launch: start-refused.", retrying("start-refused"),
			})
			world.deliver(3)
			world.finish(3, 0)
			local effects = world.take("effects")
			helpers.assert_eq(effects[#effects], "settled second true written r2")
		end)
	end)

	helpers.it("ends the lease when the waiting state cannot be encoded", function()
		with_bridge(function(bridge, world)
			world.encode_plan[2] = "throw"
			bridge.set("layer_active", 1)
			bridge.set("capsword", 1, world.settles("second"))
			world.forget()
			world.finish(1, 0)
			helpers.assert_eq(world.take("effects"), { "cancel 1", "recover A encode-failed",
				"stop variable-writer-poison:encode-failed", "settled second false writer-fenced r2" })
		end)
	end)
end)
