--- tests/support/layouts/engine/registry/registry_ports_stage.lua

--- ==============================================================================
--- MODULE: Layout Registry Native Ports Stage (Linux)
--- DESCRIPTION:
--- Loads the layout registry over recorded adapters, so a test can ask the
--- daemon's own collaborators (default_deps, the managed Python) what they send
--- to curl, git, tar and the disk, and hand them each answer. The shared
--- defaults are read from the real files.
--- ==============================================================================

local Logged = require("tests.support.layouts.engine.logged_module")

local M = {}

M.DIR = "/cfg/layouts/"
M.TOOLS = "/trusted/"

--- A real module with some of its functions replaced.
local function over(name, replaced)
	return setmetatable(replaced, { __index = require(name) })
end

--- Adapters that write each call in the stage's trace and answer from it.
local function adapters(stage)
	local function note(...) stage.trace[#stage.trace + 1] = table.concat({ ... }, " ") end
	local real_read = require("core.fs.adapters.file_system").read
	return {
		["core.fs.adapters.file_system"] = over("core.fs.adapters.file_system", {
			read = function(path)
				if stage.files[path] ~= nil then return stage.files[path] or nil end
				return real_read(path)
			end,
			exists = function(path) return stage.files[path] ~= nil end,
			write = function(path, content) note("write", path); stage.files[path] = content; return stage.write_ok, "ENOSPC" end,
			delete = function(path) note("delete", path); stage.files[path] = nil; return true end,
			read_with_status = function(path) note("inspect", path); return stage.inspected[1], stage.inspected[2], stage.inspected[3] end,
			write_if_unchanged = function(path, content, expected)
				note("replace", path)
				stage.replaced = { content = content, expected = expected }
				return "replaced"
			end,
		}),
		["core.fs.adapters.file_digest"] = over("core.fs.adapters.file_digest", {
			sha256 = function(path, options, callback) note("digest", path); stage.digest_options = options; callback(stage.digest[1], stage.digest[2]) end,
		}),
		["core.network.adapters.http_client"] = over("core.network.adapters.http_client", {
			get = function(url, headers, options, callback)
				note("get", url)
				stage.request = { headers = headers, options = options, answer = callback }
			end,
			download = function(url, headers, path, options, callback)
				note("download", url, path)
				stage.request = { headers = headers, options = options, answer = callback }
				if stage.immediate then callback(stage.immediate) end
				return stage.dispatched
			end,
		}),
		["core.network.engine.failure"] = over("core.network.engine.failure", {
			report = function(_, receipt, _, _, owner) if receipt ~= nil then return { receipt = receipt, owner = owner } end end,
		}),
		["core.process.adapters.shell_runner"] = over("core.process.adapters.shell_runner", {
			run = function(command) note("shell", command); return stage.shell_ok end,
			has_command = function(name, external) note("has", name, tostring(external)); return stage.has end,
		}),
		["core.process.adapters.runner"] = over("core.process.adapters.runner", {
			run = function(program, args, options, callback)
				note("run", program, table.concat(args, " "))
				stage.child = { options = options, answer = callback }
				if stage.immediate_child then callback(stage.immediate_child) end
				return stage.child_started
			end,
			is_settled = function() if stage.settled == "raise" then error("gone", 0) end return stage.settled end,
		}),
		["core.process.engine.system_commands"] = over("core.process.engine.system_commands", {
			path = function(name) return M.TOOLS .. name end,
		}),
		["settings.engine.paths"] = over("settings.engine.paths", {
			config = function(name) return "/cfg/" .. name end, data = function() return "/data" end,
			cache = function(name) return "/cache" .. name end,
		}),
		["core.fs.engine.paths"] = over("core.fs.engine.paths", { driver_root = function() return "/driver" end }),
	}
end

--- A fresh registry over recorded adapters.
--- @param answers table|nil Stage answers replaced.
--- @return table registry
--- @return table stage
function M.new(answers)
	local stage = { trace = {}, files = {}, write_ok = true, shell_ok = true, has = true, digest = { "digest" }, dispatched = true,
		child_started = true, settled = true, inspected = { "old", "ok" } }
	for key, value in pairs(answers or {}) do stage[key] = value end
	local R, logged = Logged.load("layouts.engine.registry.registry", adapters(stage))
	stage.logged = logged
	--- Runs a body with the modules the registry asks for when it needs them.
	function stage.with(doubles, body)
		local all = {
			["core.lifecycle.engine.installation"] = { is_source_run = function() return stage.source_run end },
			["updater.engine.installer"] = { resolve = function(path) stage.resolved = path; return { kind = "package" } end },
		}
		for name, double in pairs(doubles or {}) do all[name] = double end
		return Logged.with(all, body)
	end
	--- The daemon's collaborators, built with those modules.
	function stage.deps(doubles)
		return stage.with(doubles, function() return R._default_deps(assert(R.settings())) end)
	end
	return R, stage
end

--- Keeps every answer a callback gets, with its count.
--- @return table answers
--- @return function callback
function M.answers()
	local answers = {}
	return answers, function(...) answers[#answers + 1] = { n = select("#", ...), ... } end
end

return M
