--- tests/unit/core/network/engine/test_vscode_bridge_server_calls.lua

--- ==============================================================================
--- MODULE: VS Code Bridge Server Calls And Caret Freshness
--- DESCRIPTION:
--- Pins the exact native conversation of the caret server (which method, which
--- argument, in which order), what each refusal leaves behind, which requests may
--- replace the caret, and the age past which a caret is no longer returned.
---
--- WHY:
--- The server listens for keystroke-adjacent data. A wrong interface argument, a
--- socket left open after a refusal, or a caret served after its session ended
--- all return without an error, so only the exact calls and values reveal them.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"core.fs.adapters.json_codec",
	"core.logger.engine.logger",
	"core.network.engine.vscode_bridge",
}
local CARET_BODY = '{"active":true,"line":7,"visibleStartLine":2,"character":4}'

-- The native conversation of one successful start, then of one settled stop
local START_CALLS = {
	"new(false,false)",
	"setInterface(loopback)",
	"setPort(7878)",
	"setCallback(function)",
	"start()",
	"getPort()",
}
local STOP_CALLS = { "stop()", "getPort()" }





-- ===============================
-- ===============================
-- ======= 1/ Server Rig =========
-- ===============================
-- ===============================

--- Concatenates call lists into one fresh list.
--- @param ... table Call lists.
--- @return table calls Joined list.
local function joined(...)
	local calls = {}
	for _, list in ipairs({ ... }) do
		for _, call in ipairs(list) do calls[#calls + 1] = call end
	end
	return calls
end

--- Returns the first `count` calls of a successful start.
--- @param count number Number of calls to keep.
--- @return table calls Leading calls.
local function start_calls_until(count)
	return { table.unpack(START_CALLS, 1, count) }
end

--- Builds one server double with the arity of hs.httpserver objects.
--- @param rig table Rig that receives the installed callback as `request`.
--- @param native function Recorder of one native call.
--- @return table server Server double.
local function make_server(rig, native)
	local server = { desired_port = 0, port = 0 }
	function server:setInterface(interface)
		return native("setInterface", tostring(interface), function() return self end)
	end
	function server:setPort(port)
		return native("setPort", tostring(port), function()
			self.desired_port = port
			return self
		end)
	end
	function server:setCallback(callback)
		return native("setCallback", type(callback), function()
			rig.request = callback
			return self
		end)
	end
	function server:start()
		return native("start", "", function()
			self.port = self.desired_port
			return self
		end)
	end
	function server:getPort()
		return native("getPort", "", function() return self.port end)
	end
	function server:stop()
		return native("stop", "", function()
			self.port = 0
			return self
		end)
	end
	return server
end

--- Loads the bridge over a recorded native server.
--- `replies[method]` is a queue of overriding replies for that native method: a
--- table with `throws` raises, one with `value` answers it. Without an override
--- the method behaves like the native object: setters, start and stop answer the
--- server itself and getPort answers the port really listened on.
--- @param replies table|nil Reply queues by native method.
--- @return table rig Bridge, recorded calls and logs, clock and callback getter.
local function load_rig(replies)
	replies = replies or {}
	local rig = { calls = {}, lines = {}, announced = 0, levels = {}, messages = {}, now = 1000, servers = 0 }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			rig.lines[#rig.lines + 1] = level .. " " .. tag
			rig.levels[#rig.levels + 1] = level
			rig.messages[#rig.messages + 1] = string.format(format, ...)
		end
	end
	logger.debug = function(tag) rig.lines[#rig.lines + 1] = "debug " .. tag end
	logger.info = function(tag)
		rig.lines[#rig.lines + 1] = "info " .. tag
		rig.announced = rig.announced + 1
	end
	package.loaded["core.logger.engine.logger"] = logger

	--- Records one native call and applies its next queued reply.
	--- @param method string Native method name.
	--- @param arguments string Rendered arguments.
	--- @param default function Native behaviour without an override.
	--- @return any reply Native reply.
	local function native(method, arguments, default)
		rig.calls[#rig.calls + 1] = method .. "(" .. arguments .. ")"
		local reply = replies[method] and table.remove(replies[method], 1)
		if not reply then return default() end
		if reply.throws then error(reply.throws, 0) end
		return reply.value
	end

	rig.bridge = helpers.load_with_stubs("core.network.engine.vscode_bridge", {
		httpserver = {
			new = function(ssl, bonjour)
				return native("new", tostring(ssl) .. "," .. tostring(bonjour), function()
					rig.servers = rig.servers + 1
					return make_server(rig, native)
				end)
			end,
		},
		timer = { secondsSinceEpoch = function() return rig.now end },
	})
	return rig
end

--- Declares one case whose modules and globals are restored on every outcome.
--- @param name string Case name.
--- @param body function Case body.
local function case(name, body)
	helpers.it(name, function() helpers.with_stub_scope(OWNED_MODULES, body) end)
end

--- Asserts that one logged message carries a native detail.
--- @param rig table Server rig.
--- @param detail string Literal native detail.
--- @param label string Case label.
local function assert_logged(rig, detail, label)
	helpers.assert_contains(table.concat(rig.messages, "\n"), detail,
		label .. ": the native reason must reach the log")
end





-- ==================================
-- ==================================
-- ======= 2/ Native Calls ==========
-- ==================================
-- ==================================

helpers.describe("vscode_bridge server native calls", function()
	case("a start then a stop speak to the native server exactly once each", function()
		local rig = load_rig()
		helpers.assert_eq(rig.bridge.start_server(), true)
		helpers.assert_eq(rig.calls, START_CALLS)
		helpers.assert_eq(rig.announced, 1, "the start is announced")
		helpers.assert_eq(rig.bridge.stop_server(), true)
		helpers.assert_eq(rig.announced, 2, "the stop is announced")
		helpers.assert_eq(rig.calls, joined(START_CALLS, STOP_CALLS))
		helpers.assert_eq(rig.bridge.stop_server(), true, "a settled stop has nothing left to do")
		helpers.assert_eq(rig.calls, joined(START_CALLS, STOP_CALLS))
		helpers.assert_eq(rig.announced, 2, "a stop that stops nothing announces nothing")
		helpers.assert_eq(rig.lines, { "debug vscode_bridge", "info vscode_bridge",
			"debug vscode_bridge", "info vscode_bridge" }, "each step is opened, then concluded, without a problem")
	end)

	case("a stop before any start touches nothing", function()
		local rig = load_rig()
		helpers.assert_eq(rig.bridge.stop_server(), true)
		helpers.assert_eq(rig.calls, {})
		helpers.assert_eq(rig.announced, 0)
	end)

	case("a second start replaces the running server after settling it", function()
		local rig = load_rig()
		helpers.assert_eq(rig.bridge.start_server(), true)
		helpers.assert_eq(rig.bridge.start_server(), true)
		helpers.assert_eq(rig.calls, joined(START_CALLS, STOP_CALLS, START_CALLS))
		helpers.assert_eq(rig.servers, 2)
	end)

	case("a second start never opens a server beside one that refuses to stop", function()
		local rig = load_rig({ stop = { { value = false } } })
		helpers.assert_eq(rig.bridge.start_server(), true)
		helpers.assert_eq(rig.bridge.start_server(), false)
		helpers.assert_eq(rig.calls, joined(START_CALLS, { "stop()" }))
		helpers.assert_eq(rig.servers, 1)
		helpers.assert_eq(rig.levels, { "error" })
		helpers.assert_eq(rig.bridge.start_server(), true, "the retained owner settles on the retry")
		helpers.assert_eq(rig.calls, joined(START_CALLS, { "stop()" }, STOP_CALLS, START_CALLS))
	end)
end)

helpers.describe("vscode_bridge server refused start", function()
	case("a refused construction leaves no owner", function()
		for _, refusal in ipairs({
			{ label = "nil", reply = { value = nil }, detail = "nil" },
			{ label = "false", reply = { value = false }, detail = "false" },
			{ label = "throw", reply = { throws = "no socket left" }, detail = "no socket left" },
		}) do
			local rig = load_rig({ new = { refusal.reply } })
			helpers.assert_eq(rig.bridge.start_server(), false, refusal.label)
			helpers.assert_eq(rig.calls, start_calls_until(1), refusal.label)
			helpers.assert_eq(rig.levels, { "error" }, refusal.label)
			assert_logged(rig, refusal.detail, refusal.label)
			helpers.assert_eq(rig.bridge.stop_server(), true, refusal.label)
			helpers.assert_eq(rig.calls, start_calls_until(1), refusal.label)
		end
	end)

	case("each refused step stops there and closes the candidate at once", function()
		local stages = { setInterface = "interface configuration", setPort = "port configuration",
			setCallback = "callback configuration", start = "activation", getPort = "bind verification" }
		for index, method in ipairs({ "setInterface", "setPort", "setCallback", "start", "getPort" }) do
			for _, refusal in ipairs({
				{ label = "throw", reply = { throws = "native refusal" }, detail = "native refusal" },
				{ label = "false", reply = { value = false }, detail = "false" },
				-- Truthy, yet neither the server itself nor the requested port
				{ label = "foreign value", reply = { value = 7879 }, detail = "7879" },
			}) do
				local label = method .. " " .. refusal.label
				local rig = load_rig({ [method] = { refusal.reply } })
				helpers.assert_eq(rig.bridge.start_server(), false, label)
				helpers.assert_eq(rig.calls, joined(start_calls_until(index + 1), STOP_CALLS), label)
				helpers.assert_eq(rig.levels, { "error" }, label)
				assert_logged(rig, refusal.detail, label)
				assert_logged(rig, stages[method] .. " failed", label)
				helpers.assert_eq(rig.bridge.stop_server(), true, label)
				helpers.assert_eq(rig.calls, joined(start_calls_until(index + 1), STOP_CALLS),
					label .. ": the closed candidate must not be stopped twice")
			end
		end
	end)

	case("a candidate that refuses its rollback blocks the next start until it settles", function()
		local rig = load_rig({
			setPort = { { value = false } },
			stop = { { throws = "stop exploded" }, { value = false } },
		})
		local refused = start_calls_until(3)
		helpers.assert_eq(rig.bridge.start_server(), false)
		helpers.assert_eq(rig.calls, joined(refused, { "stop()" }))
		helpers.assert_eq(rig.levels, { "error", "error", "error" },
			"the refusal, the failed stop and the pending cleanup are three facts")
		assert_logged(rig, "stop exploded", "rollback")
		assert_logged(rig, "startup rollback did not stop", "rollback")
		assert_logged(rig, "after port configuration failure", "rollback")
		helpers.assert_eq(rig.bridge.start_server(), false)
		helpers.assert_eq(rig.servers, 1, "no second server while the first may still listen")
		helpers.assert_eq(rig.bridge.start_server(), true)
		helpers.assert_eq(rig.calls,
			joined(refused, { "stop()", "stop()" }, STOP_CALLS, START_CALLS))
	end)
end)

helpers.describe("vscode_bridge server refused stop", function()
	case("a stop is settled only by the server itself and a closed port", function()
		for _, refusal in ipairs({
			{ label = "stop throws", replies = { stop = { { throws = "stop exploded" } } },
				calls = { "stop()" }, detail = "stop exploded" },
			{ label = "stop answers nil", replies = { stop = { { value = nil } } },
				calls = { "stop()" }, detail = "nil" },
			{ label = "stop answers true", replies = { stop = { { value = true } } },
				calls = { "stop()" }, detail = "true" },
			{ label = "port still open", replies = { getPort = { { value = 7878 }, { value = 7878 } } },
				calls = STOP_CALLS, detail = "7878" },
			{ label = "port unknown", replies = { getPort = { { value = 7878 }, { value = nil } } },
				calls = STOP_CALLS, detail = "nil" },
			{ label = "port throws", replies = { getPort = { { value = 7878 }, { throws = "port lost" } } },
				calls = STOP_CALLS, detail = "port lost" },
		}) do
			local rig = load_rig(refusal.replies)
			helpers.assert_eq(rig.bridge.start_server(), true, refusal.label)
			rig.request("POST", "/caret", {}, CARET_BODY)
			helpers.assert_eq(rig.bridge.stop_server(), false, refusal.label)
			helpers.assert_eq(rig.calls, joined(START_CALLS, refusal.calls), refusal.label)
			helpers.assert_eq(rig.levels, { "error" }, refusal.label)
			assert_logged(rig, refusal.detail, refusal.label)
			assert_logged(rig, "HTTP server shutdown ", refusal.label)
			helpers.assert_eq(rig.bridge.get_caret(5).line, 7,
				refusal.label .. ": a server still up keeps its caret")
			helpers.assert_eq(rig.bridge.stop_server(), true, refusal.label)
			helpers.assert_eq(rig.calls, joined(START_CALLS, refusal.calls, STOP_CALLS), refusal.label)
			helpers.assert_nil(rig.bridge.get_caret(5), refusal.label)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Requests And Freshness ========
-- ==========================================
-- ==========================================

helpers.describe("vscode_bridge caret requests", function()
	case("only a POST on /caret replaces the caret, and every request is answered", function()
		for _, request in ipairs({
			{ method = "POST", path = "/caret", accepted = true },
			{ method = "GET", path = "/caret", accepted = false },
			{ method = "post", path = "/caret", accepted = false },
			{ method = "POST", path = "/", accepted = false },
			{ method = "POST", path = "/caret/", accepted = false },
			{ method = "GET", path = "/", accepted = false },
		}) do
			local label = request.method .. " " .. request.path
			local rig = load_rig()
			rig.bridge.start_server()
			local body, status, headers = rig.request(request.method, request.path, {}, CARET_BODY)
			helpers.assert_eq(body, "{}", label)
			helpers.assert_eq(status, 200, label)
			helpers.assert_eq(headers, { ["Content-Type"] = "application/json" }, label)
			local expected = nil
			if request.accepted then
				expected = { active = true, line = 7, visibleStartLine = 2, character = 4, _ts = 1000 }
			end
			helpers.assert_eq(rig.bridge.get_caret(5), expected, label)
		end
	end)

	case("the arrival time comes from the local clock, never from the request", function()
		local rig = load_rig()
		rig.bridge.start_server()
		rig.request("POST", "/caret", {}, '{"active":true,"_ts":999999}')
		helpers.assert_eq(rig.bridge.get_caret(5)._ts, 1000)
		rig.now = 1002
		rig.request("POST", "/caret", {}, '{"active":false}')
		helpers.assert_eq(rig.bridge.get_caret(5), { active = false, _ts = 1002 })
	end)

	case("a caret is returned up to its maximum age, bound included", function()
		for _, age in ipairs({
			{ max_age = nil, elapsed = 0, fresh = true },
			{ max_age = nil, elapsed = 5, fresh = true },
			{ max_age = nil, elapsed = 5.25, fresh = false },
			{ max_age = 2, elapsed = 2, fresh = true },
			{ max_age = 2, elapsed = 2.25, fresh = false },
			{ max_age = 8, elapsed = 8, fresh = true },
			{ max_age = 0, elapsed = 0, fresh = true },
			{ max_age = 0, elapsed = 0.25, fresh = false },
		}) do
			local label = "max " .. tostring(age.max_age) .. " after " .. age.elapsed
			local rig = load_rig()
			helpers.assert_nil(rig.bridge.get_caret(age.max_age), "no caret before any request")
			rig.bridge.start_server()
			rig.request("POST", "/caret", {}, '{"line":3}')
			rig.now = 1000 + age.elapsed
			local expected = age.fresh and { line = 3, _ts = 1000 } or nil
			helpers.assert_eq(rig.bridge.get_caret(age.max_age), expected, label)
		end
	end)
end)

return true
