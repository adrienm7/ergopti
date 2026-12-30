--- tests/support/core/owned_program_world.lua

--- ==============================================================================
--- MODULE: Owned Program World
--- DESCRIPTION:
--- The real owner of a supervised program over a scripted transport: a case says
--- what the helper writes and what each native call answers, and reads back the
--- calls, the terminal result and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local M = {
	MODULE = "core.process.adapters.owned_program_runner",
	SOURCE = { source_path = "/private/tool", source_sha256 = string.rep("a1", 32) },
	REFUSED = "error core.process.adapters.owned_program_runner: Private native supervisor protocol refused.",
}
local HELPER, JSON = "keyboard.adapters.karabiner.lease_helper", "core.text.engine.json"

--- A native task double. f.on[name] answers one of its calls.
local function task_of(f, on_done, on_chunk)
	local raw = {}
	for name, default in pairs({ start = true, terminate = true, close_input = true, set_input = true }) do
		raw[name] = function(value)
			f.calls[#f.calls + 1] = value and name .. " " .. value or name
			if f.on[name] then return f.on[name](value) end
			return default
		end
	end
	function raw.isSettled() return f.settled == true end
	function raw.onSettled(observer) f.native_settled = observer end
	function f.write(stdout, stderr) return on_chunk(nil, stdout, stderr or "") end
	function f.exit(code, stdout, stderr) return on_done(code, stdout, stderr) end
	return raw
end

--- Runs a body over the real owner.
--- @param body function Receives the module and the world.
function M.with(body)
	helpers.with_stub_scope({ M.MODULE, HELPER, JSON, TaskLog.MODULE }, function()
		local f = { take = TaskLog.install(), calls = {}, on = {}, results = {}, allowed = true, helper = "/helper", asked = 0 }
		package.loaded[HELPER] = { resolve = function()
			if type(f.helper) == "function" then return f.helper() end
			return f.helper
		end }
		package.loaded[JSON] = { array = function(list) return { list = list } end,
			encode = function(value) f.request = value; if f.encode then return f.encode() end; return "REQUEST" end }
		_G.hs = { task = { new = function() end } }
		f.runner = require(M.MODULE)
		function f.transport(...)
			f.given = table.pack(...)
			local raw = task_of(f, f.given[3], f.given[4])
			if f.on.transport then return f.on.transport(raw) end
			return raw
		end
		function f.admitted() f.asked = f.asked + 1; return f.allowed end
		function f.terminal(...) f.results[#f.results + 1] = table.pack(...) end
		function f.spawn(changes)
			local given = { transport = f.transport, executable = "/bin/tool", arguments = { "one", "" }, terminal = f.terminal,
				admitted = f.admitted, source = M.SOURCE }
			for name, value in pairs(changes or {}) do given[name] = value ~= "none" and value or nil end
			return f.runner.spawn(given.transport, given.executable, given.arguments, given.terminal, given.admitted, given.source)
		end
		--- Takes the native calls made so far.
		function f.took()
			local calls = f.calls
			f.calls = {}
			return calls
		end
		--- Spawns and starts one program, then forgets the calls of its start.
		function f.started()
			local handle = f.spawn()
			helpers.assert_eq(handle.start(), true)
			f.took()
			return handle
		end
		body(f)
	end)
end

return M
