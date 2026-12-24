--- tests/support/layouts/engine/managed_python_trace.lua

--- ==============================================================================
--- MODULE: Managed Python Trace Fixture
--- DESCRIPTION:
--- Replays one installation of Ergopti's own Python over scripted effects and
--- writes down every effect in order, so a test states the whole transaction:
--- what ran, what did not, and what the caller was told. Each effect can be
--- replaced; the default one succeeds.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.BYTES = 100
M.PARENT = "/data/runtime/python"
M.ROOT = M.PARENT .. "/cpython-3.11.1+20260101-x86_64-gnu"
M.STAGE = "/stage"
M.INTERPRETER = M.ROOT .. "/python/bin/python3"
M.PIN = { version = "3.11.1", build = "20260101", archives = {
	["x86_64-gnu"] = { url = "https://host/python.tar.gz", sha256 = "good", bytes = M.BYTES },
} }

--- A transfer whose physical retirement the test controls.
--- @param result any What settled_result answers.
--- @param overrides table|nil Replacements for its fields.
--- @return table operation Its `retire` field closes it and tells its listener.
function M.operation(result, overrides)
	local operation = { started = true, closed = false }
	function operation:is_settled() return self.closed end
	function operation:settled_result() return result end
	function operation:on_settled(listener) self.listener = listener; return true end
	function operation.retire()
		operation.closed = true
		operation.listener()
	end
	for key, value in pairs(overrides or {}) do operation[key] = value end
	return operation
end

--- Collaborators that succeed and write each effect in the trace.
--- @param trace table The ordered effects.
--- @param overrides table|nil Replacements by name.
--- @return table deps
function M.deps(trace, overrides)
	local function note(...) trace[#trace + 1] = table.concat({ ... }, " ") end
	local deps = {
		pin = M.PIN, data_dir = "/data",
		machine = function() return "x86_64" end,
		exists = function(path) return path == M.STAGE .. "/python/bin/python3" end,
		confirm = function(bytes) note("confirm", bytes); return true end,
		create_stage = function(root) note("stage", root); return M.STAGE, function() return true end end,
		download = function(url, path, bytes)
			note("download", url, path, bytes)
			return true, M.operation({ ok = true, status = 200 }, { closed = true })
		end,
		size = function(path) note("size", path); return M.BYTES end,
		sha256 = function(path, callback) note("sha256", path); callback("good", nil) end,
		unpack = function(archive, into, callback) note("unpack", archive, into); callback(true, nil) end,
		delete = function(path) note("delete", path); return true end,
		rename = function(from, to) note("rename", from, to); return true end,
		list = function(dir) note("list", dir); return {} end,
		remove_tree = function(path, callback) note("remove", path); callback(true) end,
	}
	for key, value in pairs(overrides or {}) do deps[key] = value end
	return deps
end

--- Runs one installation from a fresh module.
--- @param overrides table|nil Replacements of the collaborators.
--- @return table trace Every effect in order, then "done <ok> <value> <detail>" per answer.
--- @return table Managed The module that ran.
--- @return table deps
--- @return table logged How many lines each level got: { error, success }.
function M.install(overrides)
	local logged = { error = 0, success = 0 }
	local logger, previous = helpers.make_logger_stub(), package.loaded["core.logger.engine.shim"]
	for level in pairs(logged) do logger[level] = function() logged[level] = logged[level] + 1 end end
	package.loaded["core.logger.engine.shim"] = logger
	local loaded, Managed = pcall(helpers.fresh_module, "layouts.engine.managed_python")
	package.loaded["core.logger.engine.shim"] = previous
	assert(loaded, Managed)
	local trace = {}
	local deps = M.deps(trace, overrides)
	Managed.ensure(deps, M.recorder(trace))
	return trace, Managed, deps, logged
end

--- The callback that writes an answer in the trace.
--- @param trace table
--- @return function on_done
function M.recorder(trace)
	return function(ok, value, detail)
		trace[#trace + 1] = table.concat({ "done", tostring(ok), tostring(value), tostring(detail) }, " ")
	end
end

--- The part of a trace from its first entry that starts with `prefix`.
--- @param trace table
--- @param prefix string
--- @return table
function M.from(trace, prefix)
	local tail = {}
	for _, entry in ipairs(trace) do
		if #tail > 0 or entry:sub(1, #prefix) == prefix then tail[#tail + 1] = entry end
	end
	return tail
end

return M
