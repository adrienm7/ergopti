--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_probe_lifecycle.lua

--- ==============================================================================
--- MODULE: MLX Import Probe Task Ownership
--- DESCRIPTION:
--- The native life of the import probe: whatever start, terminate and
--- isRunning answer, the task stays pinned and owned until it is proven gone,
--- its request ends once, and a late completion never starts business work.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world = Fixture.with_world
local assert_retired, assert_retained = Fixture.assert_retired, Fixture.assert_retained

--- Requests model "m", installed, for a new owner.
--- @param world table
--- @return table request { manager, owner, cancels, successes, answer }
local function request(world)
	world.cache_model("org/repo")
	local result = {}
	result.manager = world.build({}, Fixture.presets(Fixture.model("m", "org/repo")))
	result.owner = result.manager.create_requirement_owner("startup")
	local on_success, on_cancel
	result.successes, on_success = Fixture.recorder()
	result.cancels, on_cancel = Fixture.recorder()
	result.answer = result.manager.check_requirements("m", on_success, on_cancel,
		{ requirement_owner = result.owner })
	return result
end





-- =============================
-- =============================
-- ======= 1/ Completion =======
-- =============================
-- =============================

helpers.describe("MLX import probe completion", function()
	helpers.it("releases the exact task, keeps the operation for the server, and ignores a second completion", function()
		with_world(function(world)
			local pending = request(world)
			assert_retained(world)
			helpers.assert_eq(world.adoptions[1].label, "MLX import probe")
			local task = world.tasks[1]
			helpers.assert_eq(task.on_done(0, "", ""), true)
			helpers.assert_eq(world.pinned(), 0)
			helpers.assert_eq(task.on_done(0, "", ""), false)
			helpers.assert_eq(#world.server_starts, 1, "one completion starts one server")
			world.server_starts[1][2]()
			helpers.assert_eq(#pending.successes, 1)
			assert_retired(world)
		end)
	end)

	helpers.it("a finished probe can be garbage collected while the manager lives", function()
		with_world(function(world)
			local pending = request(world)
			world.tasks[1].on_done(0, "", "")
			world.server_starts[1][2]()
			local finished = setmetatable({ world.tasks[1] }, { __mode = "v" })
			world.tasks, world.adoptions, world.server_starts = {}, {}, {}
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(finished[1], "no ledger of the manager holds a settled task")
			helpers.assert_type(pending.manager.check_requirements, "function")
		end)
	end)

	helpers.it("a completion delivered inside start waits for the start to commit; the first one counts", function()
		with_world(function(world)
			local during, answers = nil, {}
			world.start = function(task)
				answers[1] = task.on_done(1, nil, "ImportError: first", nil, nil)
				answers[2] = task.on_done(0, "", "")
				during = #world.offers + #world.server_starts
				return true
			end
			local pending = request(world)
			helpers.assert_eq(during, 0, "nothing runs before the start is known")
			helpers.assert_eq(answers, { true, false })
			helpers.assert_eq(pending.answer, true)
			helpers.assert_eq(pending.cancels, { { "dependency_probe_failed" } })
			helpers.assert_eq({ world.offers[1].kind, world.offers[1].line, world.offers[1].exit_code },
				{ "import_failed", "ImportError: first", 1 }, "every argument of the native completion is kept")
			helpers.assert_eq({ #world.offers, #world.server_starts }, { 1, 0 })
			assert_retired(world)
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Pause =======
-- ========================
-- ========================

helpers.describe("MLX import probe pause", function()
	helpers.it("signals once, waits for the exit, and drops what the stopped probe answers", function()
		with_world(function(world)
			local pending = request(world)
			local task = world.tasks[1]
			helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { false, true })
			helpers.assert_true(world.logged("debug", "MLX requirement operation pause", "accepted"))
			helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { false, true })
			helpers.assert_eq(task.terminations, 1, "an accepted signal is not sent again")
			assert_retained(world)
			helpers.assert_eq(task.on_done(0, "", ""), true)
			assert_retired(world)
			helpers.assert_eq({ #world.server_starts, #world.offers, #pending.cancels }, { 0, 0, 0 })
			helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { true, false })
			helpers.assert_eq(world.log_count("error"), 0)
		end)
	end)

	helpers.it("a refused signal keeps the task and is sent again by the next pause", function()
		for case, terminate in pairs({
			["false"] = false,
			["nil"] = function() return nil end,
			["raise"] = function() error("signal lost") end,
		}) do
			with_world(function(world)
				world.terminate = terminate
				local pending = request(world)
				helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { false, true }, case)
				helpers.assert_true(world.logged("error", "MLX requirement operation pause", "refused",
					case == "raise" and "signal lost" or case), case)
				assert_retained(world, case)
				world.terminate = true
				pending.manager.pause_requirements(pending.owner)
				helpers.assert_eq(world.tasks[1].terminations, 2, case)
				helpers.assert_eq(world.log_count("error"), 1, case)
			end)
		end
	end)

	helpers.it("a task without a usable terminate method stays owned and says so", function()
		for case, spoil in pairs({
			["absent"] = function(task) task.terminate = nil end,
			["unreadable"] = function(task)
				task.terminate = nil
				setmetatable(task, { __index = function() error("task gone") end })
			end,
			["not a function"] = function(task)
				task.terminate = setmetatable({}, { __call = function() return true end })
			end,
		}) do
			with_world(function(world)
				local pending = request(world)
				spoil(world.tasks[1])
				helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { false, true }, case)
				helpers.assert_true(world.logged("error", "MLX requirement operation pause", "cannot terminate"), case)
				helpers.assert_eq(world.log_count("error"), 1, case)
				assert_retained(world, case)
			end)
		end
	end)
end)

helpers.describe("MLX import probe join delegate", function()
	helpers.it("a probe that exits inside the signal is settled at once", function()
		with_world(function(world)
			world.terminate = function(task)
				task.on_done(15, "", "")
				return false
			end
			local pending = request(world)
			helpers.assert_eq({ pending.manager.pause_requirements(pending.owner) }, { true, true })
			helpers.assert_eq(world.log_count("error"), 0, "its exit is the proof, whatever the signal answered")
			assert_retired(world)
		end)
	end)

	helpers.it("the join delegate answers exactly true or false, whatever the signal answered", function()
		with_world(function(world)
			world.terminate = function() return nil end
			request(world)
			local task, join = world.tasks[1], world.adoptions[1].pause_join
			helpers.assert_eq(join(), false, "refused")
			local terminate = task.terminate
			task.terminate = nil
			helpers.assert_eq(join(), false, "no terminate method")
			task.terminate, world.terminate = terminate, true
			helpers.assert_eq(join(), false, "accepted, not exited")
			helpers.assert_eq(join(), false, "still waiting")
		end)
		with_world(function(world)
			world.terminate = function(task) return task.on_done(15, "", "") end
			request(world)
			helpers.assert_eq(world.adoptions[1].pause_join(), true, "exited inside the signal")
		end)
	end)

	helpers.it("the join delegate alone revokes the probe, and answers true once it is settled", function()
		with_world(function(world)
			request(world)
			local join = world.adoptions[1].pause_join
			helpers.assert_eq(join(), false)
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), true)
			helpers.assert_eq(#world.server_starts, 0, "a revoked probe authorizes nothing")
			helpers.assert_eq(join(), true)
			helpers.assert_eq(world.tasks[1].terminations, 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Refused Start =======
-- ================================
-- ================================

helpers.describe("MLX import probe whose start is refused", function()
	helpers.it("a refused start proven not running is released at once", function()
		for case, start in pairs({ ["false"] = false, ["raise"] = function() error("no fork") end }) do
			with_world(function(world)
				world.start, world.running = start, false
				local pending = request(world)
				helpers.assert_eq(pending.answer, false, case)
				helpers.assert_eq(pending.cancels, { { "task_start_refused" } }, case)
				helpers.assert_true(world.adapter_reported("MLX requirement check task start"), case)
				helpers.assert_eq(world.tasks[1].terminations, 0, case)
				assert_retired(world, case)
				helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false, case)
			end)
		end
	end)

	helpers.it("a refused start that may be running is signalled and kept until its completion", function()
		for case, running in pairs({
			["running"] = true,
			["unknown"] = function() return nil end,
			["probe raises"] = function() error("pid lost") end,
		}) do
			with_world(function(world)
				world.start, world.running = false, running
				local pending = request(world)
				helpers.assert_eq(pending.answer, false, case)
				helpers.assert_eq(pending.cancels, { { "task_start_refused" } }, case)
				helpers.assert_eq(world.tasks[1].terminations, 1, case)
				helpers.assert_true(world.logged("debug", "MLX requirement start refusal", "accepted"), case)
				helpers.assert_eq(world.logged("error", "MLX requirement start refusal", "pid lost"),
					case == "probe raises", case)
				helpers.assert_eq(world.log_count("error"), case == "probe raises" and 2 or 1, case)
				assert_retained(world, case)
				helpers.assert_eq(world.tasks[1].on_done(0, "", ""), true, case)
				helpers.assert_eq(#world.server_starts, 0, case)
				assert_retired(world, case)
			end)
		end
	end)

	helpers.it("a completion delivered inside a refused start proves the exit without authorizing anything", function()
		with_world(function(world)
			world.start = function(task)
				task.on_done(0, "", "")
				return false
			end
			local pending = request(world)
			helpers.assert_eq(pending.answer, false)
			helpers.assert_eq(pending.cancels, { { "task_start_refused" } })
			helpers.assert_eq({ #world.server_starts, world.tasks[1].terminations, world.tasks[1].probes }, { 0, 0, 0 })
			assert_retired(world)
		end)
	end)

	helpers.it("a probe that exits while its refused start is signalled authorizes nothing", function()
		with_world(function(world)
			world.start = false
			world.terminate = function(task)
				task.on_done(0, "", "")
				return true
			end
			local pending = request(world)
			helpers.assert_eq(#world.server_starts, 0)
			helpers.assert_eq(pending.cancels, { { "task_start_refused" } })
			assert_retired(world)
		end)
	end)
end)

helpers.describe("MLX import probe without a usable native task", function()
	helpers.it("a task that cannot be built ends the request, and its orphan completion is inert", function()
		with_world(function(world)
			world.on_construct = function() return false end
			local pending = request(world)
			helpers.assert_eq(pending.answer, false)
			helpers.assert_eq(pending.cancels, { { "task_construction_failed" } })
			helpers.assert_true(world.adapter_reported("MLX requirement check", "creation returned nil"))
			helpers.assert_eq(world.tasks[1].starts, 0)
			helpers.assert_eq(world.tasks[1].on_done(0, "", ""), false)
			assert_retired(world)
		end)
	end)

	helpers.it("a task whose running state cannot be asked is not proven stopped", function()
		for case, method in pairs({
			["absent"] = false,
			["not a function"] = setmetatable({}, { __call = function() return false end }),
			["unreadable"] = "raise",
		}) do
			with_world(function(world)
				world.start = function(task)
					if method == "raise" then
						task.isRunning = nil
						setmetatable(task, { __index = function() error("task gone") end })
					else
						task.isRunning = method
					end
					return false
				end
				request(world)
				helpers.assert_eq(world.tasks[1].terminations, 1, case)
				assert_retained(world, case)
			end)
		end
	end)
end)

helpers.describe("MLX import probe refused by its owner", function()
	helpers.it("a request paused while its task was built never starts it", function()
		with_world(function(world)
			local paused
			world.on_construct = function()
				paused = { world.manager.pause_requirements(world.owner) }
			end
			world.build()
			world.owner = world.manager.create_requirement_owner("startup")
			local cancels, on_cancel = Fixture.recorder()
			helpers.assert_eq(world.manager.check_requirements("m", nil, on_cancel,
				{ requirement_owner = world.owner }), false)
			helpers.assert_eq(paused, { true, true })
			helpers.assert_eq({ world.tasks[1].starts, world.tasks[1].terminations }, { 0, 1 })
			helpers.assert_true(world.logged("debug", "MLX requirement owner adoption refusal", "accepted"))
			helpers.assert_eq(#cancels, 0, "the pause already ended the request")
			helpers.assert_eq(world.finishes, { "MLX requirement cancellation" })
			helpers.assert_true(world.Registry.backend_idle("MLX"))
		end)
	end)

	helpers.it("a registry that refuses the probe ends the request with that reason", function()
		with_world(function(world)
			local begin_registry = world.Registry.new
			world.Registry.new = function(opts)
				local registry = begin_registry(opts)
				local begin = registry.begin
				registry.begin = function(capability)
					local operation, reason = begin(capability)
					operation.lifecycle.adopt = function() return false end
					return operation, reason
				end
				return registry
			end
			local pending = request(world)
			helpers.assert_eq(pending.answer, false)
			helpers.assert_eq(pending.cancels, { { "requirement_owner_adoption_refused" } })
			helpers.assert_eq(world.tasks[1].starts, 0)
		end)
	end)
end)
