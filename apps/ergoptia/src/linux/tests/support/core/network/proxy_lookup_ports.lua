--- tests/support/core/network/proxy_lookup_ports.lua

--- ==============================================================================
--- MODULE: Scripted Ports of the System Proxy Lookup
--- DESCRIPTION:
--- Loads core/network/adapters/system_proxy.lua over a libuv double that logs
--- each native call, answers what a case configured and completes nothing by
--- itself: the case fires the reads, the exit and the close acknowledgements.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.URL = "https://destination.example/private"
M.PID = 8173

--- A logger that counts the errors of the lookup, under its own tag.
--- @param state table
--- @return table logger
local function counting_logger(state)
	return { error = function(tag)
		assert(tag == "core.network.adapters.system_proxy", "a report names its module")
		state.errors = state.errors + 1
	end }
end

--- Loads the adapter over its scripted ports.
--- @param config table|nil answers = native name -> function(call number, ...) replacing one
---   native call; luv = false refuses the module; paths = { shared, driver }.
--- @return table adapter, table state
function M.load(config)
	config = config or {}
	local state = { calls = {}, counts = {}, handles = {}, closes = {}, errors = 0 }
	local uv = {}
	--- Declares one native call: logged, then answered by the case or by default.
	local function port(name, default)
		uv[name] = function(...)
			state.counts[name] = (state.counts[name] or 0) + 1
			state.calls[#state.calls + 1] = { name = name, ... }
			local answer = config.answers and config.answers[name]
			if answer then
				local result = { answer(state.counts[name], default, ...) }
				return unpack(result, 1, 3)
			end
			return default(...)
		end
	end
	local function handle(kind)
		local value = { kind = kind, name = kind .. #state.handles + 1 }
		state.handles[#state.handles + 1] = value
		return value
	end
	port("exepath", function() return "/runtime/luajit" end)
	port("update_time", function() end)
	port("new_pipe", function() return handle("pipe") end)
	port("new_timer", function() return handle("timer") end)
	port("is_closing", function(value) return value.closing == true end)
	port("close", function(value, callback)
		value.closing = true
		state.closes[#state.closes + 1] = callback
	end)
	port("timer_start", function(_, _, _, callback) state.expire = callback; return 0 end)
	port("timer_stop", function() return 0 end)
	port("read_start", function(pipe, callback) pipe.read = callback; return 0 end)
	port("read_stop", function() return 0 end)
	port("kill", function() return 0 end)
	port("spawn", function(program, options, callback)
		state.program, state.options, state.exit = program, options, callback
		return handle("process"), M.PID
	end)
	port("write", function(_, input, callback) state.input, state.written = input, callback; return 0 end)
	port("shutdown", function(_, callback) state.shut = callback; return 0 end)

	--- Acknowledges every close requested so far.
	function state.retire()
		while #state.closes > 0 do table.remove(state.closes, 1)() end
	end
	--- Delivers one stdout text, both ends of file and the exit.
	function state.finish(text, code, signal)
		state.options.stdio[2].read(nil, text)
		state.options.stdio[2].read(nil, nil)
		state.options.stdio[3].read(nil, nil)
		state.exit(code or 0, signal or 0)
	end
	--- The logged calls of one native name.
	function state.of(name)
		local found = {}
		for _, call in ipairs(state.calls) do if call.name == name then found[#found + 1] = call end end
		return found
	end

	local names = { "luv", "core.fs.engine.paths", "core.logger.engine.shim" }
	local restore = helpers.keep_loaded(names)
	local preload = package.preload.luv
	package.loaded.luv = config.luv ~= false and uv or nil
	if config.luv == false then package.preload.luv = function() error("no luv in this fixture") end end
	if config.paths then
		package.loaded["core.fs.engine.paths"] = {
			shared_root = function() return config.paths.shared end, driver_root = function() return config.paths.driver end,
		}
	end
	package.loaded["core.logger.engine.shim"] = counting_logger(state)
	local ok, adapter = pcall(helpers.fresh_module, "core.network.adapters.system_proxy")
	restore()
	package.preload.luv = preload
	if not ok then error(adapter, 0) end
	return adapter, state
end

--- Starts one lookup and records its answers.
--- @param config table|nil See M.load().
--- @param options table|nil Extra lookup options.
--- @return table operation, table state, table answers, table adapter
function M.start(config, options)
	local adapter, state = M.load(config)
	local request, answers = { owner = "owner", timeout_ms = 317 }, {}
	for key, value in pairs(options or {}) do request[key] = value end
	local operation, err = adapter.lookup_owned(M.URL, request, function(answer) answers[#answers + 1] = answer end)
	helpers.assert_nil(err)
	return assert(operation), state, answers, adapter
end

--- A native selection the adapter admits.
--- @param overrides table|nil
--- @return table
function M.selection(overrides)
	local receipt = { ok = true, proxies = { "http://relay.example:8080", "direct://" }, backend = "GProxyResolverGnome",
		acknowledgement = "native-selection", failure_provenance = "unavailable" }
	for key, value in pairs(overrides or {}) do receipt[key] = value end
	return receipt
end

--- The answer one stdout text produces.
--- @param text string|table A table is encoded as JSON.
--- @param code number|nil
--- @param signal number|nil
--- @return table answer
function M.answer(text, code, signal)
	local operation, state, answers = M.start()
	state.finish(type(text) == "table" and Json.encode(text) or text, code, signal)
	helpers.assert_eq(#answers, 0, "nothing is published before the handles close")
	state.retire()
	helpers.assert_true(operation.is_settled())
	helpers.assert_eq(#answers, 1)
	return answers[1]
end

return M
