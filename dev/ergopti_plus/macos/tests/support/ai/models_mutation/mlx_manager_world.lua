--- tests/support/ai/models_mutation/mlx_manager_world.lua

--- ==============================================================================
--- MODULE: MLX Manager World
--- DESCRIPTION:
--- Runs the real MLX models manager (ai/ui/menu/models/manager_mlx.lua) over a
--- modelled Mac, for the test_mutation_mlx_manager_* files. Everything the
--- manager can touch is a double that records what it received, so a test
--- asserts observable effects only.
---
--- FEATURES & RATIONALE:
--- 1. Real collaborators where the contract lives between modules: the
---    requirement registry, the task lifecycle adapter and the bootstrap
---    diagnosis are the shipped ones. The registry is only watched: the exact
---    delegate the manager gives it can be called the way the registry would.
--- 2. A native task model: start, terminate and isRunning answer what a test
---    chooses (a value, a raise, or a function run inside the native call), and
---    completion is delivered when the test says so.
--- 3. A virtual Hugging Face cache: files and folders are declared by path, and
---    every read is recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.ai.models_mutation.mlx_manager_doubles")

local OWNED_MODULES = {
	"core.logger.engine.logger",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"core.fs.engine.dir",
	"core.process.adapters.task_lifecycle",
	"ai.engine.api.common",
	"ai.engine.api.mlx",
	"ai.engine.local_servers.mlx_bootstrap_diagnosis",
	"ai.engine.local_servers.mlx_deps_checker",
	"ai.ui.menu.requirement_operation_registry",
	"ai.ui.menu.models.manager_mlx",
	"ai.ui.menu.models.manager_mlx_download",
	"ai.ui.menu.models.manager_mlx_hf",
	"ai.ui.menu.models.manager_mlx_server",
	"ai.ui.menu.models.mlx_repair_offer",
}

local M = {}

M.HOME = "/Users/fixture"
M.HUB = M.HOME .. "/.cache/huggingface/hub/"
M.VENV = "/Users/fixture/venv"
M.PROBE = "import mlx_fixture"





-- ==============================
-- ==============================
-- ======= 1/ World Parts =======
-- ==============================
-- ==============================

--- The modelled Mac before a test changes it.
--- @return table world
local function new_world()
	return {
		logs = {}, notices = {}, offers = {}, tasks = {}, stats = {}, listings = {},
		contexts = {}, repo_requests = {}, server_starts = {}, pulls = {},
		owner_labels = {}, adoptions = {}, finishes = {},
		-- The machine: an installed runtime, an empty model cache
		now = 1000, home = M.HOME, files = { [M.VENV .. "/bin/python"] = { mode = "file" } }, folders = {},
		checker = {
			venv_dir = function() return M.VENV end,
			import_probe = function() return M.PROBE end,
		},
		-- Native and collaborator answers
		start = true, terminate = true, running = true,
		repo = "org/repo", server = true, pull = true, offer = true,
	}
end

--- Adds what a test uses to build the manager and fill its cache.
--- @param world table
local function add_builders(world)
	--- Creates the manager under test.
	--- @param deps table|nil
	--- @param presets table|nil
	--- @return table manager
	function world.build(deps, presets)
		package.loaded["ai.engine.local_servers.mlx_deps_checker"] = world.checker
		world.module = require("ai.ui.menu.models.manager_mlx")
		world.manager = world.module.new(deps or {}, presets or {})
		return world.manager
	end

	--- Declares the one cached snapshot of a repository with its weight file.
	--- @param repo string "org/name"
	--- @param weight table|nil File attributes, a plausible weight by default.
	function world.cache_model(repo, weight)
		local snapshots = M.HUB .. "models--" .. repo:gsub("/", "--") .. "/snapshots"
		world.files[snapshots] = { mode = "directory" }
		world.folders[snapshots] = { "commit" }
		world.files[snapshots .. "/commit"] = { mode = "directory" }
		world.folders[snapshots .. "/commit"] = { "model.safetensors" }
		world.files[snapshots .. "/commit/model.safetensors"] = weight or { mode = "file", size = 50000 }
	end
end

--- Adds what a test asks about logs and pinned tasks.
--- @param world table
local function add_queries(world)
	--- Tells whether a module logged a line holding every given fact.
	--- @param module_name string
	--- @param level string
	--- @param ... string Plain substrings.
	--- @return boolean
	function world.logged_by(module_name, level, ...)
		for _, line in ipairs(world.logs) do
			local found = line.level == level and line.module == module_name
			for _, fact in ipairs({ ... }) do
				found = found and line.text:find(fact, 1, true) ~= nil
			end
			if found then return true end
		end
		return false
	end

	--- Tells whether the manager itself logged a line holding every given fact.
	--- @param level string
	--- @param ... string Plain substrings.
	--- @return boolean
	function world.logged(level, ...)
		return world.logged_by("menu_llm.mlx", level, ...)
	end

	--- Tells whether the native task adapter reported a failure of an operation.
	--- @param ... string Plain substrings.
	--- @return boolean
	function world.adapter_reported(...)
		return world.logged_by("core.process.adapters.task_lifecycle", "error", ...)
	end

	--- Counts the log lines of a level.
	--- @param level string
	--- @return integer
	function world.log_count(level)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level then count = count + 1 end
		end
		return count
	end

	--- Counts the native tasks still pinned against garbage collection.
	--- @return integer
	function world.pinned()
		local count = 0
		for _, pin in pairs(world.module._active_tasks) do
			if pin == true then count = count + 1 end
		end
		return count
	end
end





-- ==============================
-- ==============================
-- ======= 2/ World Entry =======
-- ==============================
-- ==============================

--- Runs one test over a fresh modelled Mac, then restores every global.
--- @param callback function Receives the world; `world.build(deps, presets)`
---   loads and creates the manager.
function M.with_world(callback)
	local saved_hs, saved_getenv = _G.hs, os.getenv
	local world = new_world()
	add_builders(world)
	add_queries(world)
	local outcome = table.pack(xpcall(function()
		helpers.with_fresh_modules(OWNED_MODULES, function()
			os.getenv = function(name)
				if name == "HOME" then return world.home end
				return saved_getenv(name)
			end
			_G.hs = Doubles.native_surface(world)
			Doubles.install(world)
			callback(world)
		end)
	end, debug.traceback))
	_G.hs, os.getenv = saved_hs, saved_getenv
	if not outcome[1] then error(outcome[2], 0) end
end

--- Asserts that no task is pinned and no operation is owned any more.
--- @param world table
--- @param case string|nil
function M.assert_retired(world, case)
	helpers.assert_eq(world.pinned(), 0, (case or "") .. " no pinned task")
	helpers.assert_true(world.Registry.backend_idle("MLX"), (case or "") .. " no owned operation")
end

--- Asserts that the task is still pinned and owned.
--- @param world table
--- @param case string|nil
function M.assert_retained(world, case)
	helpers.assert_eq(world.pinned(), 1, (case or "") .. " pinned task")
	helpers.assert_eq(world.Registry.backend_idle("MLX"), false, (case or "") .. " owned operation")
end

--- One preset list holding the given models in a single family.
--- @param ... table Models.
--- @return table presets
function M.presets(...)
	return { { families = { { models = { ... } } } } }
end

--- One preset model served from Hugging Face.
--- @param name string
--- @param repo string
--- @return table model
function M.model(name, repo)
	return { name = name, urls = { mlx = "https://huggingface.co/" .. repo } }
end

--- A script-control double accepting pause owners.
--- @param overrides table|nil Methods replacing the healthy ones.
--- @return table control `control.owners[name]` holds what was registered.
function M.script_control(overrides)
	local control = { owners = {}, paused = false, pending = false }
	control.is_paused = function() return control.paused end
	control.is_pause_transition_pending = function() return control.pending end
	control.register_pause_owner = function(name, owner)
		control.owners[name] = owner
		return true
	end
	for key, value in pairs(overrides or {}) do control[key] = value end
	return control
end

--- Records every call of a callback.
--- @return table calls Array of packed arguments.
--- @return function callback
function M.recorder()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = { ... } end
end

return M
