--- tests/support/ai/ollama_pull_mutation_world.lua

--- ==============================================================================
--- MODULE: Ollama Pull Mutation World
--- DESCRIPTION:
--- The model download fixture with a hand-driven owned transport (each pull's
--- callbacks, settlement and cancellation are fired by the test) and a recorded
--- logger, so a scenario can order events the scripted transport cannot.
--- ==============================================================================

local Fixture = require("tests.support.ai.engine.model_download_fixture")

local M = {}

M.URL = "http://127.0.0.1:11434"

--- A logger that records every line with its severity and tag.
--- @return table logger, table lines
function M.logger()
	local lines, logger = {}, {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		logger[level] = function(tag, fmt, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(fmt, ...) }
		end
	end
	return logger, lines
end

--- Counts the recorded lines of one severity holding a fragment.
--- @return integer count, string|nil tag Tag of the last matching line.
function M.count(lines, level, fragment)
	local found, tag = 0, nil
	for _, line in ipairs(lines) do
		if line.level == level and line.text:find(fragment, 1, true) then found, tag = found + 1, line.tag end
	end
	return found, tag
end

--- One owned operation whose settlement the test controls.
local function operation(options)
	local op = { started = true, closed = false, cancels = 0, listeners = {} }
	function op:is_settled() return self.closed end
	function op:on_settled(listener)
		if self.closed then listener() else self.listeners[#self.listeners + 1] = listener end
		return true
	end
	function op:settle()
		self.closed = true
		for _, listener in ipairs(self.listeners) do listener() end
	end
	function op:cancel()
		self.cancels = self.cancels + 1
		if not options.hold then self:settle() end
		return self.closed
	end
	return op
end

--- Runs a scenario over a fresh module.
--- @param scenario function Receives a world { Download, window, pulls, lines, client }.
function M.run(scenario)
	local logger, lines = M.logger()
	Fixture.replace("core.logger.engine.shim", logger)
	local Download, _, window, shown = Fixture.load()
	local world = { Download = Download, window = window, shown = shown, lines = lines, pulls = {} }
	local client = package.loaded["core.network.adapters.http_client"]
	client.post_stream_owned = function(url, _, body, options, chunk, done)
		local op = operation(world)
		world.pulls[#world.pulls + 1] = { url = url, body = body, options = options,
			chunk = chunk, done = done, op = op }
		if world.on_post then world.on_post(world.pulls[#world.pulls]) end
		return op
	end
	world.client, world.replace = client, Fixture.replace
	function world.start(admission, on_done, on_retired, tag)
		return Download.start(M.URL, tag or "qwen:2b", "Qwen 2B", on_done, admission, on_retired)
	end
	--- Settles the latest transport, then delivers its terminal result.
	function world.answer(result, index)
		local pull = world.pulls[index or #world.pulls]
		pull.op:settle()
		pull.done(result or { ok = true })
	end
	local ok, err = xpcall(function() scenario(world) end, debug.traceback)
	Fixture.restore()
	if not ok then error(err, 0) end
end

return M
