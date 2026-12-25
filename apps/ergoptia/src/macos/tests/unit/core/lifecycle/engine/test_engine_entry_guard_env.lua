--- tests/unit/core/lifecycle/engine/test_engine_entry_guard_env.lua

--- ==============================================================================
--- MODULE: Entry Guard Environment On Lua 5.4
--- DESCRIPTION:
--- Without setfenv the guard rebinds the chunk's _ENV upvalue; a chunk that
--- has none is refused instead of silently running over the real globals.
--- ==============================================================================

local helpers = require("tests.helpers")
local Guard = require("core.lifecycle.engine.entry_guard")

helpers.describe("entry guard on 5.4 (engine-entry-guard-env)", function()
	helpers.it("rebinds a main chunk's _ENV to the outer globals", function()
		local environment = { marker = "outer" }
		local chunk = assert(load("probe = marker"))
		local booted, failure = Guard.run("/entry.lua", function() return chunk end, environment)
		helpers.assert_eq(booted, true, tostring(failure))
		helpers.assert_eq(environment.probe, "outer")
	end)

	helpers.it("refuses a chunk without an _ENV upvalue", function()
		local captured = 1
		local ran = false
		local chunk = function() captured = captured + 1; ran = true end
		local ok, err = pcall(Guard.run, "/entry.lua", function() return chunk end, {})
		helpers.assert_eq(ok, false)
		helpers.assert_eq((tostring(err):gsub("^.-:%d+: ", "")), "the entry chunk has no _ENV upvalue")
		helpers.assert_eq(captured, 1)
	end)
end)
