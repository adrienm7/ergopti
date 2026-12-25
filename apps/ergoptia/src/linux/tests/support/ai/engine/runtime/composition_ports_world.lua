--- tests/support/ai/engine/runtime/composition_ports_world.lua

--- ==============================================================================
--- MODULE: Runtime Composition Ports World
--- DESCRIPTION:
--- Controlled file, process, HTTP, seal and retention owners around the real
--- runtime composition. The shared repair controller is replaced by its own
--- arguments, so a case calls each port the controller would receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.ai.engine.runtime.recording_logger")

local M = {}

M.RELEASE = "/data/runtimes/pinned"
M.TREE = M.RELEASE .. "/tree"

local TIMINGS = { ["llm.dependency_bootstrap_timeout_ms"] = 100, ["llm.local_server_probe_timeout_ms"] = 25,
	["llm.install_ancestry_reuse_ms"] = 7, ["ui.ollama_deps_poll_ms"] = 10 }

--- A native operation nobody settles, told apart by its name.
local function operation(name) return { name = name, started = true } end

--- Runs a body with some modules replaced, then puts the originals back.
--- @param doubles table Module name -> replacement.
--- @param body function
--- @return any result
function M.with_modules(doubles, body)
	local previous = {}
	for name, double in pairs(doubles) do previous[name], package.loaded[name] = package.loaded[name] or false, double end
	local ok, result = pcall(body)
	for name, original in pairs(previous) do package.loaded[name] = original or nil end
	if not ok then error(result, 0) end
	return result
end

local function source_owner(world)
	return {
		current = function(snapshot)
			world.snapshot = snapshot
			world.source_checks = (world.source_checks or 0) + 1
			if world.source_checks == world.source_lost_at then return false end
			return world.source_answer
		end,
		publish = function() end, app_capture = function() end, app_current = function() end,
		compensate = function() end,
	}
end

local function resolver(world)
	return {
		plan = function() return world.plan end,
		current = function()
			world.resolver_checks = (world.resolver_checks or 0) + 1
			return world.resolver_checks ~= world.resolver_lost_at
		end,
	}
end

local function seal(world)
	return {
		NAME = "tree.seal", command = function(files) return "hasher", files end,
		digests = function(result) return result.digests, result.reason end,
		encode = function(tree, digests, archive)
			world.encoded = { tree = tree, digests = digests, archive = archive }
			return world.rendered
		end,
		matches = function(text, tree, digests, archive)
			world.compared = { text = text, tree = tree, digests = digests, archive = archive }
			return world.matching, world.mismatch
		end,
		read = function(path) world.seal_read = path; return world.seal_text, world.seal_missing end,
		write = function(path, text) world.sealed = { path = path, text = text }; return world.seal_accepted end,
	}
end

local function process(world)
	return {
		start = function(program, args, options, done)
			world.hash = { program = program, args = args, options = options, done = done }
			return operation("hash")
		end,
		start_service = function(program, args, options, done)
			world.service = operation("service")
			world.service.cancel = function(self) world.cancelled = self end
			if world.service_pid then world.service.pid = function() return world.service_pid end end
			world.started = { program = program, args = args, options = options, done = done }
			return world.service
		end,
	}
end

--- The complete dependencies of the composition over one world.
--- @param world table
--- @return table deps
function M.deps(world)
	return {
		source = source_owner(world), resolver = resolver(world), seal = seal(world), process = process(world),
		installed = { capture = function(owner) world.captured = owner; return world.installed end },
		file_factory = { name = "files" }, archive_factory = { name = "archive" },
		admission = { new = function(...)
			world.admission = { ... }
			return world.files, world.files_reason
		end },
		install_phase = { start = function(ports, options, done)
			world.phase = { ports = ports, options = options, done = done }
			return operation("phase")
		end },
		http = { get_owned = function(url, headers, options, done)
			world.request = { url = url, headers = headers, options = options, done = done }
			return operation("http")
		end },
		owned_timer = { after = function() end, now_ms = function() return 0 end },
		timings = { ms = function(section, key) return assert(TIMINGS[section .. "." .. key]) end,
			count = function() return 60 end },
		free_space = { free_bytes = function(path) world.measured = path; return world.free, world.free_reason end },
		environment = function() return world.environment end,
		serve_environment = { "OLLAMA_NO_CLOUD=1" },
		listeners = {
			listening = function(port) world.listened = port; return world.listening, world.listening_reason end,
			owned = function(port, pid) world.owned = { port = port, pid = pid }; return world.owner, world.owner_reason end,
		},
		retention = {
			stale = function(plan) world.stale_plan = plan; return world.stale, world.stale_reason end,
			remove = function(paths, owner, timeout, label)
				world.removed[#world.removed + 1] = { paths = paths, process = owner, timeout = timeout, label = label }
				return world.removal
			end,
		},
		install_window = world.install_window, network = world.network,
	}
end

--- Builds the healthy world: an installed release, room to install, a free port.
--- @return table world
function M.new()
	local world = {
		source_answer = true, installed = { status = "installed" }, files = { name = "admitted files" },
		plan = { asset = { version = "1.2.3", sha256 = "archive digest", bytes = 40, unpacked_bytes = 300 },
			parent = M.RELEASE, directory = M.TREE },
		tree = { M.TREE .. "/bin", M.TREE .. "/lib" }, free = 1000, environment = { "PATH=/usr/bin" },
		seal_text = "seal text", rendered = "rendered seal", seal_accepted = true, matching = true,
		listening = {}, owner = true, stale = {}, removed = {}, left = 50, checks = 0, answers = {},
		service_pid = 4242,
	}
	world.log = RecordingLogger.attach(world)
	world.budget = { remaining_ms = function() return world.left end }
	world.runtime = { files = function() return world.tree end }
	--- The caller's authorization; the check named by lost_at answers world.lost.
	function world.authorized()
		world.checks = world.checks + 1
		if world.checks == world.lost_at then
			if world.lost == "raise" then error("fixture authorization raised") end
			return world.lost or false
		end
		return true
	end
	function world.done(result) world.answers[#world.answers + 1] = result end
	return world
end

--- Loads a private composition whose controller is its own arguments.
--- @param world table
--- @param deps table|nil Replaces M.deps(world).
--- @return table controller { ports, policy }
function M.compose(world, deps)
	return M.with_modules({
		["ai.engine.local_servers.runtime_repair"] = { new = function(ports, policy)
			return { ports = ports, policy = policy }
		end },
		["core.logger.engine.shim"] = world.log,
	}, function()
		return helpers.fresh_module("ai.engine.local_servers.runtime_composition").new(deps or M.deps(world))
	end)
end

return M
