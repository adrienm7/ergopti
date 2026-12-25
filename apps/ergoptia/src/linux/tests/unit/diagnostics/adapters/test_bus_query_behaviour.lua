--- tests/unit/diagnostics/adapters/test_bus_query_behaviour.lua

--- ==============================================================================
--- MODULE: Session Bus Query Behaviour (Linux)
--- DESCRIPTION:
--- Holds the exact busctl invocation, its bounds, and the answer each result of
--- the asynchronous runner becomes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

--- Runs body with a scripted shell; returns nothing.
local function with_query(world, body)
	local shell = {
		has_command = function(name, trusted)
			world.asked = { name, trusted }
			return world.present ~= false
		end,
		run_async = function(program, argv, opts, done)
			world.program, world.argv, world.opts, world.done = program, argv, opts, done
			return "handle-1"
		end,
	}
	Doubles.with({ ["core.process.adapters.shell_runner"] = shell }, { "diagnostics.adapters.bus_query" }, function()
		body(require("diagnostics.adapters.bus_query"))
	end)
end

--- One answered request; returns the values the caller received.
local function answer(result)
	local world, got = {}, nil
	with_query(world, function(Query)
		Query.new(500)({ "call" }, function(...) got = { select("#", ...), ... } end)
		world.done(result)
	end)
	return got
end

helpers.describe("session bus query behaviour", function()
	helpers.it("runs busctl --user --json=short with the options ended, bounded in time and size", function()
		local world = {}
		with_query(world, function(Query)
			helpers.assert_eq(Query.MAX_OUTPUT_BYTES, 4194304)
			local handle = Query.new(750)({ "call", "a.b", "-1" }, function() end)
			helpers.assert_eq(handle, "handle-1")
		end)
		helpers.assert_eq(world.asked, { "busctl", true })
		helpers.assert_eq(world.program, "busctl")
		helpers.assert_eq(world.argv, { "--user", "--json=short", "--", "call", "a.b", "-1" })
		helpers.assert_eq(world.opts, { timeout_ms = 750, max_output_bytes = 4194304 })
	end)

	helpers.it("refuses a missing busctl without running or answering", function()
		local world, answered = { present = false }, 0
		with_query(world, function(Query)
			local handle, why = Query.new(10)({ "call" }, function() answered = answered + 1 end)
			helpers.assert_nil(handle)
			helpers.assert_eq(why, "not_found")
		end)
		helpers.assert_nil(world.program)
		helpers.assert_eq(answered, 0)
	end)

	helpers.it("requires a positive numeric bound", function()
		with_query({}, function(Query)
			for _, bad in ipairs({ 0, -1, "5" }) do
				local ok, err = pcall(Query.new, bad)
				helpers.assert_eq(ok, false, tostring(bad))
				helpers.assert_contains(err, "a bus query needs its bound")
			end
			helpers.assert_eq(pcall(Query.new, nil), false)
			helpers.assert_type(Query.new(1), "function")
		end)
	end)

	helpers.it("names a timeout before the exit code, and separates error from exit", function()
		helpers.assert_eq(answer({ timed_out = true, code = 0, stdout = '{"data":[1]}' }), { 2, nil, "timeout" })
		helpers.assert_eq(answer({ stdout = "" }), { 2, nil, "error" })
		helpers.assert_eq(answer({ code = 1, stdout = '{"data":[1]}' }), { 2, nil, "exit" })
	end)

	helpers.it("answers an empty reply for a method that prints nothing", function()
		helpers.assert_eq(answer({ code = 0 }), { 1, { data = {} } })
		helpers.assert_eq(answer({ code = 0, stdout = " \n\t" }), { 1, { data = {} } })
	end)

	helpers.it("decodes busctl's JSON and refuses anything that is not an object or list", function()
		helpers.assert_eq(answer({ code = 0, stdout = '{"type":"s","data":["x"]}' }), { 1, { type = "s", data = { "x" } } })
		helpers.assert_eq(answer({ code = 0, stdout = "{not json" }), { 2, nil, "bad_reply" })
		helpers.assert_eq(answer({ code = 0, stdout = "42" }), { 2, nil, "bad_reply" })
	end)
end)
