--- tests/support/ai/models_mutation/downloads/mlx_download_manager.lua

--- ==============================================================================
--- MODULE: MLX Download Manager Driver
--- DESCRIPTION:
--- Installs the downloader on a manager object of one world, and drives it: a
--- requested download up to its live log tail, and the session of a previous run
--- up to its reattached monitor.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json    = require("core.text.engine.json")
local State   = require("tests.support.ai.models_mutation.downloads.mlx_download_state")

local M = {}

local MODULE     = "ai.ui.menu.models.manager_mlx_download"
local render     = State.render
local render_all = State.render_all

--- Paths and process of the first download: the fake random source returns 4321.
M.LOG = "/tmp/hs_mlx_dl_4321.log"
M.EXIT = "/tmp/hs_mlx_dl_4321.log.exit"
M.PY = "/tmp/hs_mlx_dl_4321.py"
--- Session file shared by the launcher and the reattach paths.
M.SESSION = "/tmp/hs_mlx_active_download.json"

local PID = 4242

--- Attaches the manager object and its dependencies.
--- @param world table
local function attach_collaborators(world)
	local plan = world.plan
	world.deps = {
		active_tasks = {},
		update_icon = function(...)
			return world.event(select("#", ...) == 0 and "icon reset" or "icon " .. render_all(...), true)
		end,
		mark_download_aborted = function() return world.event("abort marked", true) end,
		clear_download_abort = function() return world.event("abort cleared", true) end,
	}
	if plan.active_tasks == false then world.deps.active_tasks = nil end
	world.obj = {}
	if plan.server ~= false then
		function world.obj.start_server(model, on_success, on_failure, options)
			world.server = { success = on_success, failure = on_failure, options = options }
			return world.event("server start " .. tostring(model), true)
		end
	end
	if plan.login ~= false then
		function world.obj.prompt_hf_login(callback, options)
			world.login = { answer = callback, options = options }
			return world.event("login prompt", true)
		end
	end
end

--- Installs the module under test.
--- @param world table
local function install_downloader(world)
	local plan = world.plan
	local presets = plan.presets
	if presets == nil then
		presets = { { families = { { models = { { name = "Model B",
			hardware_requirements = { mlx = { download_gb = 1 } } } } } } } }
	end
	require(MODULE).install({
		obj = world.obj,
		deps = world.deps,
		presets = presets,
		project_venv_python_escaped = plan.python or "/fixture/python",
		invalidate_installed_cache = function() return world.event("cache invalidated", true) end,
	})
end

--- Attaches the options of a request.
--- @param world table
local function attach_options(world)
	world.options = { is_current = function() return world.answer("is_current", world.current) end }
	if world.plan.lifecycle then
		world.options._requirement_lifecycle = {
			adopt = function(owner, pause, label)
				world.owner, world.pause = owner, pause
				return world.event("requirement adopt " .. tostring(label), true)
			end,
			settle = function(owner)
				helpers.assert_eq(owner, world.owner, "the adopted owner settles")
				return world.event("requirement settle", true)
			end,
		}
	end
end

--- Attaches the drivers of a requested download.
--- @param world table
local function attach_download(world)
	--- Requests one download of "Model B".
	--- @param options table|nil Options replacing the default ones.
	--- @return any result
	function world.pull(options)
		return world.obj.pull_model("Model B", "org/model-b",
			function(...) return world.event("success " .. render_all(...), true) end,
			function(...) return world.event("cancelled " .. render_all(...), true) end,
			options or world.options)
	end

	--- Streams the PID line, then ends the launcher cleanly.
	function world.detach()
		world.task("launcher").emit("__DLPID__:" .. PID .. "\n", "")
		return world.task("launcher").finish(0, "", "")
	end

	--- Starts one download up to its live log tail, then clears the journal.
	--- @param options table|nil Options replacing the default ones.
	function world.downloading(options)
		helpers.assert_eq(world.pull(options), true, "the download starts")
		world.detach()
		helpers.assert_eq(world.armed(), "3 30", "the poll and the stall timers are armed")
		world.take()
	end
end

--- Attaches the drivers of a reattached download.
--- @param world table
local function attach_reattachment(world)
	--- Writes the session a previous Hammerspoon left.
	--- @param fields table|nil Fields replacing the default ones; false removes one.
	--- @return table session
	function world.session_left(fields)
		local session = { model = "Model B", log_path = M.LOG, exit_path = M.EXIT,
			script_path = M.PY, pid = PID, repo = "org/model-b" }
		for key, value in pairs(fields or {}) do
			if value == false then session[key] = nil else session[key] = value end
		end
		world.files[M.SESSION] = Json.encode(session)
		return session
	end

	--- Reattaches to the session a previous Hammerspoon left.
	--- @param fields table|nil See session_left.
	--- @return any result
	function world.reattach(fields)
		return world.obj.reattach_download(world.session_left(fields), {
			is_current = world.options.is_current,
			-- A success carries no failure reason to compare.
			on_terminal = function(success, reason)
				return world.event("terminal " .. render(success) .. (success and "" or " | " .. render(reason)), true)
			end,
		})
	end

	--- Reattaches up to the live log tail, then clears the journal.
	--- @param fields table|nil See session_left.
	function world.reattached(fields)
		helpers.assert_eq(world.reattach(fields), true, "the monitor reattaches")
		helpers.assert_eq(world.armed(), "3", "the exit poll is armed")
		world.take()
	end
end

--- Attaches everything to one world whose ports are installed.
--- @param world table
function M.attach(world)
	attach_collaborators(world)
	install_downloader(world)
	attach_options(world)
	attach_download(world)
	attach_reattachment(world)
end

return M
