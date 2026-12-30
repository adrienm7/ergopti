--- tests/unit/core/network/adapters/system_proxy/test_system_proxy_lookup.lua

--- ==============================================================================
--- MODULE: System Proxy Lookup, Its Requests and Its Native Failures
--- DESCRIPTION:
--- Beside the ownership controls of test_system_proxy_callbacks.lua, these cases
--- pin what core/network/adapters/system_proxy.lua admits and hands to its child:
--- 1. the bounds of a request and the packet written to the child;
--- 2. the closed reason of each native failure, with every handle released;
--- 3. cancellation, retry and publication order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Ports = require("tests.support.core.network.proxy_lookup_ports")

local TERM_KILL = { "sigterm", "sigkill" }

--- The signals sent, checked to go to the child's own group.
local function signals(state)
	local sent = {}
	for _, call in ipairs(state.of("kill")) do
		helpers.assert_eq(call[1], -Ports.PID)
		sent[#sent + 1] = call[2]
	end
	return sent
end

--- Whether every handle the adapter opened was closed exactly once.
local function released(state)
	local closed = {}
	for _, call in ipairs(state.of("close")) do closed[call[1].name] = (closed[call[1].name] or 0) + 1 end
	for _, handle in ipairs(state.handles) do if closed[handle.name] ~= 1 then return false end end
	return true
end

local function raise() error("fixture native fault") end

helpers.describe("system proxy lookup: the request", function()
	helpers.it("(proxy-lookup) admits exactly the documented options", function()
		local function callback() end
		local cases = {
			{ {}, nil }, { { timeout_ms = 1 }, nil }, { { on_native_terminal = callback }, nil },
			{ { pac_check_timeout_ms = 1 }, nil }, { { pac_check_timeout_ms = 60000 }, nil },
			{ { owner = "" }, "proxy-options-invalid" }, { { owner = 7 }, "proxy-options-invalid" },
			{ { timeout_ms = 0 }, "proxy-options-invalid" }, { { timeout_ms = 1.5 }, "proxy-options-invalid" },
			{ { timeout_ms = "9" }, "proxy-options-invalid" }, { { on_native_terminal = "f" }, "proxy-options-invalid" },
			{ { pac_check_timeout_ms = 0 }, "proxy-options-invalid" }, { { pac_check_timeout_ms = 60001 }, "proxy-options-invalid" },
			{ { pac_check_timeout_ms = 2.5 }, "proxy-options-invalid" }, { { pac_check_timeout_ms = "2" }, "proxy-options-invalid" },
		}
		for index, case in ipairs(cases) do
			local adapter, state = Ports.load()
			local options = { owner = "owner", timeout_ms = 317 }
			for key, value in pairs(case[1]) do options[key] = value end
			local operation, err = adapter.lookup_owned(Ports.URL, options, callback)
			helpers.assert_eq(err, case[2], "case " .. index)
			helpers.assert_eq(operation ~= nil, case[2] == nil, "case " .. index)
			helpers.assert_eq(#state.handles > 0, case[2] == nil, "a refusal allocates nothing, case " .. index)
		end
		local adapter = Ports.load()
		for index, url in ipairs({ "", "http://a\r", "http://a\nb", "http://a\0b", 7 }) do
			local operation, err = adapter.lookup_owned(url, { owner = "o", timeout_ms = 1 }, callback)
			helpers.assert_eq({ operation, err }, { nil, "proxy-request-invalid" }, "url " .. index)
		end
		helpers.assert_eq({ adapter.lookup_owned(nil, { owner = "o", timeout_ms = 1 }, callback) }, { nil, "proxy-request-invalid" })
		helpers.assert_eq({ adapter.lookup_owned(Ports.URL, "options", callback) }, { nil, "proxy-options-invalid" })
		helpers.assert_eq({ adapter.lookup_owned(Ports.URL, { owner = "o", timeout_ms = 1 }, nil) }, { nil, "proxy-options-invalid" })
		helpers.assert_eq(adapter.is_owned("o"), false)
	end)

	helpers.it("(proxy-lookup) hands the child its packet, script and private pipes", function()
		local _, state = Ports.start({ paths = { shared = "/shared root", driver = "/driver root" } },
			{ probe_curl = true, environment_exclusions = { "http_proxy" }, pac_check_timeout_ms = 9 })
		helpers.assert_eq(Json.decode(state.input), { url = Ports.URL, probe_curl = true, environment_exclusions = { "http_proxy" },
			pac_check_timeout_ms = 9 })
		helpers.assert_eq(state.program, "/runtime/luajit")
		helpers.assert_eq(state.options.args, { "/driver root/core/network/adapters/system_proxy_probe.lua", "/shared root" })
		helpers.assert_eq(state.options.detached, true)
		for _, call in ipairs(state.of("new_pipe")) do helpers.assert_eq(call[1], false) end
		local names = {}
		for index = 1, 3 do names[index] = state.options.stdio[index].name end
		helpers.assert_eq(names, { "pipe1", "pipe2", "pipe3" })
		helpers.assert_eq(state.of("write")[1][1].name, "pipe1")
		local armed = state.of("timer_start")[1]
		helpers.assert_eq({ armed[1].name, armed[2], armed[3] }, { "timer4", 317, 0 })
		for _, value in ipairs({ false, 1, "true" }) do
			local _, plain = Ports.start(nil, { probe_curl = value })
			helpers.assert_eq(Json.decode(plain.input), { url = Ports.URL, probe_curl = false })
		end
	end)
end)

helpers.describe("system proxy lookup: the packet and the installation", function()
	helpers.it("(proxy-lookup) bounds the packet it writes", function()
		local adapter, state = Ports.load()
		local spare = 65536 - #Json.encode({ url = "", probe_curl = false })
		assert(adapter.lookup_owned(string.rep("u", spare), { owner = "largest", timeout_ms = 1 }, function() end))
		helpers.assert_eq(#state.input, 65536)
		for _, options in ipairs({ { owner = "o", timeout_ms = 1 }, { owner = "o", timeout_ms = 1, environment_exclusions = function() end } }) do
			local url = options.environment_exclusions and Ports.URL or string.rep("u", spare + 1)
			helpers.assert_eq({ adapter.lookup_owned(url, options, function() end) }, { nil, "proxy-request-invalid" })
		end
	end)

	helpers.it("(proxy-lookup) refuses a runtime or installation it cannot start", function()
		local cases = {
			{ { luv = false }, "proxy-async-unavailable" }, { { paths = { driver = "/d" } }, "proxy-installation-incomplete" },
			{ { paths = { shared = "", driver = "/d" } }, "proxy-installation-incomplete" }, { { paths = { shared = "/s" } }, "proxy-installation-incomplete" },
			{ { paths = { shared = "/s", driver = "" } }, "proxy-installation-incomplete" },
			{ { paths = { shared = "/s", driver = "/d\0x" } }, "proxy-argv-invalid" },
		}
		for index, case in ipairs(cases) do
			local adapter, state = Ports.load(case[1])
			local operation, err = adapter.lookup_owned(Ports.URL, { owner = "o", timeout_ms = 1 }, function() end)
			helpers.assert_eq({ operation, err }, { nil, case[2] }, "case " .. index)
			helpers.assert_eq(#state.handles, 0, "case " .. index)
			helpers.assert_eq(adapter.is_owned("o"), false, "case " .. index)
		end
	end)
end)

helpers.describe("system proxy lookup: native failures", function()
	helpers.it("(proxy-lookup) names an allocation or spawn failure and releases what it opened", function()
		--- Fails the nth call of one port.
		local function failing(name, nth, answer)
			return { answers = { [name] = function(count, default, ...) if count == nth then return answer() end; return default(...) end } }
		end
		local function none() return nil end
		local cases = {
			{ failing("new_pipe", 1, none), "proxy-handles-unavailable", 0 }, { failing("new_pipe", 3, none), "proxy-handles-unavailable", 2 },
			{ failing("new_pipe", 2, raise), "proxy-handles-unavailable", 1 }, { failing("new_timer", 1, none), "proxy-handles-unavailable", 3 },
			{ failing("spawn", 1, none), "proxy-child-unavailable", 4 }, { failing("spawn", 1, raise), "proxy-child-unavailable", 4 },
			{ failing("spawn", 1, function() return nil, 9 end), "proxy-child-unavailable", 4 },
		}
		for index, case in ipairs(cases) do
			local operation, state, answers, adapter = Ports.start(case[1])
			helpers.assert_eq(#state.handles, case[3], "case " .. index)
			helpers.assert_eq(operation.is_settled(), case[3] == 0, "case " .. index)
			state.retire()
			helpers.assert_true(operation.is_settled() and released(state), "case " .. index)
			helpers.assert_eq(answers, { { ok = false, error = case[2] } }, "case " .. index)
			helpers.assert_eq(signals(state), {}, "there is no child to stop, case " .. index)
			helpers.assert_eq(adapter.is_owned("owner"), false, "case " .. index)
		end
		local operation, state = Ports.start(failing("spawn", 1, function() return { name = "process" }, nil end))
		state.retire()
		helpers.assert_true(operation.is_settled(), "a child without a number was never started")
	end)

	helpers.it("(proxy-lookup) stops the child when a native start is refused", function()
		local refusals = { raise, function() return false end, function() return 0, "EINVAL" end, function() return nil end }
		for _, name in ipairs({ "timer_start", "read_start", "write", "shutdown" }) do
			for index, refusal in ipairs(refusals) do
				local label = name .. " " .. index
				local operation, state, answers = Ports.start({ answers = { [name] = refusal } })
				if name == "shutdown" then state.written(nil) end
				helpers.assert_eq(signals(state), TERM_KILL, label)
				helpers.assert_eq(#state.of("write"), (name == "write" or name == "shutdown") and 1 or 0, label)
				helpers.assert_eq(#state.of("read_start"), name == "timer_start" and 0 or name == "read_start" and 1 or 2, label)
				state.exit(0, 9)
				state.retire()
				helpers.assert_true(operation.is_settled() and released(state), label)
				helpers.assert_eq(answers, { { ok = false, error = (name == "write" or name == "shutdown") and "proxy-input-failed"
					or "proxy-supervision-failed" } }, label)
			end
		end
	end)
end)

helpers.describe("system proxy lookup: a running child", function()
	helpers.it("(proxy-lookup) stops the child on a stream, input or time failure, once", function()
		local cases = {
			{ function(state) state.options.stdio[2].read("EIO") end, "proxy-stream-failed" },
			{ function(state) state.options.stdio[3].read("EIO") end, "proxy-stream-failed" },
			{ function(state) state.written("EPIPE") end, "proxy-input-failed" },
			{ function(state) state.written(nil); state.shut("ENOTCONN") end, "proxy-input-failed" },
			{ function(state) state.expire() end, "proxy-lookup-timeout" },
			{ function(state) state.options.stdio[2].read(nil, string.rep("x", 65536)); state.options.stdio[2].read(nil, "x") end, "proxy-output-too-large" },
			{ function(state) state.options.stdio[3].read(nil, string.rep("x", 65535)); state.options.stdio[3].read(nil, "xx") end, "proxy-output-too-large" },
		}
		for index, case in ipairs(cases) do
			local operation, state, answers = Ports.start()
			case[1](state)
			helpers.assert_eq(signals(state), TERM_KILL, "case " .. index)
			-- Everything that arrives later is ignored.
			state.expire()
			state.written("late"); if state.shut then state.shut("late") end
			state.options.stdio[2].read("late"); state.options.stdio[3].read(nil, nil)
			helpers.assert_eq(signals(state), TERM_KILL, "case " .. index)
			state.retire()
			helpers.assert_eq(operation.is_settled(), false, "the child still runs, case " .. index)
			state.exit(0, 9)
			state.retire()
			helpers.assert_true(operation.is_settled() and released(state), "case " .. index)
			helpers.assert_eq(answers, { { ok = false, error = case[2] } }, "case " .. index)
		end
	end)

	helpers.it("(proxy-lookup) admits output up to its bound and ends the child's input after the packet", function()
		local operation, state, answers = Ports.start()
		local text = Json.encode(Ports.selection())
		helpers.assert_eq(#state.of("shutdown"), 0)
		state.written(nil)
		helpers.assert_eq(state.of("shutdown")[1][1].name, "pipe1")
		helpers.assert_eq(#state.of("close"), 0)
		state.shut(nil)
		helpers.assert_eq(state.of("close")[1][1].name, "pipe1", "the child sees the end of its input")
		state.options.stdio[3].read(nil, string.rep("e", 65536))
		state.options.stdio[2].read(nil, text)
		state.finish(string.rep(" ", 65536 - #text))
		state.retire()
		helpers.assert_true(operation.is_settled() and released(state))
		helpers.assert_eq(answers, { Ports.selection() })
		helpers.assert_eq(signals(state), {})
		helpers.assert_eq(state.errors, 0)
	end)

	helpers.it("(proxy-lookup) waits for the exit and both ends of file in any order", function()
		local events = {
			function(state) state.options.stdio[2].read(nil, nil) end, function(state) state.options.stdio[3].read(nil, nil) end,
			function(state) state.exit(0, 0) end,
		}
		for first = 1, 3 do
			local _, state, answers = Ports.start()
			state.options.stdio[2].read(nil, Json.encode(Ports.selection()))
			for step = 0, 2 do
				state.retire()
				helpers.assert_eq(#state.of("timer_stop"), 0, "still running, order " .. first)
				events[(first + step - 1) % 3 + 1](state)
			end
			state.retire()
			helpers.assert_eq(answers, { Ports.selection() }, "order " .. first)
		end
	end)
end)

helpers.describe("system proxy lookup: ownership", function()
	helpers.it("(proxy-lookup) publishes the terminal result early, then the answer, then each listener", function()
		local order = {}
		local adapter, state = Ports.load()
		local operation
		operation = assert(adapter.lookup_owned(Ports.URL, { owner = "owner", timeout_ms = 5, on_native_terminal = function(result)
			order[#order + 1] = "terminal " .. tostring(result.ok) .. " " .. tostring(operation.is_settled())
		end }, function() order[#order + 1] = "answer " .. tostring(adapter.is_owned("owner")) end))
		helpers.assert_eq(operation.on_settled("listener"), false)
		for index = 1, 2 do helpers.assert_eq(operation.on_settled(function() order[#order + 1] = "listener " .. index end), true) end
		state.finish(Json.encode(Ports.selection()))
		helpers.assert_eq(order, { "terminal true false" })
		helpers.assert_eq(#state.of("timer_stop"), 1)
		helpers.assert_eq(#state.of("read_stop"), 3)
		state.retire()
		helpers.assert_eq(order, { "terminal true false", "answer false", "listener 1", "listener 2" })
		helpers.assert_eq(operation.on_settled(function() order[#order + 1] = "late" end), true)
		helpers.assert_eq(order[5], "late")
		local calls = #state.calls
		helpers.assert_eq({ operation.cancel(), operation.retry_cleanup() }, { true, true })
		helpers.assert_eq(#state.calls, calls, "a finished lookup touches no native handle again")
		helpers.assert_eq(signals(state), {})
		helpers.assert_eq(state.errors, 0)
	end)

	helpers.it("(proxy-lookup) answers once when each close is over in its own call", function()
		local operation, state, answers = Ports.start({ answers = { close = function(_, _, handle, callback) handle.closing = true; callback() end } })
		local told = 0
		operation.on_settled(function() told = told + 1 end)
		state.finish(Json.encode(Ports.selection()))
		helpers.assert_eq({ #answers, told, operation.is_settled() }, { 1, 1, true })
	end)

	helpers.it("(proxy-lookup) reports each raising callback", function()
		local adapter, state = Ports.load()
		local operation = assert(adapter.lookup_owned(Ports.URL, { owner = "owner", timeout_ms = 5, on_native_terminal = raise }, raise))
		operation.on_settled(raise)
		state.finish("{}")
		helpers.assert_eq(state.errors, 1)
		state.retire()
		helpers.assert_eq(state.errors, 3)
		operation.on_settled(raise)
		helpers.assert_eq(state.errors, 4)
	end)
end)

helpers.describe("system proxy lookup: the early result", function()
	helpers.it("(proxy-lookup) names a cancellation, and tells one failure once however often it is met", function()
		local results = {}
		local function start(answers)
			local adapter, state = Ports.load({ answers = answers })
			local operation = assert(adapter.lookup_owned(Ports.URL, { owner = "owner", timeout_ms = 5,
				on_native_terminal = function(result) results[#results + 1] = result end }, function() end))
			return operation, state
		end
		start().cancel()
		-- The end of the input fails in its callback, then as the answer of the same call.
		local _, state = start({ shutdown = function(_, _, _, callback) callback("ENOTCONN"); return nil end })
		state.written(nil)
		helpers.assert_eq(results, { { ok = false, error = "proxy-cancelled" }, { ok = false, error = "proxy-input-failed" } })
	end)
end)

helpers.describe("system proxy lookup: cancellation and retry", function()
	helpers.it("(proxy-lookup) keeps a refused logical cancel running, and forces any other", function()
		local refused = { answers = { kill = function() return nil, "EPERM", "EPERM" end } }
		local operation, state, answers = Ports.start(refused, { logical_cancel = true })
		helpers.assert_eq(operation.cancel(), false)
		helpers.assert_eq(#state.of("close"), 0)
		state.finish(Json.encode(Ports.selection()))
		state.retire()
		helpers.assert_eq(#answers, 1, "a refused cancel leaves the lookup its answer")
		for _, options in ipairs({ {}, { logical_cancel = 1 } }) do
			operation, state, answers = Ports.start(refused, options)
			helpers.assert_eq(operation.cancel(), false)
			helpers.assert_eq(#state.of("close"), 4)
			helpers.assert_eq(operation.retry_cleanup(), false, "the child still refuses its signal")
			state.exit(0, 9)
			state.retire()
			helpers.assert_eq({ operation.is_settled(), #answers }, { true, 0 })
		end
		operation, state, answers = Ports.start(nil, { logical_cancel = true })
		helpers.assert_eq(operation.cancel(), true)
		helpers.assert_eq(signals(state), TERM_KILL)
		state.exit(0, 9)
		state.retire()
		helpers.assert_eq({ operation.is_settled(), #answers }, { true, 0 })
	end)

	helpers.it("(proxy-lookup) asks a child again that could not be stopped, until it is over", function()
		local refused = true
		local operation, state = Ports.start({ answers = { kill = function(_, default, ...) if refused then return nil, "refused", "EPERM" end; return default(...) end } })
		helpers.assert_eq(operation.cancel(), false)
		helpers.assert_eq(signals(state), { "sigterm" })
		refused = false
		helpers.assert_eq({ operation.retry_cleanup(), signals(state) }, { false, { "sigterm", "sigterm", "sigkill" } })
		state.exit(0, 9)
		state.retire()
		helpers.assert_eq({ operation.retry_cleanup(), #signals(state) }, { true, 3 }, "a child that is over is asked nothing more")
	end)

	helpers.it("(proxy-lookup) retries a refused close, and never one that may be pending", function()
		--- Refuses the first close of the stdout pipe.
		local function refusing(answer, closing)
			return { answers = {
				close = function(_, default, handle, callback)
					if handle.name ~= "pipe2" or handle.tried then return default(handle, callback) end
					handle.tried = true
					return answer(callback, handle)
				end,
				is_closing = function(_, default, handle) if handle.tried and closing then return closing() end; return default(handle) end,
			} }
		end
		local cases = {
			{ refusing(raise), 2 }, { refusing(function() return false end), 2 }, { refusing(function() return nil, "EBADF" end), 2 },
			{ refusing(function() return false end, function() return true end), 1 }, { refusing(function() return false end, raise), 1 },
			{ refusing(function(callback) callback(); return false end), 1, true },
		}
		for index, case in ipairs(cases) do
			local operation, state, answers = Ports.start(case[1])
			state.finish(Json.encode(Ports.selection()))
			state.retire()
			helpers.assert_eq(operation.is_settled(), case[3] == true, "case " .. index)
			helpers.assert_eq(operation.retry_cleanup(), case[3] == true, "case " .. index)
			state.retire()
			local tries = 0
			for _, call in ipairs(state.of("close")) do if call[1].name == "pipe2" then tries = tries + 1 end end
			helpers.assert_eq(tries, case[2], "case " .. index)
			helpers.assert_eq(#answers, (case[3] or case[2] == 2) and 1 or 0, "case " .. index)
		end
	end)
end)

return helpers
