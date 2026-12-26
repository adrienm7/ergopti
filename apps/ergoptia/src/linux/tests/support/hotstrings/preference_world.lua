--- tests/support/hotstrings/preference_world.lua

--- ==============================================================================
--- MODULE: Private Hotstring Configuration World
--- DESCRIPTION:
--- Loads a fresh preference owner over a recording logger and a config.toml in
--- its own scratch folder, so a test reads both what the owner answered and
--- which failure it named.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogRecorder = require("tests.support.hotstrings.log_recorder")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")

local M = {}

local OWNER = "hotstrings.engine.matcher.preferences"

--- The bytes of a file, or nil when there is none to read.
--- @param path string
--- @return string|nil
function M.read_file(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Replaces the bytes of a file.
--- @param path string
--- @param content string
function M.write_file(path, content)
	local handle = assert(io.open(path, "w"))
	handle:write(content)
	handle:close()
end

--- A link to a folder that does not exist: nothing can be read below it and no
--- folder can be created through it, whoever runs the test.
--- @param directory string Scratch folder of the world.
--- @return string path Configuration path below the link.
function M.unreachable_path(directory)
	local link = directory .. "/dangling"
	assert(Shell.run(SystemCommands.path("ln") .. " -s " .. Shell.quote(directory .. "/gone/deeper") .. " "
		.. Shell.quote(link)))
	return link .. "/config.toml"
end

--- Runs body against a fresh owner.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param body function body(world) with owner, path, directory and said().
function M.run(content, body)
	local directory = os.tmpname()
	os.remove(directory)
	assert(Shell.run(SystemCommands.path("mkdir") .. " " .. Shell.quote(directory)))
	local path = directory .. "/config.toml"
	if content then M.write_file(path, content) end
	local previous = package.loaded[OWNER]
	require("settings.engine.migration.outdated").reset_for_tests()
	local ok, problem = pcall(LogRecorder.run, function(said)
		local owner = helpers.load_module(OWNER)
		assert(owner._set_file_for_test(path))
		body({ owner = owner, path = path, directory = directory, said = said })
	end)
	package.loaded[OWNER] = previous
	Shell.run(SystemCommands.path("rm") .. " -rf " .. Shell.quote(directory))
	if not ok then error(problem, 0) end
end

--- How many times a plain text occurs in another.
--- @param text string
--- @param needle string
--- @return number
function M.count(text, needle)
	local total, from = 0, 1
	while true do
		local first, last = text:find(needle, from, true)
		if not first then return total end
		total, from = total + 1, last + 1
	end
end

return M
