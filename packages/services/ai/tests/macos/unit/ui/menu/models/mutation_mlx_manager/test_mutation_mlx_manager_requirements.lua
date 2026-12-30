--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_requirements.lua

--- ==============================================================================
--- MODULE: MLX Requirement Flow
--- DESCRIPTION:
--- What check_requirements does once the runtime imports: it starts the server
--- of an installed model, downloads an absent one behind the shared system
--- check, and never goes on for a caller that no longer wants the answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world = Fixture.with_world

--- Builds a manager with one cached model "m" and records its caller.
--- @param world table
--- @param deps table|nil
--- @return table manager
--- @return table caller { successes, cancels, on_success, on_cancel }
local function prepare(world, deps)
	world.cache_model("org/cached")
	local manager = world.build(deps, Fixture.presets(Fixture.model("m", "org/cached")))
	local caller = {}
	caller.successes, caller.on_success = Fixture.recorder()
	caller.cancels, caller.on_cancel = Fixture.recorder()
	return manager, caller
end

--- Completes the import probe the way a healthy runtime does.
--- @param world table
--- @return any result What the native callback answered.
local function import_succeeds(world)
	helpers.assert_eq(#world.tasks, 1, "one import probe runs")
	return world.tasks[1].on_done(0, "", "")
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("MLX requirement admission", function()
	helpers.it("an ownership refusal gives its reason and starts nothing, with or without a listener", function()
		with_world(function(world)
			local manager, caller = prepare(world, { script_control = Fixture.script_control() })
			helpers.assert_eq(manager.check_requirements("m", caller.on_success, caller.on_cancel, "opts"), false)
			helpers.assert_eq(manager.check_requirements("m", nil, caller.on_cancel, { requirement_owner = {} }), false)
			helpers.assert_eq(caller.cancels, { { "missing_requirement_owner" }, { "invalid_requirement_owner" } })
			helpers.assert_eq(manager.check_requirements("m", caller.on_success, nil), false)
			helpers.assert_eq(world.log_count("error"), 0, "no listener is not a fault")
			manager.check_requirements("m", nil, function() error("listener broke") end)
			helpers.assert_true(world.logged("error", "MLX requirement ownership refusal", "listener broke"))
			helpers.assert_eq({ #world.tasks, #caller.successes }, { 0, 0 })
		end)
	end)

	helpers.it("no model needs nothing: success at once, without a probe", function()
		for _, target in ipairs({ "", false }) do
			with_world(function(world)
				local manager, caller = prepare(world)
				helpers.assert_eq(manager.check_requirements(target or nil, caller.on_success, caller.on_cancel), true)
				helpers.assert_eq(#caller.successes, 1)
				helpers.assert_eq({ #caller.cancels, #world.tasks }, { 0, 0 })
				helpers.assert_eq(world.finishes, { "MLX requirement success" })
			end)
		end
	end)

	helpers.it("a caller already stale is told so and nothing starts", function()
		for case, is_current in pairs({
			["false"] = function() return false end,
			["nil"] = function() return nil end,
			["truthy, not true"] = function() return 1 end,
			["raise"] = function() error("caller gone") end,
		}) do
			with_world(function(world)
				local manager, caller = prepare(world)
				helpers.assert_eq(manager.check_requirements("m", caller.on_success, caller.on_cancel,
					{ is_current = is_current }), false, case)
				helpers.assert_eq(caller.cancels, { { "stale" } }, case)
				helpers.assert_eq({ #caller.successes, #world.tasks }, { 0, 0 }, case)
				helpers.assert_eq(world.finishes, { "MLX requirement cancellation" }, case)
				if case == "raise" then
					helpers.assert_true(world.logged("error", "MLX caller requirement freshness check", "caller gone"))
				end
			end)
		end
	end)

	helpers.it("a caller that sets no freshness predicate stays current", function()
		for _, opts in ipairs({ {}, "no options" }) do
			with_world(function(world)
				local manager, caller = prepare(world)
				helpers.assert_eq(manager.check_requirements("m", caller.on_success, caller.on_cancel, opts), true)
				import_succeeds(world)
				helpers.assert_eq(#world.server_starts, 1)
				helpers.assert_eq(#caller.cancels, 0)
			end)
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Installed Model =======
-- ==================================
-- ==================================

helpers.describe("MLX requirement of an installed model", function()
	helpers.it("probes the pinned interpreter with the shipped import statement before anything else", function()
		with_world(function(world)
			local manager = prepare(world)
			helpers.assert_eq(manager.check_requirements("m"), true)
			local probe = world.tasks[1]
			helpers.assert_eq(probe.executable, "/bin/bash")
			helpers.assert_eq(probe.args,
				{ "-c", "\"" .. Fixture.VENV .. "/bin/python\" -c '" .. Fixture.PROBE .. "'" })
			helpers.assert_eq(probe.starts, 1)
			helpers.assert_eq(world.pinned(), 1, "the running probe cannot be garbage collected")
			helpers.assert_eq({ #world.server_starts, #world.pulls }, { 0, 0 })
			helpers.assert_true(world.logged("debug", "Checking MLX requirements", "model m"))
		end)
	end)

	helpers.it("starts its server with the caller's options and an exact lifecycle, without touching the caller's table",
		function()
			with_world(function(world)
				local manager, caller = prepare(world)
				local opts = { silent_notifications = true, is_current = function() return true end }
				local predicate = opts.is_current
				manager.check_requirements("m", caller.on_success, caller.on_cancel, opts)
				helpers.assert_eq(import_succeeds(world), true)
				helpers.assert_eq(#world.server_starts, 1)
				local start = world.server_starts[1]
				helpers.assert_eq(start.n, 4)
				helpers.assert_eq(start[1], "m")
				helpers.assert_eq(start[4].silent_notifications, true)
				helpers.assert_eq(start[4].is_current(), true)
				helpers.assert_true(start[4]._requirement_lifecycle.adopt({}, function() return true end, "server"),
					"the server can register its own tasks with the operation")
				helpers.assert_eq(opts, { silent_notifications = true, is_current = predicate })
				helpers.assert_eq({ #world.pulls, #caller.successes, #caller.cancels }, { 0, 0, 0 },
					"the server decides the outcome")
				helpers.assert_eq(start[2]("ready", 8080), true)
				helpers.assert_eq(caller.successes, { { "ready", 8080 } })
				helpers.assert_eq(start[3]("late"), false)
				helpers.assert_eq(#caller.cancels, 0, "one terminal per request")
				helpers.assert_true(world.logged("info", "model m is installed"))
			end)
		end)

	helpers.it("the outcome the server reports reaches the caller once, and the listener can refuse a success", function()
		with_world(function(world)
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel)
			import_succeeds(world)
			helpers.assert_eq(world.server_starts[1][3]("port busy", 3), true)
			helpers.assert_eq(caller.cancels, { { "port busy", 3 } })
			helpers.assert_eq(world.server_starts[1][2](), false, "a success after the cancellation is dropped")
			helpers.assert_eq(#caller.successes, 0)
		end)
		with_world(function(world)
			local manager = prepare(world)
			manager.check_requirements("m", function() return false end)
			import_succeeds(world)
			helpers.assert_eq(world.server_starts[1][2](), false)
		end)
	end)

	helpers.it("only an explicit false is a refused start", function()
		with_world(function(world)
			world.server = false
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel)
			import_succeeds(world)
			helpers.assert_eq(caller.cancels, { { "start_refused" } })
		end)
		with_world(function(world)
			world.server = nil
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel)
			helpers.assert_eq(import_succeeds(world), true)
			helpers.assert_eq(#caller.cancels, 0)
		end)
	end)
end)

helpers.describe("MLX requirement whose caller went away", function()
	helpers.it("a caller that turns stale at any step stops the flow there", function()
		-- Each case turns the caller stale from inside the step it names
		for case, spec in pairs({
			["during the probe"] = { model = "m" },
			["during the scan"] = { model = "m", in_scan = true },
			["during the scan of an absent model"] = { model = "absent", in_scan = true },
			["while the repository is resolved"] = { model = "absent", in_repo = true },
		}) do
			with_world(function(world)
				local current = true
				local manager, caller = prepare(world)
				world.repo = function()
					if spec.in_repo then current = false end
					return "org/absent"
				end
				manager.check_requirements(spec.model, caller.on_success, caller.on_cancel,
					{ is_current = function() return current end })
				local scan = manager.get_installed_models
				manager.get_installed_models = function()
					if spec.in_scan then current = false end
					return scan()
				end
				if not spec.in_scan and not spec.in_repo then current = false end
				local answer = import_succeeds(world)
				if case ~= "during the probe" then helpers.assert_eq(answer, false, case) end
				helpers.assert_eq({ #world.server_starts, #world.pulls }, { 0, 0 }, case)
				helpers.assert_eq(#world.repo_requests, spec.in_repo and 1 or 0, case)
				helpers.assert_eq(caller.cancels, { { "stale" } }, case)
			end)
		end
	end)

	helpers.it("a caller that turned stale while the server started is canceled, never told it succeeded", function()
		with_world(function(world)
			local current = true
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel,
				{ is_current = function() return current end })
			import_succeeds(world)
			current = false
			helpers.assert_eq(world.server_starts[1][4].is_current(), false)
			helpers.assert_eq(world.server_starts[1][2]("ready"), false)
			helpers.assert_eq(caller.cancels, { { "stale" } })
			helpers.assert_eq(#caller.successes, 0)
		end)
	end)
end)

helpers.describe("MLX requirement whose caller went away around the probe", function()
	helpers.it("a caller gone stale during the probe reads no model cache", function()
		with_world(function(world)
			local current = true
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel,
				{ is_current = function() return current end })
			current = false
			import_succeeds(world)
			helpers.assert_eq({ #world.listings, #world.server_starts, #world.pulls }, { 0, 0, 0 })
			helpers.assert_eq(caller.cancels, { { "stale" } })
		end)
	end)

	helpers.it("a caller gone stale right after the probe answered reads no model cache", function()
		with_world(function(world)
			-- Still wanted when the probe's answer is admitted, gone at the next question
			local answers = nil
			local manager, caller = prepare(world)
			manager.check_requirements("m", caller.on_success, caller.on_cancel, { is_current = function()
				if answers == nil then return true end
				answers = answers + 1
				return answers == 1
			end })
			answers = 0
			import_succeeds(world)
			helpers.assert_eq({ #world.listings, #world.server_starts, #world.pulls }, { 0, 0, 0 })
			helpers.assert_eq(caller.cancels, { { "stale" } })
		end)
	end)

	helpers.it("a paused request is no longer current even though its caller is", function()
		with_world(function(world)
			local manager, caller = prepare(world)
			local owner = manager.create_requirement_owner("startup")
			manager.check_requirements("m", caller.on_success, caller.on_cancel,
				{ requirement_owner = owner, is_current = function() return true end })
			import_succeeds(world)
			local start = world.server_starts[1]
			helpers.assert_eq(start[4].is_current(), true)
			helpers.assert_eq({ manager.pause_requirements(owner) }, { true, true })
			helpers.assert_eq(start[4].is_current(), false)
			helpers.assert_eq(start[2](), false)
			helpers.assert_eq({ #caller.successes, #caller.cancels }, { 0, 0 }, "a pause has its own notice")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Absent Model =======
-- ===============================
-- ===============================

helpers.describe("MLX requirement of a model not installed", function()
	helpers.it("without a repository it says the model is unavailable and cancels", function()
		for _, notify_raises in ipairs({ false, true }) do
			with_world(function(world)
				world.repo, world.notify_raises = nil, notify_raises
				local checks, on_check = Fixture.recorder()
				local manager, caller = prepare(world, { shared_system_check = on_check })
				manager.check_requirements("absent", caller.on_success, caller.on_cancel)
				import_succeeds(world)
				helpers.assert_eq(world.repo_requests, { "absent" })
				helpers.assert_eq(world.notices, { { "mlx.model_unavailable", "unavailable: absent", "error" } })
				helpers.assert_eq(caller.cancels, { { "unavailable" } })
				helpers.assert_eq({ #checks, #world.pulls }, { 0, 0 }, "nothing to size nor to download")
				helpers.assert_true(world.logged("warn", "model absent not detected"))
			end)
		end
	end)

	helpers.it("downloads directly when no system check is wired", function()
		for _, case in ipairs({ { true, true }, { false, false } }) do
			with_world(function(world)
				world.pull = case[1]
				local manager, caller = prepare(world)
				manager.check_requirements("absent", caller.on_success, caller.on_cancel, { tag = "kept" })
				helpers.assert_eq(import_succeeds(world), case[2])
				helpers.assert_eq(#world.pulls, 1)
				local pull = world.pulls[1]
				helpers.assert_eq({ pull.n, pull[1], pull[2], pull[5].tag }, { 5, "absent", "org/repo", "kept" })
				helpers.assert_eq(pull[3]("done"), true)
				helpers.assert_eq(caller.successes, { { "done" } })
				helpers.assert_eq(pull[4]("late"), false)
				helpers.assert_eq({ #world.server_starts, #caller.cancels }, { 0, 0 })
			end)
		end
		with_world(function(world)
			world.pull = nil
			local manager, caller = prepare(world)
			manager.check_requirements("absent", caller.on_success, caller.on_cancel)
			helpers.assert_eq(import_succeeds(world), true, "only an explicit false is a refusal")
			world.pulls[1][4]("declined")
			helpers.assert_eq(caller.cancels, { { "declined" } })
		end)
	end)
end)

helpers.describe("MLX requirement behind the shared system check", function()
	helpers.it("asks the shared system check first, and downloads only when it goes on", function()
		with_world(function(world)
			local checks = {}
			local manager, caller = prepare(world, { shared_system_check = function(...)
				checks[#checks + 1] = table.pack(...)
				return true
			end })
			manager.check_requirements("absent", caller.on_success, caller.on_cancel, { tag = "kept" })
			helpers.assert_eq(import_succeeds(world), true)
			helpers.assert_eq(#checks, 1)
			local check = checks[1]
			helpers.assert_eq({ check.n, check[1], check[2], check[3], check[6].tag },
				{ 6, "absent", "Apple MLX", "org/repo", "kept" })
			helpers.assert_eq(#world.pulls, 0, "the user has not agreed yet")
			world.pull = "download handle"
			helpers.assert_eq(check[4](), "download handle", "the check sees what the download answered")
			local pull = world.pulls[1]
			helpers.assert_eq({ pull.n, pull[1], pull[2] }, { 5, "absent", "org/repo" })
			helpers.assert_true(pull[5] == check[6], "one set of options for the whole request")
			helpers.assert_eq(pull[4]("network"), true)
			helpers.assert_eq(caller.cancels, { { "network" } })
			helpers.assert_eq(pull[3](), false)
			helpers.assert_eq(#caller.successes, 0)
		end)
		with_world(function(world)
			local decline
			local manager, caller = prepare(world, { shared_system_check = function(...)
				decline = select(5, ...)
				return true
			end })
			manager.check_requirements("absent", caller.on_success, caller.on_cancel)
			import_succeeds(world)
			decline("disk_insufficient")
			helpers.assert_eq(caller.cancels, { { "disk_insufficient" } })
		end)
	end)

	helpers.it("a download accepted through the system check still reports success", function()
		with_world(function(world)
			local manager, caller = prepare(world, { shared_system_check = function(...)
				return (select(4, ...))()
			end })
			manager.check_requirements("absent", caller.on_success, caller.on_cancel)
			helpers.assert_eq(import_succeeds(world), true)
			world.pulls[1][3]("downloaded")
			helpers.assert_eq(caller.successes, { { "downloaded" } })
		end)
	end)

	helpers.it("a system check that does not accept cancels the request", function()
		for case, check in pairs({
			["false"] = function() return false end,
			["nil"] = function() return nil end,
			["truthy, not true"] = function() return 1 end,
			["raise"] = function() error("no disk probe") end,
		}) do
			with_world(function(world)
				local manager, caller = prepare(world, { shared_system_check = check })
				manager.check_requirements("absent", caller.on_success, caller.on_cancel)
				helpers.assert_eq(import_succeeds(world), false, case)
				helpers.assert_eq(caller.cancels, { { "system_check_refused" } }, case)
				helpers.assert_eq(#world.pulls, 0, case)
				if case == "raise" then
					helpers.assert_true(world.logged("error", "MLX shared system check", "no disk probe"))
				end
			end)
		end
	end)
end)

helpers.describe("MLX requirement stale during the system check", function()
	helpers.it("a caller that turned stale during the system check gets no download", function()
		with_world(function(world)
			local current, go_on = true, nil
			local manager, caller = prepare(world, { shared_system_check = function(...)
				go_on = select(4, ...)
				return true
			end })
			manager.check_requirements("absent", caller.on_success, caller.on_cancel,
				{ is_current = function() return current end })
			import_succeeds(world)
			current = false
			helpers.assert_eq(go_on(), false)
			helpers.assert_eq(#world.pulls, 0)
			helpers.assert_eq(caller.cancels, { { "stale" } })
		end)
	end)
end)
