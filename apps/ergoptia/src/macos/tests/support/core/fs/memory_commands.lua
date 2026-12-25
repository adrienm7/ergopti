--- tests/support/core/fs/memory_commands.lua

--- ==============================================================================
--- MODULE: In-Memory Metadata Commands
--- DESCRIPTION:
--- The hs.execute double of the in-memory file system. It splits a command as a
--- shell would and answers ls, printf, cp and test over the tree, stopping at
--- the first failure. Any other command is an error of the scenario.
--- ==============================================================================

local M = {}

--- Splits one command into its " && " segments of unquoted words.
local function shell_segments(command)
	local segments, word, index = { {} }, nil, 1
	local function finish()
		if word == "&&" then segments[#segments + 1] = {}
		elseif word then table.insert(segments[#segments], word) end
		word = nil
	end
	while index <= #command do
		local char = command:sub(index, index)
		if char == "'" then
			local close = assert(command:find("'", index + 1, true), "unterminated quote: " .. command)
			word, index = (word or "") .. command:sub(index + 1, close - 1), close
		elseif char == "\\" then
			index = index + 1
			word = (word or "") .. command:sub(index, index)
		elseif char == " " then finish()
		else word = (word or "") .. char end
		index = index + 1
	end
	finish()
	return segments
end

local function list(world, path)
	return world.native("ls", path, function()
		local _, found = world.resolve(path, true)
		if not found then return "", 1 end
		return "-rw-r--r--@ 1 user staff 0 " .. path .. "\n" .. found.acl, 0
	end)
end

local function copy(world, source, destination)
	return world.native("cp", source, function()
		world.record("cp", source, destination)
		local _, found = world.resolve(source, true)
		local canonical = world.resolve(destination, true)
		if not found or not canonical then return "", 1 end
		local xattrs = {}
		for name, value in pairs(found.xattrs) do xattrs[name] = value end
		world.file(canonical, found.content, { permissions = found.permissions, uid = found.uid,
			gid = found.gid, acl = found.acl, xattrs = xattrs })
		return "", 0
	end, destination)
end

--- Each known command by its words, an operand written as "*".
local COMMANDS = {
	{ { "LC_ALL=C", "/bin/ls", "-led", "*" }, function(world, words) return list(world, words[4]) end },
	{ { "printf", "\\000" }, function() return "\0", 0 end },
	{ { "/bin/cp", "-p", "*", "*" }, function(world, words) return copy(world, words[3], words[4]) end },
	{ { "/bin/test", "-e", "*" }, function(world, words)
		local _, found = world.resolve(words[3], true)
		return "", found and 0 or 1
	end },
}

local function matches(pattern, words)
	if #pattern ~= #words then return false end
	for index, expected in ipairs(pattern) do
		if expected ~= "*" and expected ~= words[index] then return false end
	end
	return true
end

local function run_segment(world, words)
	for _, command in ipairs(COMMANDS) do
		if matches(command[1], words) then return command[2](world, words) end
	end
	error("unexpected command: " .. table.concat(words, " "))
end

--- Adds the hs.execute double to a world.
--- @param world table Tree, hooks and trace; `commands` receives each command line.
function M.add(world)
	world.commands = {}
	function world.execute(command, with_user_environment)
		assert(with_user_environment == false, "the login shell environment must not be loaded")
		world.commands[#world.commands + 1] = command
		return world.native("execute", command, function()
			local output = ""
			for _, words in ipairs(shell_segments(command)) do
				local text, status = run_segment(world, words)
				output = output .. text
				if status ~= 0 then return output, nil, "exit", status end
			end
			return output, true, "exit", 0
		end)
	end
end

return M
