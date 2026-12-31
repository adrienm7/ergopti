--- tests/support/ai/engine/api/network_env_world.lua

--- ==============================================================================
--- MODULE: Network Environment Over Scripted Bundle Data
--- DESCRIPTION:
--- Loads the real module from where it is installed and answers the reads of its
--- shared data files with scripted bytes, so each refusal is exercised on the
--- module the drivers load.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.OVERRIDE = '{"schema_version":1,"storage_key":"network.proxy_override","default":"","direct":"direct"}'

--- The scripted answer for a path, or nil to read the real file.
local function scripted(world, path)
	for name, bytes in pairs(world.files) do
		if path:sub(-#name) == name then return true, bytes end
	end
	return false
end

--- A readable handle over fixed bytes that records its own closing.
local function handle(world, bytes)
	return {
		read = function() return bytes or nil end,
		close = function() world.closed = world.closed + 1; return true end,
	}
end

--- Runs body over a freshly loaded module.
--- @param files table File name to bytes, false for an unreadable file.
--- @param body function fn(NetworkEnv, world)
function M.with(files, body)
	helpers.with_stub_scope({ "ai.engine.api.network_env", "core.fs.adapters.file_system",
		"core.fs.adapters.storage" }, function()
		local world = { files = files, closed = 0, stored = nil, absent = {}, unowned_refusals = 0 }
		local real = require("core.fs.adapters.file_system")
		package.loaded["core.fs.adapters.file_system"] = setmetatable({
			read_with_status = function(path, report)
				local found, bytes = scripted(world, path)
				if not found then return real.read_with_status(path, report) end
				if bytes == "raise" then error("refused") end
				if bytes then return bytes, "ok" end
				if report then report("open") else world.unowned_refusals = world.unowned_refusals + 1 end
				return nil, "error"
			end,
			exists = function(path)
				for _, name in ipairs(world.absent) do
					if path:sub(-#name) == name then return false end
				end
				return real.exists(path)
			end,
		}, { __index = real })
		package.loaded["core.fs.adapters.storage"] = { get = function() return world.stored end }
		local open = io.open
		io.open = function(path, mode)
			local found, bytes = scripted(world, path)
			if found then return handle(world, bytes) end
			return open(path, mode)
		end
		local ok, err = xpcall(function()
			package.loaded["ai.engine.api.network_env"] = nil
			body(require("ai.engine.api.network_env"), world)
		end, debug.traceback)
		io.open = open
		if not ok then error(err, 0) end
	end)
end

--- Runs a call while the module cannot find the bundle it was loaded from.
function M.without_bundle(call)
	local native = debug.getinfo
	debug.getinfo = function(subject, what)
		if subject == 1 and what == "S" then return { source = "@/elsewhere/loader" } end
		if type(subject) == "number" then subject = subject + 1 end
		local observed = native(subject, what)
		return observed
	end
	local outcome = table.pack(pcall(call))
	debug.getinfo = native
	assert(outcome[1], outcome[2])
	return table.unpack(outcome, 2, outcome.n)
end

return M
