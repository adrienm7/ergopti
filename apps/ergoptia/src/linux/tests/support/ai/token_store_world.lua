--- tests/support/ai/token_store_world.lua

--- ==============================================================================
--- MODULE: Token Store World
--- DESCRIPTION:
--- The fake native ports under ai/engine/settings/api_token_store.lua (luv, the
--- private result files, io.popen, the process starter), shared by the token
--- store behaviour tests. Nothing is spawned and no file is written.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TOOL_PATH = "/fake/bin/secret-tool"
M.HEX = string.rep("ab", 16)
M.REFERENCE = "secret-service:entry#" .. M.HEX

local STORE = "ai.engine.settings.api_token_store"
local PORTS = {
	"luv", "core.fs.engine.regular_file_writer", "core.text.engine.toml_codec.writer",
	"core.process.adapters.shell_runner", "core.process.engine.system_commands", "core.ui.ui.modal",
}

--- A fake desktop: what each port answers is a field a test overrides.
--- @return table world
function M.new_world()
	local world = {
		status = "0", stderr = "", output = "", random_byte = "\171",
		commands = {}, removed = {}, rmdirs = {}, written = {}, random_sizes = {}, has = {},
		modal_runs = 0, environment = { HOME = "/home/u" },
	}
	world.uv = {
		random = function(size)
			world.random_sizes[#world.random_sizes + 1] = size
			return string.rep(world.random_byte, size)
		end,
		os_tmpdir = function() return "/fake/tmp" end,
		fs_mkdtemp = function() return "/fake/tmp/dir" end,
		fs_rmdir = function(path) world.rmdirs[#world.rmdirs + 1] = path return true end,
		os_environ = function() return world.environment end,
	}
	world.open = function(path)
		local handle = { close = function() return true end }
		return handle, nil, nil, function() world.removed[#world.removed + 1] = path return true end
	end
	world.read = function(path)
		if path:match("/status$") then return world.status, "ok" end
		return world.stderr, "ok"
	end
	world.popen = function(command, mode)
		world.commands[#world.commands + 1] = { command = command, mode = mode }
		if world.on_command then world.on_command(command) end
		return {
			read = function() return world.output end,
			write = function(pipe, bytes) world.written[#world.written + 1] = bytes return pipe end,
			close = function() return true end,
		}
	end
	world.has_command = function(name, trusted)
		world.has[#world.has + 1] = { name = name, trusted = trusted }
		return true
	end
	return world
end

--- Runs body over a freshly loaded store whose ports are the world's.
--- @param world table
--- @param body function Receives the store.
--- @param real_tool boolean|nil True to keep the trusted-path tool (no stand-in).
function M.with_store(world, body, real_tool)
	local saved, popen, preload = {}, io.popen, package.preload[STORE]
	for _, name in ipairs(PORTS) do saved[name] = package.loaded[name] end
	package.loaded["luv"] = world.uv
	package.loaded["core.fs.engine.regular_file_writer"] = { open = function(...) return world.open(...) end }
	package.loaded["core.text.engine.toml_codec.writer"] = {
		read_classified = function(...) return world.read(...) end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		quote = function(text) return "<" .. tostring(text) .. ">" end,
		has_command = function(...) return world.has_command(...) end,
	}
	package.loaded["core.process.engine.system_commands"] = {
		path = function(name) return "/trusted/" .. name end,
	}
	package.loaded["core.ui.ui.modal"] = {
		run = function(fn) world.modal_runs = world.modal_runs + 1 return fn() end,
	}
	package.preload[STORE] = nil
	io.popen = function(...) return world.popen(...) end
	local ok, err = pcall(function()
		local store = helpers.fresh_module(STORE)
		if not real_tool then store._set_tool_for_test(M.TOOL_PATH) end
		body(store)
	end)
	io.popen, package.preload[STORE] = popen, preload
	for _, name in ipairs(PORTS) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- A process starter that answers each call with the next scripted result.
--- @param calls table Receives { program, args, options }.
--- @param result any
--- @return function
function M.starter(calls, result)
	return function(program, args, options, done)
		calls[#calls + 1] = { program = program, args = args, options = options }
		done(result)
		return { cancel = function() end }
	end
end

return M
