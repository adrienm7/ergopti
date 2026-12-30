--- tests/support/ai/ollama/ollama_streams_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Streams Fixture
--- DESCRIPTION:
--- Starts and ends streamed requests over the Ollama world and checks what a
--- failed one leaves behind.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Starts one streamed request and returns its recorders.
--- @param world table
--- @param request table|nil Overrides of the default request.
--- @return table calls { ok, fail, partial } recorders.
function M.stream(world, request)
	request = request or {}
	local calls = { ok = World.recorder(), fail = World.recorder(), partial = World.recorder() }
	world.api.fetch_batch(request.full or "typed context", "context", "llama3:1b", 0.4, 8, request.count or 1,
		request.profile or { system = "Continue." }, request.silent and "none" or calls.ok.fn,
		request.silent and "none" or calls.fail.fn, nil, true, not request.silent and calls.partial.fn or nil)
	return calls
end

--- Whether a payload file is still on the disk.
--- @param world table
--- @param index number
--- @return boolean
function M.payload_exists(world, index)
	local handle = io.open(world.payload_paths[index], "rb")
	if handle then handle:close() end
	return handle ~= nil
end

--- Ends one curl task as ShellRunner does: settled, then its completion.
--- @param task table
--- @param code number Exit code.
--- @param remaining any Unread standard output.
--- @param stderr any Standard error.
function M.finish(task, code, remaining, stderr)
	task.settled = true
	task.on_done(code, remaining, stderr)
end

--- Requires one failure, no success, and no owned task or payload left.
--- @param world table
--- @param calls table
--- @param label string
function M.assert_failed(world, calls, label)
	helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls }, { 0, 1 }, label)
	helpers.assert_eq(world.api.migration_idle(), true, label)
	for index in ipairs(world.payload_paths) do
		helpers.assert_eq(M.payload_exists(world, index), false, label .. ": payload " .. index)
	end
end

return M
