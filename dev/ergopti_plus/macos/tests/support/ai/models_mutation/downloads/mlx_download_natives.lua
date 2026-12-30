--- tests/support/ai/models_mutation/downloads/mlx_download_natives.lua

--- ==============================================================================
--- MODULE: MLX Download In-Memory Natives
--- DESCRIPTION:
--- The io, os and math functions the MLX downloader calls directly, over the
--- in-memory files of one world.
--- ==============================================================================

local helpers = require("tests.helpers")
local State   = require("tests.support.ai.models_mutation.downloads.mlx_download_state")

local M = {}

--- Names an identity-checked signal command by what it targets.
--- @param command string Shell command.
--- @return string text
local function render_command(command)
	local script, pid = command:match("^MLX_EXPECTED_SCRIPT=(%S+); MLX_PID=(%d+); ")
	if not script then return "exec " .. command end
	return string.format("signal %s pid=%s script=%s",
		tostring(command:match("; kill %-(%u+) %-%- ")), pid, script)
end

--- Opens one in-memory file.
--- @param world table
--- @param path string
--- @param mode string r or w.
--- @return table handle
local function handle_of(world, path, mode)
	local files = world.files
	local handle = {}
	if mode == "w" then files[path] = "" end
	function handle.write(self, ...)
		local accepted = world.answer("write " .. path, self)
		if accepted then files[path] = files[path] .. table.concat({ ... }) end
		return accepted
	end
	function handle.read(_, format)
		local value = files[path]
		if format == "*l" and value then value = value:match("[^\n]*") end
		return world.answer("content " .. path .. " " .. tostring(format), value)
	end
	function handle.close() return world.answer("close " .. path .. " " .. mode, true) end
	return handle
end

--- Builds the in-memory natives the module reaches through io, os and math.
--- @param world table
--- @return table natives
function M.build(world)
	local files = world.files
	local random_id = 4320

	return {
		open = function(path, mode)
			if mode == "r" and files[path] == nil then
				return world.event("open " .. path .. " r", nil, path .. ": No such file or directory", 2)
			end
			return world.event("open " .. path .. " " .. tostring(mode), handle_of(world, path, mode))
		end,
		execute = function(command)
			world.commands[#world.commands + 1] = command
			return world.event(render_command(command), true, "exit", 0)
		end,
		remove = function(path)
			local removed, detail = world.event("remove " .. tostring(path), true)
			if removed then files[path] = nil end
			return removed, detail
		end,
		rename = function(from_path, to_path)
			local renamed = world.event("rename " .. from_path .. " -> " .. to_path, true)
			if renamed then files[to_path], files[from_path] = files[from_path], nil end
			return renamed
		end,
		time = function() return world.now end,
		random = function(...)
			helpers.assert_eq(State.render_all(...), "1000 | 9999", "download files carry a four-digit identifier")
			random_id = random_id + 1
			return random_id
		end,
	}
end

return M
