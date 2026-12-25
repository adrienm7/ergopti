--- tests/support/ai/models_mutation/mlx_manager_doubles.lua

--- ==============================================================================
--- MODULE: MLX Manager Collaborator Doubles
--- DESCRIPTION:
--- Recording doubles of everything the MLX models manager can touch, installed
--- by the modelled Mac of mlx_manager_world.lua. Each one writes what it
--- received into the world and answers what the test scripted there.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}





-- =================================
-- =================================
-- ======= 1/ Native Surface =======
-- =================================
-- =================================

--- Answers a scripted native call.
--- @param answer any A function run inside the call, or the value it returns.
--- @param ... any Arguments of the native call.
--- @return any
local function scripted(answer, ...)
	if type(answer) == "function" then return answer(...) end
	return answer
end

--- Builds the native hs surface: clock, file attributes and tasks.
--- @param world table
--- @return table hs
function M.native_surface(world)
	return {
		timer = { secondsSinceEpoch = function() return world.now end },
		fs = {
			attributes = function(path, name)
				world.stats[#world.stats + 1] = path
				local entry = world.files[path]
				if entry ~= nil and name ~= nil then return entry[name] end
				return entry
			end,
		},
		task = {
			new = function(executable, on_done, args)
				local task = {
					executable = executable, on_done = on_done, args = args,
					starts = 0, terminations = 0, probes = 0,
				}
				function task:start()
					self.starts = self.starts + 1
					return scripted(world.start, self)
				end
				function task:terminate()
					self.terminations = self.terminations + 1
					return scripted(world.terminate, self)
				end
				function task:isRunning()
					self.probes = self.probes + 1
					return scripted(world.running, self)
				end
				world.tasks[#world.tasks + 1] = task
				if world.on_construct and world.on_construct(task) == false then return nil end
				return helpers.attach_native_task_environment(task)
			end,
		},
	}
end





-- =================================
-- =================================
-- ======= 2/ Module Doubles =======
-- =================================
-- =================================

--- A logger that keeps each formatted line, with the shipped callback contract.
--- @param world table
--- @return table logger
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module_name, template, ...)
			world.logs[#world.logs + 1] = {
				level = level, module = module_name, text = string.format(template, ...),
			}
		end
	end
	logger.callback = function(module_name, label, fn, ...)
		if type(fn) ~= "function" then
			logger.error(module_name, "Callback '%s' is not callable.", tostring(label))
			return false, "not callable"
		end
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			logger.error(module_name, "Callback '%s' raised: %s.", tostring(label), tostring(results[2]))
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- Wraps the shipped registry so a test sees what the manager hands it.
--- @param world table
local function watch_registry(world)
	local Registry = require("ai.ui.menu.requirement_operation_registry")
	local new = Registry.new
	Registry.new = function(opts)
		world.registry_opts = opts
		local registry = new(opts)
		local create_owner, begin = registry.create_owner, registry.begin
		registry.create_owner = function(label)
			world.owner_labels[#world.owner_labels + 1] = label
			return create_owner(label)
		end
		registry.begin = function(capability)
			local operation, reason = begin(capability)
			if operation == nil then return operation, reason end
			local adopt, finish = operation.lifecycle.adopt, operation.finish
			operation.lifecycle.adopt = function(child, pause_join, label)
				world.adoptions[#world.adoptions + 1] = {
					child = child, pause_join = pause_join, label = label,
				}
				return adopt(child, pause_join, label)
			end
			operation.finish = function(callback, label, ...)
				local accepted = finish(callback, label, ...)
				world.finishes[#world.finishes + 1] = label
				return accepted
			end
			return operation, reason
		end
		return registry
	end
	world.Registry = Registry
end

--- Installs the platform services the manager requires.
--- @param world table
local function install_platform(world)
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, kind)
			world.notices[#world.notices + 1] = { title, body, kind }
			if world.notify_raises then error("no notification centre") end
			return true
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key)
			return key == "mlx.model_unavailable_body" and "unavailable: %s" or key
		end,
	}
	package.loaded["core.fs.engine.dir"] = {
		entries = function(path)
			world.listings[#world.listings + 1] = path
			return world.folders[path] or {}
		end,
	}
end

--- Installs the MLX modules the manager composes.
--- @param world table
local function install_siblings(world)
	package.loaded["ai.engine.api.common"] = {}
	package.loaded["ai.engine.api.mlx"] = {}
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = world.checker
	package.loaded["ai.ui.menu.models.mlx_repair_offer"] = {
		offer = function(cause)
			world.offers[#world.offers + 1] = cause == nil and "no cause" or cause
			return scripted(world.offer, cause)
		end,
	}
	package.loaded["ai.ui.menu.models.manager_mlx_hf"] = {
		install = function(ctx)
			world.contexts.hf = ctx
			ctx.obj.get_mlx_repo = function(model)
				world.repo_requests[#world.repo_requests + 1] = model
				return scripted(world.repo, model)
			end
		end,
	}
	package.loaded["ai.ui.menu.models.manager_mlx_server"] = {
		install = function(ctx)
			world.contexts.server = ctx
			ctx.obj.start_server = function(...)
				world.server_starts[#world.server_starts + 1] = table.pack(...)
				return scripted(world.server, ...)
			end
		end,
	}
	package.loaded["ai.ui.menu.models.manager_mlx_download"] = {
		install = function(ctx)
			world.contexts.download = ctx
			ctx.obj.pull_model = function(...)
				world.pulls[#world.pulls + 1] = table.pack(...)
				return scripted(world.pull, ...)
			end
		end,
	}
end

--- Installs every double, then watches the shipped requirement registry.
--- @param world table
function M.install(world)
	install_platform(world)
	install_siblings(world)
	watch_registry(world)
end

return M
