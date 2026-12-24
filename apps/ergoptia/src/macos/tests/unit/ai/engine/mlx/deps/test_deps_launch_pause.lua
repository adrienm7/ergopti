--- tests/unit/ai/engine/mlx/deps/test_deps_launch_pause.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Launch Pause Tests
--- DESCRIPTION:
--- A launch reuses the window a failed attempt left, and a pause may land inside
--- any port it asks: nothing is announced, prepared or started after it, and what
--- was prepared is cleaned up.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local PYTHON = helpers.HEALTHY_PYTHON
local QUOTED_ROOT = "'/Volumes/It'\\''s mine/driver'"
local QUOTED_SCRIPT = "'/Volumes/It'\\''s mine/driver/ai/engine/ensure-mlx-deps.sh'"
local ENVIRONMENT = "PROJECT_ROOT=" .. QUOTED_ROOT
	.. " ERGOPTI_NATIVE_ARCH='arm64' ERGOPTI_NATIVE_PYTHONS='" .. PYTHON .. ":" .. Fixture.HOMEBREW_PYTHON .. "' "

local fail_once_with_window = Fixture.fail_with_window





-- ====================================
-- ====================================
-- ======= 1/ Owned Window ============
-- ====================================
-- ====================================

helpers.describe("MLX launch in the window of a failed attempt", function()
	helpers.it("shows the command and its first step in the window it already owns", scenario(nil, function(world)
		fail_once_with_window(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.journal, {
			"append_log:$ " .. ENVIRONMENT .. "/bin/bash " .. QUOTED_SCRIPT,
			"set_step:mlx.deps_step_bootstrap", "wrapper.create:MLX dependency", "task.start",
		})
	end))

	helpers.it("shows an unknown processor as empty, never as a guess", scenario({ pythons = {} }, function(world)
		world.process_arch = "riscv"
		fail_once_with_window(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.journal[1], "append_log:$ PROJECT_ROOT=" .. QUOTED_ROOT
			.. " ERGOPTI_NATIVE_ARCH='' ERGOPTI_NATIVE_PYTHONS='' /bin/bash " .. QUOTED_SCRIPT)
	end))

	helpers.it("writes nothing to a window another operation took over", scenario(nil, function(world)
		fail_once_with_window(world)
		world.window.session = world.window.session + 1
		helpers.assert_true(world.select())
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency", "task.start" })
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Pause ===================
-- ====================================
-- ====================================

helpers.describe("MLX launch paused before its command is ready", function()
	for _, step in ipairs({
		{ name = "append_log", before = {} },
		{ name = "set_step", before = { "append_log" } },
	}) do
		helpers.it("stops at a pause raised by " .. step.name, scenario(nil, function(world)
			fail_once_with_window(world)
			world.on[step.name] = function() world.pause() end
			helpers.assert_eq(world.select(), false)
			helpers.assert_eq(#world.journal, #step.before + 2, "only the effect that paused, then the answer")
			helpers.assert_eq(world.count(step.name), 1)
			helpers.assert_eq(world.journal[#world.journal], "callback:false")
			helpers.assert_eq(#world.tasks, 1, "no second process")
			helpers.assert_eq(world.checker.get_state(), "pending", "a pause is not a failure")
		end))
	end

	helpers.it("announces no command after a pause raised while the script is located", scenario(nil, function(world)
		fail_once_with_window(world)
		world.on["script.find"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "callback:false" })
	end))

	helpers.it("asks no port after a pause raised while its window is identified", scenario(nil, function(world)
		fail_once_with_window(world)
		world.on.session_id = function()
			world.on.session_id = nil
			world.pause()
			world.window.session = world.window.session + 1
		end
		local preludes = #world.preludes
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "callback:false" })
		helpers.assert_eq(#world.preludes, preludes, "the network admission is not prepared for nothing")
	end))
end)

helpers.describe("MLX launch paused around its wrapper or receipt", function()
	helpers.it("admits at most one more window effect once admission is closed", function()
		local total = nil
		local function run(close_at)
			local after, reads = 0, 0
			scenario(nil, function(world)
				fail_once_with_window(world)
				world.on.admission = function()
					reads = reads + 1
					if reads ~= close_at then return end
					world.clear()
					world.on.admission = function() world.paused = true end
				end
				local accepted = world.select()
				if close_at < 0 then return end
				after = world.count("append_log") + world.count("set_step") + world.count("wrapper.create")
				if accepted ~= true then
					helpers.assert_eq(accepted, false, "closed at read " .. close_at)
				end
			end)()
			return after, reads
		end
		total = select(2, run(-1))
		for close_at = 1, total do
			local after = run(close_at)
			helpers.assert_true(after <= 1, after .. " effects followed the admission closed at read " .. close_at)
		end
	end)

	helpers.it("removes the wrapper a pause made useless", scenario(nil, function(world)
		world.on["wrapper.create"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency",
			"wrapper.remove:" .. Fixture.WRAPPER, "callback:false" })
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(world.checker.get_state(), "pending")
	end))

	for _, cleaned in ipairs({ true, false }) do
		helpers.it("rolls back a native receipt a pause made useless, cleaned=" .. tostring(cleaned),
			scenario({ pythons = {} }, function(world)
				world.native.rollback = cleaned
				world.on["native.prepare"] = function() world.pause() end
				helpers.assert_eq(world.select(), false)
				helpers.assert_eq(#world.tasks, 0)
				helpers.assert_eq(world.count("native.rollback"), 1)
				helpers.assert_eq(world.results, { false })
				helpers.assert_eq(world.owner.pause(), cleaned, "an unfinished cleanup keeps the pause open")
			end))
	end

	helpers.it("accepts a new selection after the interrupted one", scenario(nil, function(world)
		world.on["wrapper.create"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		world.on["wrapper.create"] = nil
		world.transition = false
		helpers.assert_true(world.select(), "the interrupted intent holds no lock")
		helpers.assert_eq(#world.tasks, 1)
	end))
end)
