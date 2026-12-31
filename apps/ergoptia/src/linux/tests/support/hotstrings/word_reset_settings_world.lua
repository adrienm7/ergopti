--- tests/support/hotstrings/word_reset_settings_world.lua

--- ==============================================================================
--- MODULE: Word Reset Settings World (Linux suite)
--- DESCRIPTION:
--- Loads the word-reset owner over a private configuration folder that answers
--- only for the file name asked, with a recording logger, so a test reads what
--- was stored, what was said and what the engine was told.
--- ==============================================================================

local Files = require("tests.support.hotstrings.files")
local LogRecorder = require("tests.support.hotstrings.log_recorder")
local Seams = require("tests.support.hotstrings.seams")

local M = {}

local MODULE = "hotstrings.engine.word_reset"
-- Loaded anew with it: it writes with the logger it was loaded with.
local CHOICES = "hotstrings.engine.expander.setting_choices"
local CONFIG_NAME = "config.toml"

--- Loads a fresh owner over `source` and runs `body`.
--- @param source string|nil Configuration bytes; nil leaves the file absent.
--- @param stubs table|nil More modules to replace, name -> module.
--- @param body function body(subject, world): world.path, world.said().
function M.run(source, stubs, body)
	local base = os.tmpname()
	os.remove(base)
	local path = base .. "-" .. CONFIG_NAME
	if source then Files.write(path, source) end
	local replaced = { ["settings.engine.paths"] = { config = function(name)
		return name == CONFIG_NAME and path or base .. "-other-" .. name
	end } }
	for name, stub in pairs(stubs or {}) do replaced[name] = stub end
	local previous, choices = package.loaded[MODULE], package.loaded[CHOICES]
	local ok, problem = pcall(Seams.with_modules, replaced, function()
		require("settings.engine.migration.outdated").reset_for_tests()
		LogRecorder.run(function(said)
			package.loaded[MODULE], package.loaded[CHOICES] = nil, nil
			body(require(MODULE), { path = path, said = said })
		end)
	end)
	package.loaded[MODULE], package.loaded[CHOICES] = previous, choices
	os.remove(path)
	if not ok then error(problem, 0) end
end

--- Runs `body` while one function of a loaded module is replaced.
--- @param owner table The module.
--- @param name string The function's field.
--- @param stand_in function
--- @param body function
function M.replacing(owner, name, stand_in, body)
	local original = owner[name]
	owner[name] = stand_in
	local ok, problem = pcall(body)
	owner[name] = original
	if not ok then error(problem, 0) end
end

--- An engine that records what it is told, one « name(arguments) » per call.
--- @return table engine
--- @return table calls
function M.engine()
	local calls, engine = {}, {}
	for _, name in ipairs({ "reset", "forget_hand_typed", "navigated" }) do
		engine[name] = function(_, ...)
			local arguments = {}
			for index = 1, select("#", ...) do arguments[index] = tostring((select(index, ...))) end
			calls[#calls + 1] = name .. "(" .. table.concat(arguments, ",") .. ")"
		end
	end
	return engine, calls
end

return M
