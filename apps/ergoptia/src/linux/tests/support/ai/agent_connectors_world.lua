--- tests/support/ai/agent_connectors_world.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors Test World (Linux)
--- DESCRIPTION:
--- A fresh connector module over fake calendar, mail and tool boundaries whose
--- native operations answer and close by hand.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "ai.engine.agent.connectors"
local TOOLS_DIR = "/owned/agent_tools"
local REMINDER = { type = "reminder", title = "Rappel" }
local MAIL = { type = "mail", body = "Bonjour" }
local TOOL = { type = "shortcut", name = "tool" }

--- @return table config Decoded agent.json.
local function config()
	local fh = assert(io.open(helpers.driver_root() .. "/../_shared/ai/data/agent.json", "r"))
	local text = fh:read("*a")
	fh:close()
	return assert(Json.decode(text))
end

--- Replaces fields, runs body, then restores them whatever happened.
--- @param patches table Array of { table, key, value }.
--- @param body function
local function patched(patches, body)
	local saved = {}
	for index, patch in ipairs(patches) do
		saved[index] = patch[1][patch[2]]
		patch[1][patch[2]] = patch[3]
	end
	local ok, why = xpcall(body, debug.traceback)
	for index = #patches, 1, -1 do patches[index][1][patches[index][2]] = saved[index] end
	if not ok then error(why, 0) end
end

--- A native operation whose logical result and physical close are driven apart.
local function new_operation(callback, shape)
	local settled, listeners = false, {}
	local operation = { started = true, cancels = 0 }
	function operation:is_settled()
		if self.check_throws then error("controlled settlement check refusal", 0) end
		return settled
	end
	function operation:on_settled(listener)
		listeners[#listeners + 1] = listener
		return true
	end
	function operation:cancel() self.cancels = self.cancels + 1; return true end
	function operation.answer(result) callback(result) end
	function operation.close()
		settled = true
		for _, listener in ipairs(listeners) do listener() end
	end
	if shape then shape(operation) end
	return operation
end

--- A fresh connector module whose boundaries are the given fakes; every other
--- boundary stays the shipped default.
--- @param deps table Fake boundaries.
--- @param body function body(connectors, outcomes, done)
local function with_connectors(deps, body)
	local previous = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local Connectors = require(MODULE)
	Connectors._set_deps_for_test(deps)
	local outcomes = {}
	local function done(ok, reason) outcomes[#outcomes + 1] = { ok = ok, reason = reason } end
	local good, why = xpcall(function() body(Connectors, outcomes, done) end, debug.traceback)
	package.loaded[MODULE] = previous
	if not good then error(why, 0) end
end

--- Fakes of every calendar, mail and tool boundary, with their observations.
local function fakes(overrides)
	local world = { runs = {}, tools = {}, written = {}, removed = {}, listed = 0 }
	local deps = {
		run = function(executable, args, options, callback)
			local operation = new_operation(callback)
			world.runs[#world.runs + 1] = { executable = executable, args = args, options = options,
				operation = operation }
			return operation
		end,
		run_tool = function(executable, args, options, callback)
			local operation = new_operation(callback, world.shape)
			world.tools[#world.tools + 1] = { executable = executable, args = args, options = options,
				operation = operation }
			return operation
		end,
		has_command = function() return true end,
		private_dir = function() return "/owned/private" end,
		write_file = function(path, content) world.written[#world.written + 1] = { path = path, content = content }; return true end,
		remove = function(path) world.removed[#world.removed + 1] = path; return true end,
		utc_stamp = function() return "20261001T000000Z" end,
		random_hex = function() return "00ff" end,
		tools_dir = function() return TOOLS_DIR end,
		list_executables = function() world.listed = world.listed + 1; return { "tool" } end,
		clock = function() return world.now or 0 end,
	}
	for key, value in pairs(overrides or {}) do deps[key] = value end
	return deps, world
end

return {
	TOOLS_DIR = TOOLS_DIR,
	REMINDER = REMINDER,
	MAIL = MAIL,
	TOOL = TOOL,
	config = config,
	patched = patched,
	new_operation = new_operation,
	with_connectors = with_connectors,
	fakes = fakes,
}
