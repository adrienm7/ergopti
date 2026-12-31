--- tests/unit/ai/engine/settings/entries/test_api_token_store_background_behaviour.lua

--- ==============================================================================
--- MODULE: API Token Store Background Behavior
--- DESCRIPTION:
--- The child processes of the background store, clear and lock probe: their exact
--- arguments, environment and callbacks.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.token_store_world")


--- Runs store_async over a scripted child and returns what came back.
local function stored_async(world, result, calls)
	local out = {}
	calls = calls or {}
	World.with_store(world, function(store)
		store._set_async_start_for_test(World.starter(calls, result))
		store.store_async("entry", "csk-CANARY", 1234, function(reference, reason)
			out.answers, out.reference, out.reason = (out.answers or 0) + 1, reference, reason
		end)
	end)
	return out, calls
end

local function probed(world, result, override)
	local out, calls = {}, {}
	World.with_store(world, function(store)
		store._set_async_start_for_test(World.starter(calls, result))
		if override then store._set_probe_tool_for_test(override) end
		out.operation = store.probe_lock_async(321, function(state, reason)
			out.state, out.reason = state, reason
		end)
	end)
	return out, calls
end

--- The variable the feed script reads the key from, asked of the module itself.
--- @return string
local function input_variable()
	local calls = {}
	stored_async(World.new_world(), { exit_code = 0 }, calls)
	return assert(calls[1].args[2]:match("%$([%u_]+)"), "the feed script names its variable")
end

helpers.describe("api_token_store: background calls", function()
	helpers.it("feeds the key through the child's environment, never its arguments", function()
		local world = World.new_world()
		local INPUT = input_variable()
		world.environment = {
			B = "2", A = "1", ["BAD=NAME"] = "x", ["NUL\0NAME"] = "x", VALUE_NUL = "x\0y",
			NUMBER = 5, [7] = "seven", [INPUT] = "stale", EMPTY = "",
			["=LEADING"] = "x", ["\0LEADING"] = "x", VALUE_LEADING_NUL = "\0y",
			Z = "26", M = "13", Q = "17", C = "3", X = "24", F = "6", T = "20", K = "11",
		}
		local out, calls = stored_async(world, { exit_code = 0 })
		helpers.assert_eq(out.reference, World.REFERENCE)
		helpers.assert_eq(out.answers, 1)
		local call = calls[1]
		helpers.assert_eq(call.program, "/bin/sh")
		helpers.assert_eq(call.options.timeout_ms, 1234)
		helpers.assert_eq(table.concat(call.options.env, "|"),
			"A=1|B=2|C=3|EMPTY=|F=6|K=11|M=13|Q=17|T=20|X=24|Z=26|" .. INPUT .. "=csk-CANARY")
		helpers.assert_eq(call.args[1], "-c")
		helpers.assert_eq(call.args[3], World.TOOL_PATH)
		helpers.assert_eq(call.args[4], "store")
		helpers.assert_eq(call.args[#call.args], "entry#" .. World.HEX)
		for _, argument in ipairs(call.args) do helpers.assert_eq(argument:find("CANARY", 1, true), nil) end
	end)

	helpers.it("refuses when the environment cannot be read", function()
		local cases = {
			function(world) world.uv.os_environ = nil end,
			function(world) world.uv.os_environ = function() error("denied") end end,
			function(world) world.uv.os_environ = function() return "text" end end,
		}
		for index, break_environment in ipairs(cases) do
			local world = World.new_world()
			break_environment(world)
			local out, calls = stored_async(world, { exit_code = 0 })
			helpers.assert_eq(out.reference, nil, "case " .. index)
			helpers.assert_eq(out.reason, "the process environment is unreadable", "case " .. index)
			helpers.assert_eq(#calls, 0, "case " .. index)
		end
	end)

	helpers.it("returns a reference only for a child that exited with success", function()
		local exited = require("diagnostics._generated.adapter_errors").PROCESS_EXITED_UNSUCCESSFULLY
		local cases = {
			{ result = { exit_code = 1, error = exited, stderr = "no bus\n" }, reason = "no bus" },
			{ result = { exit_code = 2, error = exited }, reason = "exit status 2" },
			{ result = { exit_code = 0, error = "timeout" }, reason = "timeout" },
			{ result = "nothing", reason = "no process result" },
		}
		for index, case in ipairs(cases) do
			local out = stored_async(World.new_world(), case.result)
			helpers.assert_eq(out.reference, nil, "case " .. index)
			helpers.assert_eq(out.reason, case.reason, "case " .. index)
			helpers.assert_eq(out.answers, 1, "case " .. index)
		end
	end)

	helpers.it("answers once when the child cannot start", function()
		for _, start in ipairs({ function() error("spawn refused") end, function() return nil end }) do
			World.with_store(World.new_world(), function(store)
				store._set_async_start_for_test(start)
				local answers, reason = 0, nil
				local operation = store.store_async("entry", "key", 5, function(_, text)
					answers, reason = answers + 1, text
				end)
				helpers.assert_eq(operation, nil)
				helpers.assert_eq(answers, 1)
				helpers.assert_true(reason:find("the process could not start: ", 1, true) == 1, reason)
			end)
		end
	end)
end)

helpers.describe("api_token_store: background calls (part 2)", function()
	helpers.it("gives every child its own owner and returns it for cancellation", function()
		World.with_store(World.new_world(), function(store)
			local calls = {}
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			local first = store.store_async("entry", "key", 5, function() end)
			local second = store.clear_async(World.REFERENCE, 5, function() end)
			helpers.assert_eq(type(first.cancel), "function")
			helpers.assert_eq(type(second.cancel), "function")
			helpers.assert_eq(calls[1].options.owner, "api_token_store:1")
			helpers.assert_eq(calls[2].options.owner, "api_token_store:2")
		end)
	end)

	helpers.it("refuses an unusable request before starting any child", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			local calls, reasons = {}, {}
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			local function keep(reference, reason) helpers.assert_eq(reference, nil) reasons[#reasons + 1] = reason end
			store.store_async(7, "key", 5, keep)
			store.store_async("", "key", 5, keep)
			store.store_async("entry", 7, 5, keep)
			store.store_async("entry", "", 5, keep)
			store.store_async("entry", string.rep("k", 8193), 5, keep)
			world.uv.random = nil
			store.store_async("entry", "key", 5, keep)
			helpers.assert_eq(table.concat(reasons, "|"), string.rep("an entry id and a key are required|", 4)
				.. "API key exceeds secret-tool input capacity|secure random revision unavailable")
			helpers.assert_eq(#calls, 0)
		end)
	end)

	helpers.it("accepts a key of exactly the input capacity", function()
		World.with_store(World.new_world(), function(store)
			local calls, reference = {}, nil
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			store.store_async("entry", string.rep("k", 8192), 5, function(value) reference = value end)
			helpers.assert_eq(reference, World.REFERENCE)
		end)
	end)

	helpers.it("answers from a test backend without starting a child", function()
		World.with_store(World.new_world(), function(store)
			local calls, seen = {}, {}
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			local accept = true
			store._set_backend_for_test({
				unavailable = function() end,
				store = function(name, token) seen.name, seen.token = name, token return accept, "full" end,
				clear = function(name) seen.cleared = name return accept, "full" end,
			})
			local reference, reason
			local function keep(a, b) reference, reason = a, b end
			store.store_async("entry", "key", 5, keep)
			helpers.assert_eq(reference, World.REFERENCE)
			helpers.assert_eq(seen.token, "key")
			store.clear_async(World.REFERENCE, 5, keep)
			helpers.assert_eq(reference, true)
			helpers.assert_eq(seen.cleared, "entry#" .. World.HEX)
			accept = false
			store.store_async("entry", "key", 5, keep)
			helpers.assert_eq(reference, nil)
			helpers.assert_eq(reason, "full")
			store.clear_async(World.REFERENCE, 5, keep)
			helpers.assert_eq(reference, false)
			helpers.assert_eq(reason, "full")
			helpers.assert_eq(#calls, 0)
		end)
	end)
end)

helpers.describe("api_token_store: background calls (part 3)", function()
	helpers.it("reports a background clear as done only on success", function()
		local function cleared(result)
			local out, calls = {}, {}
			World.with_store(World.new_world(), function(store)
				store._set_async_start_for_test(World.starter(calls, result))
				store.clear_async(World.REFERENCE, 77, function(ok, reason) out.ok, out.reason = ok, reason end)
			end)
			return out, calls[1]
		end
		local out, call = cleared({ exit_code = 0 })
		helpers.assert_eq(out.ok, true)
		helpers.assert_eq(out.reason, nil)
		helpers.assert_eq(call.program, World.TOOL_PATH)
		helpers.assert_eq(call.args[1], "clear")
		helpers.assert_eq(call.args[#call.args], "entry#" .. World.HEX)
		helpers.assert_eq(call.options.timeout_ms, 77)
		helpers.assert_eq(call.options.env, nil)
		out = cleared({ exit_code = 1, stderr = "locked" })
		helpers.assert_eq(out.ok, false)
		helpers.assert_eq(out.reason, "locked")
		out = cleared({ error = "timeout" })
		helpers.assert_eq(out.ok, false)
		helpers.assert_eq(out.reason, "timeout")
	end)

	helpers.it("requires a callback for every background call", function()
		World.with_store(World.new_world(), function(store)
			for _, call in ipairs({
				function() store.store_async("entry", "key", 5) end,
				function() store.clear_async(World.REFERENCE, 5) end,
				function() store.probe_lock_async(5) end,
			}) do
				local ok, problem = pcall(call)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(problem):find("a callback is required", 1, true) ~= nil, tostring(problem))
			end
		end)
	end)
end)

helpers.describe("api_token_store: lock probe", function()
	helpers.it("reads the default collection's Locked property over D-Bus", function()
		local world = World.new_world()
		local out, calls = probed(world, { exit_code = 0, stdout = "(<true>,)\n" })
		helpers.assert_eq(out.state, "locked")
		helpers.assert_eq(type(out.operation.cancel), "function")
		helpers.assert_eq(calls[1].program, "/trusted/gdbus")
		helpers.assert_eq(calls[1].options.timeout_ms, 321)
		helpers.assert_eq(table.concat(calls[1].args, " "), "call --session --dest org.freedesktop.secrets "
			.. "--object-path /org/freedesktop/secrets/aliases/default "
			.. "--method org.freedesktop.DBus.Properties.Get org.freedesktop.Secret.Collection Locked")
		helpers.assert_eq(world.has[1].name, "gdbus")
		helpers.assert_eq(world.has[1].trusted, true)
		helpers.assert_eq(probed(World.new_world(), { exit_code = 0, stdout = "(<false>,)\n" }).state, "unlocked")
	end)

	helpers.it("answers unknown when D-Bus does not say", function()
		for _, stdout in ipairs({ "(<true>,)", "(<false>,)", "" }) do
			local out = probed(World.new_world(), { exit_code = 1, stdout = stdout, stderr = "no collection" })
			helpers.assert_eq(out.state, "unknown")
			helpers.assert_eq(out.reason, "no collection")
		end
		local out = probed(World.new_world(), { exit_code = 0, stdout = "(<@mv nothing>,)" })
		helpers.assert_eq(out.state, "unknown")
		out = probed(World.new_world(), { error = "timeout" })
		helpers.assert_eq(out.reason, "timeout")
	end)

	helpers.it("runs a stand-in probe tool when a test installed one", function()
		local world = World.new_world()
		local out, calls = probed(world, { exit_code = 0, stdout = "(<true>,)" }, "/stand/in")
		helpers.assert_eq(out.state, "locked")
		helpers.assert_eq(calls[1].program, "/stand/in")
		helpers.assert_eq(world.has[1].name, "/stand/in")
	end)

	helpers.it("says gdbus is missing without starting anything", function()
		local world = World.new_world()
		world.has_command = function() return false end
		local out, calls = probed(world, { exit_code = 0, stdout = "(<true>,)" })
		helpers.assert_eq(out.state, "unknown")
		helpers.assert_eq(out.reason, "gdbus is not installed")
		helpers.assert_eq(#calls, 0)
	end)

	helpers.it("reads a locked test backend as locked, and one that cannot tell as unknown", function()
		World.with_store(World.new_world(), function(store)
			local calls = {}
			store._set_async_start_for_test(World.starter(calls, {}))
			local function state_of(backend)
				store._set_backend_for_test(backend)
				local state
				store.probe_lock_async(5, function(value) state = value end)
				return state
			end
			helpers.assert_eq(state_of({ locked = function() return true end }), "locked")
			helpers.assert_eq(state_of({ locked = function() return nil end }), "unknown")
			helpers.assert_eq(state_of({}), "unknown")
			helpers.assert_eq(#calls, 0)
		end)
	end)
end)
