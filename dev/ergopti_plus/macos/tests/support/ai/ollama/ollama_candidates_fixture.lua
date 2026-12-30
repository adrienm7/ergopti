--- tests/support/ai/ollama/ollama_candidates_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Candidates Fixture
--- DESCRIPTION:
--- Runs a multi-candidate strategy over the Ollama world and reads back what it
--- sent and what its callers received.
--- ==============================================================================

local M = {}
local World = require("tests.unit.ai.engine.api.ollama.world")

M.BASE_TOKENS = 8

--- Runs one strategy and returns its recorders.
--- @param world table
--- @param strategy string "fetch_parallel" or "fetch_sequential".
--- @param request table|nil Overrides of the default request.
--- @return table calls { ok, fail, partial, ladder } recorders.
function M.fetch(world, strategy, request)
	request = request or {}
	local calls = { ok = { calls = {} }, fail = World.recorder(), partial = World.recorder(), ladder = {} }
	-- The results table keeps growing: each delivery is read when it happens
	local function on_success(results, ms, final)
		local texts = {}
		for index, result in ipairs(results) do texts[index] = result.nw end
		calls.ok.calls[#calls.ok.calls + 1] = { texts = texts, ms = ms, final = final }
	end
	local ladder = function(index)
		calls.ladder[#calls.ladder + 1] = index
		if request.temperature then return request.temperature(index) end
		return index / 10
	end
	world.api[strategy]("typed context", "context", "llama3:1b", 0.9, request.tokens or M.BASE_TOKENS, request.count or 1,
		{ system = "Continue {n}." }, request.silent and "none" or on_success,
		request.silent and "none" or calls.fail.fn, request.id, request.streaming,
		request.partial == nil and calls.partial.fn or request.partial or nil, ladder)
	return calls
end

--- Every buffered request of the world, in sending order per owner.
--- @param client table
--- @return table options List of { temperature, tokens }.
function M.sent(client)
	local options = {}
	for index, request in ipairs(client.requests) do
		local body = World.decode(request.body)
		options[index] = { body.options.temperature, body.options.num_predict }
	end
	return options
end

--- Temperature and token budget of one streamed payload.
--- @param world table
--- @param index number
--- @return table
function M.streamed(world, index)
	local handle = assert(io.open(world.payload_paths[index], "rb"))
	local body = World.decode(handle:read("*a"))
	handle:close()
	return { body.options.temperature, body.options.num_predict }
end

--- Ends one stream with a whole answer, or a failure when text is nil.
--- @param task table
--- @param text string|nil
function M.finish(task, text)
	task.settled = true
	task.on_done(text and 0 or 1, text and World.record(text, true) or "", "")
end

return M
