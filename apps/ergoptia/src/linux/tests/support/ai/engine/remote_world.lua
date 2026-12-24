--- tests/support/ai/engine/remote_world.lua

--- ==============================================================================
--- MODULE: Remote Provider Test World
--- DESCRIPTION:
--- Runs the real api_remote over a scripted HTTP client, event loop, clock and
--- logger, with a private refusal store, and restores every module it replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local REPLACED = {
	"core.network.adapters.http_client", "core.events.loop", "core.logger.engine.monotonic",
	"core.logger.engine.shim", "ai.engine.api.api_remote",
}
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- A logger that records every formatted line as "level: text".
--- @param logs table
--- @return table
local function recorder(logs)
	local logger = { set_level = function() end, set_sink = function() end }
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, fmt, ...)
			local ok, text = pcall(string.format, fmt, ...)
			logs[#logs + 1] = level .. ": " .. (ok and text or tostring(fmt))
		end
	end
	return logger
end

--- The scripted HTTP client: it records requests and answers when the test says.
--- @param world table
--- @return table
local function client(world)
	local function record(list, kind, url, headers, body, options, callback)
		local request = { url = url, headers = headers, body = body, options = options, callback = callback }
		list[#list + 1] = request
		if world.on_request then world.on_request(kind, request) end
		return world.refuse ~= kind
	end
	return {
		post = function(url, headers, body, callback, options)
			return record(world.posts, "post", url, headers, body, options, callback)
		end,
		get = function(url, headers, options, callback)
			return record(world.gets, "get", url, headers, nil, options, callback)
		end,
		cancel = function(owner)
			world.cancels[#world.cancels + 1] = owner
			if world.on_cancel then world.on_cancel(owner) end
			return world.cancel_result ~= false
		end,
	}
end

--- Runs body(remote, world) on a fresh api_remote. world.posts, world.gets,
--- world.cancels, world.deferred and world.logs record what the module did;
--- world.now is the clock in seconds.
--- @param body function
function M.run(body)
	local previous = {}
	for _, name in ipairs(REPLACED) do previous[name] = package.loaded[name] end
	local world = { posts = {}, gets = {}, cancels = {}, deferred = {}, logs = {}, now = 1000,
		refused_file = os.tmpname() }
	os.remove(world.refused_file)
	package.loaded["core.network.adapters.http_client"] = client(world)
	package.loaded["core.events.loop"] = { defer = function(fn, delay)
		world.deferred[#world.deferred + 1], world.delay = fn, delay
		return world.defer_result ~= false
	end }
	package.loaded["core.logger.engine.monotonic"] = {
		now_ms = function() return world.now * 1000 end,
		now_sec = function() return world.now end,
	}
	package.loaded["core.logger.engine.shim"] = recorder(world.logs)
	local ok, err = pcall(function()
		local remote = helpers.load_module("ai.engine.api.api_remote")
		remote._reset_for_test(world.refused_file)
		body(remote, world)
	end)
	for _, name in ipairs(REPLACED) do package.loaded[name] = previous[name] end
	os.remove(world.refused_file)
	if not ok then error(err, 0) end
end

--- A callback that records every call with its argument count.
--- @return function, table
function M.sink()
	local calls = {}
	return function(...) calls[#calls + 1] = { n = select("#", ...), ... } end, calls
end

--- Answers one scripted request with a successful JSON body.
--- @param request table
--- @param body string|table
function M.answer(request, body)
	request.callback({ ok = true, status = 200, body = type(body) == "table" and Json.encode(body) or body })
end

--- Whether a log line of one level holds a fragment.
--- @param world table
--- @param level string
--- @param fragment string
--- @return boolean
function M.logged(world, level, fragment)
	for _, line in ipairs(world.logs) do
		if line:sub(1, #level + 2) == level .. ": " and line:find(fragment, 1, true) then return true end
	end
	return false
end

return M
