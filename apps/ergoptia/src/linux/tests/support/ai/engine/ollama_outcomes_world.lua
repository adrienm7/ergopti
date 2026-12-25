--- tests/support/ai/engine/ollama_outcomes_world.lua

--- ==============================================================================
--- MODULE: Ollama Outcomes World
--- DESCRIPTION:
--- Loads the real Ollama backend over a controlled runtime authority, a
--- recording HTTP transport and a recording logger.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.URL = "http://127.0.0.1:11435"
M.ENGINE = "ai.engine.prediction.engine"
M.OK = { ok = true, status = 200 }
local URL, ENGINE = M.URL, M.ENGINE

--- Loads the real backend over a controlled runtime engine, transport and logger.
--- @param options table|nil { stubs = { [module] = table } }
--- @param body function Receives (api, world).
function M.isolated(options, body)
	local world = { posts = {}, warmups = {}, cancels = {}, errors = {}, warnings = {}, probes = {}, current = true,
		cancel_result = true }
	local names = { "ai.engine.api.api_ollama", "core.network.adapters.http_client", ENGINE,
		"core.logger.engine.shim", "ai.engine.ollama.local_model_probe" }
	for name in pairs(options.stubs or {}) do names[#names + 1] = name end
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name]; package.loaded[name] = nil end
	world.engine = {
		capture_runtime_response = function() return "fresh-receipt" end,
		runtime_response_current = function(receipt, origin)
			world.seen_receipt, world.seen_origin = receipt, origin
			if world.on_check then
				local verdict = world.on_check()
				if verdict ~= nil then return verdict end
			end
			return world.current
		end,
	}
	package.loaded[ENGINE] = world.engine
	package.loaded["core.logger.engine.shim"] = setmetatable({
		error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end,
		warn = function(_, format, ...) world.warnings[#world.warnings + 1] = string.format(format, ...) end,
	}, { __index = function() return function() end end })
	package.loaded["core.network.adapters.http_client"] = {
		postStream = function(url, headers, payload, opts, chunk, done)
			world.posts[#world.posts + 1] = { url = url, headers = headers, body = payload, opts = opts,
				chunk = chunk, done = done }
			return true
		end,
		post_stream_owned = function(url, headers, payload, opts, chunk, done)
			world.warmups[#world.warmups + 1] = { url = url, headers = headers, body = payload, opts = opts,
				chunk = chunk, done = done }
			return { started = true }
		end,
		cancel = function(owner)
			world.cancels[#world.cancels + 1] = owner or "default"
			return world.cancel_result
		end,
	}
	package.loaded["ai.engine.ollama.local_model_probe"] = {
		verify = function(url, model, _, done, receipt)
			world.probes[#world.probes + 1] = { url = url, model = model, done = done, receipt = receipt }
			return true
		end,
	}
	for name, stub in pairs(options.stubs or {}) do package.loaded[name] = stub end
	local ok, err = xpcall(function() body(require("ai.engine.api.api_ollama"), world) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- One chat request and what its callbacks received.
function M.begin(api, opts)
	local seen = { chunks = {}, terminals = {} }
	seen.sent = api.chat(URL, "fixture-model", {}, opts,
		function(text) seen.chunks[#seen.chunks + 1] = text end,
		function(text, err, usage) seen.terminals[#seen.terminals + 1] = { text = text, err = err, usage = usage } end)
	return seen
end

--- One NDJSON record as Ollama streams it.
function M.record(content, done, extra)
	local body = { message = { content = content }, done = done }
	for key, value in pairs(extra or {}) do body[key] = value end
	return Json.encode(body) .. "\n"
end

--- A case over one fresh isolated backend.
function M.case(name, body)
	helpers.it(name, function() M.isolated({}, body) end)
end

return M
