--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_construction.lua

--- ==============================================================================
--- MODULE: MLX Manager Construction
--- DESCRIPTION:
--- What building the MLX models manager does: it names the pinned interpreter,
--- hands its sibling modules their context, and registers the pause owner that
--- fences model maintenance.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world = Fixture.with_world
local PYTHON = Fixture.VENV .. "/bin/python"





-- =========================================
-- =========================================
-- ======= 1/ Interpreter And Wiring =======
-- =========================================
-- =========================================

helpers.describe("MLX manager construction", function()
	helpers.it("keeps the shared active-task table it receives, and creates it when absent", function()
		with_world(function(world)
			local shared = { download = "running" }
			local deps = { active_tasks = shared }
			world.build(deps)
			helpers.assert_true(deps.active_tasks == shared, "the caller's table is the one in use")
			local bare = {}
			world.build(bare)
			helpers.assert_eq(bare.active_tasks, {})
		end)
	end)

	helpers.it("gives the three siblings the manager, the presets and the pinned interpreter", function()
		with_world(function(world)
			local deps, presets = {}, Fixture.presets()
			local manager = world.build(deps, presets)
			for _, name in ipairs({ "hf", "server", "download" }) do
				helpers.assert_true(world.contexts[name].obj == manager, name .. " extends the manager")
				helpers.assert_true(world.contexts[name].deps == deps, name .. " shares the dependencies")
			end
			helpers.assert_true(world.contexts.hf.presets == presets)
			helpers.assert_true(world.contexts.download.presets == presets)
			helpers.assert_eq(world.contexts.server.project_venv_python_escaped, PYTHON)
			helpers.assert_eq(world.contexts.download.project_venv_python_escaped, PYTHON)
			helpers.assert_true(world.contexts.server.active_tasks_gc_root == world.module._active_tasks,
				"server tasks are pinned in the module's own root")
			helpers.assert_eq(#world.logs, 0, "an installed runtime is not worth a line")
		end)
	end)

	helpers.it("escapes quotes and backslashes of the interpreter path for a double-quoted shell word", function()
		with_world(function(world)
			world.checker.venv_dir = function() return "/v\\e \"n\" \\v" end
			world.build()
			helpers.assert_eq(world.contexts.server.project_venv_python_escaped,
				"/v\\\\e \\\"n\\\" \\\\v/bin/python")
		end)
	end)

	helpers.it("a runtime never installed is a debug line naming the interpreter, not an error", function()
		with_world(function(world)
			world.files = {}
			world.build()
			helpers.assert_true(world.logged("debug", "not installed", PYTHON))
			helpers.assert_eq(world.log_count("error"), 0)
		end)
	end)

	helpers.it("an interpreter that cannot be named is an error and an empty path", function()
		for case, change in pairs({
			["checker absent"] = function(world) world.checker = nil end,
			["checker without a folder reader"] = function(world) world.checker.venv_dir = nil end,
			["folder reader that is not callable"] = function(world) world.checker.venv_dir = "/venv" end,
			["folder unknown"] = function(world) world.checker.venv_dir = function() return nil end end,
			["folder that is not a path"] = function(world) world.checker.venv_dir = function() return 7 end end,
		}) do
			with_world(function(world)
				change(world)
				-- The checker module raises when it cannot load
				local missing = world.checker == nil
				if missing then
					package.preload["ai.engine.local_servers.mlx_deps_checker"] = function() error("unusual layout") end
				end
				local ok, err = pcall(world.build)
				package.preload["ai.engine.local_servers.mlx_deps_checker"] = nil
				helpers.assert_true(ok, case .. ": " .. tostring(err))
				helpers.assert_true(world.logged("error", "cannot be named"), case)
				helpers.assert_eq(world.contexts.server.project_venv_python_escaped, "", case)
				helpers.assert_eq(#world.stats, 0, case .. ": no path to look at")
				helpers.assert_eq(#world.logs, 1, case)
			end)
		end
	end)
end)

helpers.describe("MLX manager construction (required backend)", function()
	helpers.it("cannot load without the MLX prediction backend: no manager starts servers nothing can query", function()
		with_world(function(world)
			package.loaded["ai.engine.api.mlx"] = nil
			package.preload["ai.engine.api.mlx"] = function() error("backend unavailable") end
			local ok, err = pcall(world.build)
			package.preload["ai.engine.api.mlx"] = nil
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "backend unavailable")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Maintenance Pause Owner =======
-- ==========================================
-- ==========================================

helpers.describe("MLX model-maintenance pause owner", function()
	helpers.it("requires owned requirements only under script control", function()
		with_world(function(world)
			local free = world.build({})
			helpers.assert_eq(world.registry_opts, { backend = "MLX", require_owned = false })
			helpers.assert_eq(world.owner_labels, { "MLX model maintenance" })
			local calls, on_cancel = Fixture.recorder()
			helpers.assert_eq(free.check_requirements("", nil, on_cancel), true)
			local owned = world.build({ script_control = Fixture.script_control() })
			helpers.assert_eq(owned.check_requirements("", nil, on_cancel), false)
			helpers.assert_eq(calls, { { "missing_requirement_owner" } })
		end)
	end)

	helpers.it("registers under its own name, joins the live maintenance and can always resume", function()
		with_world(function(world)
			local control = Fixture.script_control()
			world.build({ script_control = control })
			local owner = control.owners.mlx_model_maintenance
			helpers.assert_type(owner, "table")
			helpers.assert_eq(world.log_count("error"), 0)
			helpers.assert_eq(owner.pause(), true, "nothing runs: paused at once")
			helpers.assert_eq(owner.resume(), true)

			local operation = world.contexts.hf.begin_direct_operation("login")
			helpers.assert_type(operation, "table")
			local settled = false
			operation.lifecycle.adopt({}, function() return settled end, "login child")
			helpers.assert_eq(owner.pause(), false, "a live child keeps the pause pending")
			helpers.assert_eq(operation.is_authorized(), false, "the paused operation lost its authority")
			settled = true
			helpers.assert_eq(owner.pause(), true)
		end)
	end)

	helpers.it("a control that registers no owner leaves maintenance free", function()
		for case, control in pairs({
			["no control"] = false,
			["control without owners"] = { register_pause_owner = false },
			["control that is not a table"] = "paused",
		}) do
			with_world(function(world)
				world.build({ script_control = control or nil })
				helpers.assert_type(world.contexts.hf.begin_direct_operation("login"), "table", case)
				helpers.assert_eq(#world.logs, 0, case)
			end)
		end
	end)
end)

helpers.describe("MLX model-maintenance admission", function()
	helpers.it("a refused registration is reported and blocks every maintenance operation", function()
		for case, register in pairs({
			["false"] = function() return false end,
			["nil"] = function() return nil end,
			["truthy, not true"] = function() return "registered" end,
			["raise"] = function() error("registry closed") end,
		}) do
			with_world(function(world)
				world.build({ script_control = Fixture.script_control({ register_pause_owner = register }) })
				helpers.assert_true(world.logged("error", "registration refused",
					case == "raise" and "registry closed" or case ~= "truthy, not true" and case or "registered"), case)
				helpers.assert_nil(world.contexts.hf.begin_direct_operation("token prompt"), case)
				helpers.assert_true(world.logged("debug", "token prompt rejected"), case)
			end)
		end
	end)

	helpers.it("admits maintenance only while the driver is provably neither paused nor pausing", function()
		local raises = function() error("control stopped") end
		-- Answers "no" when called, but is no function: an unknown control surface
		local impostor = setmetatable({}, { __call = function() return false end })
		for case, change in pairs({
			["paused"] = { is_paused = function() return true end },
			["pause unknown"] = { is_paused = function() return nil end },
			["pause probe raises"] = { is_paused = raises },
			["pause probe absent"] = { is_paused = false },
			["pause probe is no function"] = { is_paused = impostor },
			["transition probe is no function"] = { is_pause_transition_pending = impostor },
			["pausing"] = { is_pause_transition_pending = function() return true end },
			["transition unknown"] = { is_pause_transition_pending = function() return nil end },
			["transition probe raises"] = { is_pause_transition_pending = raises },
			["transition probe absent"] = { is_pause_transition_pending = false },
		}) do
			with_world(function(world)
				world.build({ script_control = Fixture.script_control(change) })
				helpers.assert_nil(world.contexts.hf.begin_direct_operation("model source"), case)
				helpers.assert_true(world.logged("debug", "model source rejected"), case)
				helpers.assert_eq(world.log_count("error"), 0, case)
			end)
		end
	end)

	helpers.it("a maintenance whose child never ended refuses its successor, with the reason", function()
		with_world(function(world)
			world.build()
			local begin = world.contexts.hf.begin_direct_operation
			local first = begin("first")
			first.lifecycle.adopt({}, function() return false end, "stuck child")
			first.finish(nil, "first ended")
			helpers.assert_nil(begin("second"))
			helpers.assert_true(world.logged("error", "second ownership", "prior_operation_unsettled"))
		end)
	end)
end)





-- ============================================
-- ============================================
-- ======= 3/ Public Requirement Owners =======
-- ============================================
-- ============================================

helpers.describe("MLX requirement owner capabilities", function()
	helpers.it("creates labelled capabilities and pauses exactly the one named", function()
		with_world(function(world)
			local manager = world.build({ script_control = Fixture.script_control() })
			local startup = manager.create_requirement_owner("startup")
			local switcher = manager.create_requirement_owner("switcher")
			helpers.assert_eq(world.owner_labels, { "MLX model maintenance", "startup", "switcher" })
			helpers.assert_nil(manager.create_requirement_owner(""), "an owner needs a label")
			helpers.assert_eq(manager.check_requirements("m", nil, nil, { requirement_owner = startup }), true)
			local settled, had_tasks = manager.pause_requirements(switcher)
			helpers.assert_eq({ settled, had_tasks }, { true, false })
			helpers.assert_eq(world.tasks[1].terminations, 0)
			settled, had_tasks = manager.pause_requirements(startup)
			helpers.assert_eq({ settled, had_tasks }, { false, true })
			helpers.assert_eq(world.tasks[1].terminations, 1)
		end)
	end)
end)
