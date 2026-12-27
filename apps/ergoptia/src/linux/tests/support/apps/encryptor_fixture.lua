--- tests/support/apps/encryptor_fixture.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Test World
--- DESCRIPTION:
--- What the Encryptor tests share: a scratch folder holding one plain file, fake
--- programs in place of the system's, a cheap format and a child interpreter
--- whose whole output is read back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local Commands = require("core.process.engine.system_commands")
local Files = require("tests.support.apps.cloner_files")
local quote = require("core.text.engine.utils_core").shell_quote

local M = { write = Files.write, read = Files.read, quote = quote }

--- Everything a shell command prints.
function M.output_of(command)
	local stream = assert(io.popen(command))
	local printed = stream:read("*a")
	stream:close()
	return printed
end

--- The path of the host's openssl.
function M.openssl_path()
	return (M.output_of("command -v openssl"):gsub("\n$", ""))
end

--- Every entry of a folder, one per line.
function M.listing(dir)
	return M.output_of(helpers.program("ls") .. " -A " .. quote(dir))
end

--- Runs the body over a scratch folder that holds « plain ».
function M.scratch(body)
	Files.with_dir(function(dir)
		M.write(dir .. "/plain", "secret")
		body(dir)
	end)
end

--- Writes an executable shell script, hidden in the folder, and returns its path.
function M.program(dir, name, script)
	local path = dir .. "/." .. name
	M.write(path, "#!/bin/sh\n" .. script .. "\n")
	os.execute(helpers.program("chmod") .. " 755 " .. quote(path))
	return path
end

--- Replaces the programs the core runs, by name, around the body.
function M.with_programs(replacements, body)
	local resolve = Commands.path
	Commands.path = function(name) return replacements[name] or resolve(name) end
	local ran, failure = pcall(body)
	Commands.path = resolve
	if not ran then error(failure, 0) end
end

--- The shared format with a key derivation cheap enough for many conversions.
function M.cheap_format()
	local format = Core.load_format()
	format.iterations = 1000
	return format
end

--- Runs a Lua source in a child of this interpreter, over the same module paths,
--- and returns what it printed on both outputs. « shell » runs first, such as a
--- umask only a new process can be given.
function M.child_output(source, shell)
	local script = os.tmpname()
	M.write(script, "package.path = " .. string.format("%q", package.path) .. "\n" .. source)
	local first = -1
	while arg[first - 1] do first = first - 1 end
	local interpreter = helpers.program(arg[first]:match("[^/]*$"))
	local printed = M.output_of((shell or "") .. interpreter .. " " .. quote(script) .. " 2>&1; echo status $?")
	os.remove(script)
	return printed
end

return M
