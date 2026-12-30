--- tests/support/core/clipboard_world.lua

--- ==============================================================================
--- MODULE: Clipboard World
--- DESCRIPTION:
--- The real clipboard adapter over a scripted pasteboard: f.board holds the native
--- calls a case defines, and f.log() takes the lines written so far.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local M = { MODULE = "clipboard.adapters.clipboard" }

--- Raises a plain text, as a native call does.
function M.boom() error("boom", 0) end

--- A function that answers these values.
function M.answer(...)
	local values = table.pack(...)
	return function() return table.unpack(values, 1, values.n) end
end

--- Runs a body over the real adapter.
--- @param body function Receives the module and the world.
function M.with(body)
	helpers.with_stub_scope({ M.MODULE, TaskLog.MODULE }, function()
		local take = TaskLog.install()
		local f = { count = 0 }
		f.board = { changeCount = function() return f.count end }
		_G.hs = { pasteboard = f.board }
		function f.log()
			local lines = take()
			for index, line in ipairs(lines) do lines[index] = line:gsub(" " .. M.MODULE:gsub("%p", "%%%0") .. ":", "", 1) end
			return lines
		end
		body(require(M.MODULE), f)
	end)
end

return M
