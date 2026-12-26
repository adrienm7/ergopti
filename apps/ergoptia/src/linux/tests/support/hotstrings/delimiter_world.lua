--- tests/support/hotstrings/delimiter_world.lua

--- ==============================================================================
--- MODULE: Recorded Word-Delimiter World
--- DESCRIPTION:
--- The delimiter settings owner over its private config.toml fixture, with a
--- recording logger, so a test reads both what the owner did and which failure
--- it named. It also counts publications and writes hand edits.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogRecorder = require("tests.support.hotstrings.log_recorder")

local M = {}

--- Runs body against a fresh owner.
--- @param source string|nil Initial config.toml bytes; nil is an absent file.
--- @param body function body(world) with settings, path, catalogue, said(), read(), write().
function M.run(source, body)
	require("settings.engine.migration.outdated").reset_for_tests()
	LogRecorder.run(function(said)
		package.loaded["tests.support.hotstrings.engine.terminator_settings_fixture"] = nil
		local Fixture = require("tests.support.hotstrings.engine.terminator_settings_fixture")
		Fixture.with_settings(source, function(settings, path, sandbox, catalogue)
			body({ settings = settings, path = path, catalogue = catalogue, said = said,
				read = function() return sandbox.read_bytes(path) end,
				write = function(content) sandbox.write_bytes(path, content) end })
		end)
	end)
end

--- Runs a call while one function of a module is replaced, then puts it back.
--- @param owner table Module holding the function.
--- @param name string
--- @param replacement function
--- @param call function
--- @return any result What the call returned.
function M.replacing(owner, name, replacement, call)
	local original = owner[name]
	owner[name] = replacement
	local ok, result = pcall(call)
	owner[name] = original
	if not ok then error(result, 0) end
	return result
end

--- How many times a save entered the shared writer.
--- @param world table
--- @return number writes
--- @return boolean committed
function M.persist_counting(world)
	local Writer = require("core.text.engine.toml_codec.writer")
	local original, writes = Writer.batch_write, 0
	local committed = M.replacing(Writer, "batch_write", function(...)
		writes = writes + 1
		return original(...)
	end, world.settings.persist)
	return writes, committed
end

--- Asserts that a text holds another.
--- @param said string
--- @param needle string
function M.assert_holds(said, needle)
	helpers.assert_true(said:find(needle, 1, true) ~= nil, needle .. " absent from: " .. said)
end

return M
