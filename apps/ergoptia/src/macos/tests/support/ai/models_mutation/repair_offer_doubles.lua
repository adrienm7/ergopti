--- tests/support/ai/models_mutation/repair_offer_doubles.lua

--- ==============================================================================
--- MODULE: MLX Repair Offer Doubles
--- DESCRIPTION:
--- The recording doubles of every collaborator of the MLX repair offer, and the
--- scriptable world they read at call time.
---
--- FEATURES & RATIONALE:
--- 1. Every native effect lands in one journal per collaborator.
--- 2. The managed network policy and its interpreter stay the real shared ones:
---    only the capabilities they receive are recorded on the way through.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.LOG_PATH = "/logs/today.log"
M.VENV = "/support/mlx-venv"





-- ================================
-- ================================
-- ======= 1/ World Doubles =======
-- ================================
-- ================================

--- Builds the scriptable state every double reads at call time.
--- @return table world
function M.new_world()
	return {
		logs = {}, deferred = {}, dialogs = {}, chooses = {}, spawns = {}, starts = 0,
		selects = {}, stops = {}, notices = {}, describes = {}, action_calls = {}, admitted_calls = {},
		status_calls = {}, reads = {}, shared = {}, python = {},
		commit = true, spawn_handle = true, start_result = true, select_result = true, stop_result = true,
		venv = M.VENV, log_path = M.LOG_PATH, admitted = true, failure_cause = nil,
		-- path -> { status, attributes }; unlisted paths are regular files
		statuses = {},
	}
end

--- Installs the logger, diagnosis and filesystem doubles.
--- @param world table
local function install_reading(world)
	local function record(level)
		return function(tag, fmt, ...)
			world.logs[#world.logs + 1] = { level, tag, string.format(fmt, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = {
		debug = record("debug"), info = record("info"), warn = record("warn"), error = record("error"),
		start = record("start"), success = record("success"),
		today_log_path = function() return world.log_path end,
	}
	package.loaded["ai.engine.local_servers.mlx_bootstrap_diagnosis"] = {
		NETWORK_KINDS = { certificate = true, proxy = true, host_blocked = true, offline = true, network_unknown = true },
		describe = function(cause, opts)
			world.describes[#world.describes + 1] = { cause = cause, opts = opts }
			return "BODY"
		end,
	}
	package.loaded["core.fs.engine.paths"] = {
		shared = function(rel)
			world.shared[#world.shared + 1] = rel
			if world.no_shared_path then return nil end
			return helpers.shared(rel)
		end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		read = function(path)
			world.reads[#world.reads + 1] = path
			if world.unreadable then return nil end
			local file = assert(io.open(path, "rb"))
			local text = file:read("*a")
			file:close()
			return text
		end,
		path_status = function(path)
			world.status_calls[#world.status_calls + 1] = path
			local scripted = world.statuses[path]
			if scripted then return scripted[1], scripted[2] end
			return "present", { mode = "file" }
		end,
	}
end

--- Installs the policy interpreter and the process and checker doubles.
--- @param world table
--- @param real_failure table Real shared failure interpreter.
local function install_native(world, real_failure)
	package.loaded["core.network.engine.failure"] = {
		new = function(policy)
			local real = real_failure.new(policy)
			return {
				actions = function(cause, capabilities)
					world.action_calls[#world.action_calls + 1] = { cause = cause, capabilities = capabilities }
					local scripted = world.actions
					if type(scripted) == "function" then return scripted(#world.action_calls) end
					return scripted or real.actions(cause, capabilities)
				end,
			}
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, callback)
			world.spawns[#world.spawns + 1] = { executable, args, callback }
			if world.spawn_throws then error("spawn refused", 0) end
			if not world.spawn_handle then return nil end
			return { start = function()
				world.starts = world.starts + 1
				return world.start_result
			end }
		end,
	}
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = {
		venv_dir = function()
			if world.venv_throws then error("venv refused", 0) end
			return world.venv
		end,
		get_failure_cause = function()
			if world.cause_throws then error("cause refused", 0) end
			return world.failure_cause
		end,
		failure_action_admitted = function(revision)
			world.admitted_calls[#world.admitted_calls + 1] = { revision }
			if type(world.admitted) == "function" then return world.admitted(#world.admitted_calls, revision) end
			return world.admitted
		end,
	}
end

--- Installs the router, menu and locale doubles.
--- @param world table
local function install_owners(world)
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return "T:" .. key end,
		format = function(key, ...) return "F:" .. key .. "(" .. table.concat({ ... }, ",") .. ")" end,
	}
	package.loaded["ai.ui.menu.runtime_install_offer"] = {
		select_mlx = function(done, opts)
			world.selects[#world.selects + 1] = { done = done, opts = opts }
			if world.select_throws then error("selection refused", 0) end
			return world.select_result
		end,
	}
	package.loaded["ai.ui.menu"] = {
		stop_mlx_server = function(on_settled)
			world.stops[#world.stops + 1] = on_settled
			if world.on_stop then world.on_stop(on_settled) end
			return world.stop_result
		end,
	}
end

--- Installs the dialog, notification and scheduling doubles.
--- @param world table
local function install_surfaces(world)
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			local args = table.pack(...)
			world.dialogs[#world.dialogs + 1] = args
			if world.during_dialog then world.during_dialog() end
			if world.dialog_throws then error("alert refused", 0) end
			if world.answer == "primary" then return args[3] end
			return world.answer
		end,
		choose = function(...)
			world.chooses[#world.chooses + 1] = table.pack(...)
			if world.during_dialog then world.during_dialog() end
			if world.dialog_throws then error("chooser refused", 0) end
			return world.choice
		end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(...)
			world.notices[#world.notices + 1] = table.pack(...)
			if world.notify_throws then error("notify refused", 0) end
		end,
	}
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, callback, label)
			world.deferred[#world.deferred + 1] = { delay = delay, callback = callback, label = label }
			return world.commit
		end,
	}
	package.loaded["ai.ui.python_runtime_offer"] = {
		offer = function(...)
			world.python[#world.python + 1] = table.pack(...)
			return true
		end,
	}
end

--- Installs every double into package.loaded.
--- @param world table
--- @param real_failure table Real shared failure interpreter.
function M.install(world, real_failure)
	install_reading(world)
	install_native(world, real_failure)
	install_owners(world)
	install_surfaces(world)
end

return M
