--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_delete.lua

--- ==============================================================================
--- MODULE: MLX Model Deletion
--- DESCRIPTION:
--- Deleting a cached model: exactly one folder is removed by an owned
--- background task, the menu learns the outcome once, and a deletion that was
--- refused, paused or never started changes nothing and leaks nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world = Fixture.with_world
local assert_retired, assert_retained = Fixture.assert_retired, Fixture.assert_retained
local FOLDER = Fixture.HUB .. "models--org--repo"

--- Builds a manager whose menu refreshes are counted.
--- @param world table
--- @param deps table|nil
--- @return table manager
--- @return table refreshes
local function prepare(world, deps)
	deps = deps or {}
	local refreshes
	refreshes, deps.update_menu = Fixture.recorder()
	world.cache_model("org/repo")
	return world.build(deps, Fixture.presets(Fixture.model("m", "org/repo"))), refreshes
end

--- Asserts that the caller saw no outcome: no notice, no refresh, cache kept.
--- @param world table
--- @param refreshes table
--- @param case string|nil
local function assert_silent(world, refreshes, case)
	helpers.assert_eq({ #world.notices, #refreshes }, { 0, 0 }, case)
end





-- ==========================
-- ==========================
-- ======= 1/ Outcome =======
-- ==========================
-- ==========================

helpers.describe("MLX model deletion", function()
	helpers.it("removes exactly the model's folder in the background, then reports success", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			helpers.assert_eq(manager.get_installed_models(), { m = true })
			helpers.assert_eq(manager.delete_model("m"), true)
			helpers.assert_eq(world.repo_requests, { "m" })
			local task = world.tasks[1]
			helpers.assert_eq({ task.executable, task.args, task.starts }, { "/bin/rm", { "-rf", FOLDER }, 1 })
			helpers.assert_eq(world.adoptions[1].label, "MLX model deletion")
			helpers.assert_true(world.logged("debug", "Deleting MLX model m", FOLDER))
			assert_retained(world)
			assert_silent(world, refreshes, "nothing is deleted yet")

			world.files = {}
			helpers.assert_eq(manager.get_installed_models(), { m = true }, "the cache is current until the end")
			helpers.assert_eq(task.on_done(0, "", ""), true)
			helpers.assert_eq(manager.get_installed_models(), {}, "the deleted model is no longer listed")
			helpers.assert_eq(world.notices, { { "mlx.model_deleted", "m", "success" } })
			helpers.assert_eq(#refreshes, 1)
			helpers.assert_eq(world.finishes, { "MLX model deletion terminal" })
			helpers.assert_true(world.logged("info", "m deleted successfully"))
			helpers.assert_eq(world.log_count("error"), 0)
			assert_retired(world)

			helpers.assert_eq(task.on_done(0, "", ""), false, "a second completion is inert")
			helpers.assert_eq({ #world.notices, #refreshes }, { 1, 1 })
		end)
	end)

	helpers.it("every slash of a nested repository name maps to the cache folder's separator", function()
		with_world(function(world)
			world.repo = "org/sub/deep"
			prepare(world).delete_model("m")
			helpers.assert_eq(world.tasks[1].args[2], Fixture.HUB .. "models--org--sub--deep")
		end)
	end)

	helpers.it("a failed removal is reported with its error, and the cache is read again", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			manager.get_installed_models()
			local scans = #world.listings
			manager.delete_model("m")
			helpers.assert_eq(world.tasks[1].on_done(1, "", "rm: busy"), false)
			helpers.assert_eq(world.notices, { { "mlx.model_delete_failed", "m", "error" } })
			helpers.assert_true(world.logged("error", "delete failed for m", "rm: busy"))
			helpers.assert_eq(#refreshes, 1)
			manager.get_installed_models()
			helpers.assert_true(#world.listings > scans, "a partial removal can change what is installed")
			assert_retired(world)
		end)
	end)
end)

helpers.describe("MLX model deletion after its outcome", function()
	helpers.it("a broken notification or menu refresh does not lose the outcome", function()
		for _, code in ipairs({ 0, 1 }) do
			with_world(function(world)
				world.notify_raises = true
				local deps = {}
				local manager, refreshes = prepare(world, deps)
				manager.delete_model("m")
				helpers.assert_eq(world.tasks[1].on_done(code, "", ""), code == 0)
				helpers.assert_eq(#refreshes, 1)
			end)
		end
		with_world(function(world)
			local deps = {}
			local manager = prepare(world, deps)
			deps.update_menu = function() error("menu closed") end
			manager.delete_model("m")
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), true)
			helpers.assert_true(world.logged("error", "MLX model deletion menu refresh", "menu closed"))
		end)
		with_world(function(world)
			local deps = {}
			local manager = prepare(world, deps)
			deps.update_menu = nil
			manager.delete_model("m")
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), true)
			helpers.assert_eq(world.log_count("error"), 0, "no menu to refresh is not a fault")
		end)
	end)

	helpers.it("a finished deletion can be garbage collected while the manager lives", function()
		with_world(function(world)
			local manager = prepare(world)
			manager.delete_model("m")
			world.tasks[1].on_done(0, "", "")
			local finished = setmetatable({ world.tasks[1] }, { __mode = "v" })
			world.tasks, world.adoptions = {}, {}
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(finished[1])
			helpers.assert_type(manager.delete_model, "function")
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Refusal =======
-- ==========================
-- ==========================

helpers.describe("MLX model deletion that is refused", function()
	helpers.it("without a model name nothing is asked nor removed", function()
		with_world(function(world)
			local manager = prepare(world)
			helpers.assert_eq(manager.delete_model(nil), false)
			helpers.assert_eq(manager.delete_model(""), false)
			helpers.assert_eq({ #world.repo_requests, #world.tasks, #world.finishes }, { 0, 0, 0 })
		end)
	end)

	helpers.it("a paused driver deletes nothing", function()
		with_world(function(world)
			local control = Fixture.script_control()
			local manager = prepare(world, { script_control = control })
			control.paused = true
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_true(world.logged("debug", "MLX model deletion rejected"))
			helpers.assert_eq({ #world.repo_requests, #world.tasks }, { 0, 0 })
		end)
	end)

	helpers.it("an unknown repository or home folder removes nothing and ends the maintenance", function()
		for case, spec in pairs({
			["repository"] = { change = function(world) world.repo = nil end, label = "MLX model deletion repository refusal" },
			["no home"] = { change = function(world) world.home = nil end, label = "MLX model deletion HOME refusal" },
			["empty home"] = { change = function(world) world.home = "" end, label = "MLX model deletion HOME refusal" },
		}) do
			with_world(function(world)
				local manager, refreshes = prepare(world)
				spec.change(world)
				helpers.assert_eq(manager.delete_model("m"), false, case)
				helpers.assert_eq(#world.tasks, 0, case)
				helpers.assert_eq(world.finishes, { spec.label }, case)
				assert_retired(world, case)
				assert_silent(world, refreshes, case)
			end)
		end
	end)
end)

helpers.describe("MLX model deletion whose task never starts", function()
	helpers.it("a task that cannot be built ends the maintenance, and its orphan completion is inert", function()
		with_world(function(world)
			world.on_construct = function() return false end
			local manager, refreshes = prepare(world)
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_eq(world.finishes, { "MLX model deletion construction refusal" })
			helpers.assert_true(world.adapter_reported("MLX model deletion", "creation returned nil"))
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false)
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
	end)

	helpers.it("a deletion paused while its task was built never starts it", function()
		for _, case in ipairs({ { running = false, signals = 0 }, { running = true, signals = 1 } }) do
			with_world(function(world)
				local control = Fixture.script_control()
				local manager, refreshes = prepare(world, { script_control = control })
				world.running = case.running
				world.on_construct = function() control.owners.mlx_model_maintenance.pause() end
				helpers.assert_eq(manager.delete_model("m"), false)
				local task = world.tasks[1]
				helpers.assert_eq({ task.starts, task.terminations }, { 0, case.signals })
				helpers.assert_eq(world.pinned(), case.signals, "only a task proven stopped is let go")
				helpers.assert_eq(world.logged("debug", "MLX deletion adoption refusal", "accepted"), case.running)
				helpers.assert_eq(world.finishes, { "MLX deletion adoption refusal" })
				assert_silent(world, refreshes)
			end)
		end
	end)

	helpers.it("a refused deletion whose state cannot be read names the operation", function()
		with_world(function(world)
			local control = Fixture.script_control()
			local manager = prepare(world, { script_control = control })
			world.running = function() error("pid lost") end
			world.on_construct = function() control.owners.mlx_model_maintenance.pause() end
			manager.delete_model("m")
			helpers.assert_true(world.logged("error", "MLX deletion adoption refusal", "pid lost"))
			helpers.assert_eq(world.pinned(), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Start And Pause =======
-- ==================================
-- ==================================

helpers.describe("MLX model deletion refused start", function()
	helpers.it("a refused start is signaled; it is released once proven not running, else kept", function()
		for case, spec in pairs({
			["stopped"] = { running = false },
			["running"] = { running = true, kept = true },
			["unknown"] = { running = function() error("pid lost") end, kept = true },
		}) do
			with_world(function(world)
				local manager, refreshes = prepare(world)
				world.start, world.running = false, spec.running
				helpers.assert_eq(manager.delete_model("m"), false, case)
				helpers.assert_eq(world.tasks[1].terminations, 1, case)
				helpers.assert_true(world.logged("debug", "MLX model deletion start refusal", "accepted"), case)
				helpers.assert_eq(world.logged("error", "MLX model deletion start-refusal settlement", "pid lost"),
					case == "unknown", case)
				helpers.assert_eq(world.finishes, { "MLX model deletion start refusal" }, case)
				helpers.assert_true(world.adapter_reported("MLX model deletion task start"), case)
				if spec.kept then assert_retained(world, case) else assert_retired(world, case) end
				helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false, case)
				assert_retired(world, case)
				assert_silent(world, refreshes, case)
			end)
		end
	end)

	helpers.it("a deletion that exits inside the signal of its refused start is not probed again", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			world.start = false
			world.terminate = function(task)
				task.on_done(0, "", "")
				return true
			end
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_eq(world.tasks[1].probes, 0)
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
	end)

	helpers.it("a start that raises through the adapter is reported and cleaned up like a refusal", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			world.running = false
			require("core.process.adapters.task_lifecycle").start = function() error("adapter broke") end
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_true(world.logged("error", "start raised", "adapter broke"))
			helpers.assert_eq(world.tasks[1].terminations, 1)
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
		with_world(function(world)
			local manager = prepare(world)
			world.start, world.running = false, false
			manager.delete_model("m")
			helpers.assert_eq(world.logged("error", "start raised"), false, "a plain refusal did not raise")
		end)
	end)
end)

helpers.describe("MLX model deletion completed while starting", function()
	helpers.it("a completion delivered inside start waits for the start to commit; the first one counts", function()
		with_world(function(world)
			local during, answers = nil, {}
			local manager, refreshes = prepare(world)
			world.start = function(task)
				answers[1] = task.on_done(1, nil, "rm: first", nil, nil)
				answers[2] = task.on_done(0, "", "")
				during = #world.notices + #refreshes
				return true
			end
			helpers.assert_eq(manager.delete_model("m"), false, "the deletion failed")
			helpers.assert_eq(during, 0)
			helpers.assert_eq(answers, { true, true }, "the native callback is acknowledged")
			helpers.assert_eq(world.notices, { { "mlx.model_delete_failed", "m", "error" } })
			helpers.assert_true(world.logged("error", "rm: first"))
			assert_retired(world)
		end)
		with_world(function(world)
			world.start = function(task)
				task.on_done(0, "", "")
				return true
			end
			helpers.assert_eq(prepare(world).delete_model("m"), true)
			helpers.assert_eq(world.notices, { { "mlx.model_deleted", "m", "success" } })
		end)
	end)

	helpers.it("a completion delivered inside a refused start proves the exit and reports nothing", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			world.start = function(task)
				task.on_done(0, "", "")
				return false
			end
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_eq({ world.tasks[1].terminations, world.tasks[1].probes }, { 0, 0 })
			helpers.assert_eq(world.finishes, { "MLX model deletion terminal", "MLX model deletion start refusal" })
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
	end)
end)

helpers.describe("MLX model deletion pause", function()
	helpers.it("a pause during the deletion waits for the exit and drops the outcome", function()
		with_world(function(world)
			local control = Fixture.script_control()
			local manager, refreshes = prepare(world, { script_control = control })
			manager.delete_model("m")
			local owner = control.owners.mlx_model_maintenance
			helpers.assert_eq(owner.pause(), false)
			helpers.assert_eq(world.tasks[1].terminations, 1)
			helpers.assert_true(world.logged("debug", "MLX model deletion pause", "accepted"))
			assert_retained(world)
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false)
			helpers.assert_eq(owner.pause(), true)
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
	end)

	helpers.it("the join delegate alone revokes the deletion", function()
		with_world(function(world)
			local manager, refreshes = prepare(world)
			manager.delete_model("m")
			helpers.assert_eq(world.adoptions[1].pause_join(), false)
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false)
			assert_silent(world, refreshes)
		end)
	end)

	helpers.it("a deletion paused while it started is signaled again and never reported as running", function()
		with_world(function(world)
			local control = Fixture.script_control()
			local manager, refreshes = prepare(world, { script_control = control })
			world.terminate = false
			world.start = function()
				control.owners.mlx_model_maintenance.pause()
				world.terminate = true
				return true
			end
			helpers.assert_eq(manager.delete_model("m"), false)
			helpers.assert_eq(world.tasks[1].terminations, 2)
			helpers.assert_true(world.logged("debug", "MLX model deletion post-start fence", "accepted"))
			helpers.assert_eq(world.finishes, { "MLX model deletion revoked" })
			assert_retained(world)
			world.tasks[1].on_done(0, "", "")
			assert_retired(world)
			assert_silent(world, refreshes)
		end)
	end)
end)
