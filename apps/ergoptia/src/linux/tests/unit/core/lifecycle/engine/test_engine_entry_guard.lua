--- tests/unit/core/lifecycle/engine/test_engine_entry_guard.lua

--- ==============================================================================
--- MODULE: Entry Guard Contract
--- DESCRIPTION:
--- The entry point runs once more inside xpcall, marked as guarded, over the
--- outer run's globals; a failure comes back with its raw value and a stack
--- captured before the unwind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Guard = require("core.lifecycle.engine.entry_guard")

--- A loader seam returning the given chunk.
local function loader(chunk) return function() return chunk end end

--- Runs a callback and returns the message it raised.
local function refusal(callback)
	local ok, err = pcall(callback)
	helpers.assert_eq(ok, false, "the call must raise")
	return tostring(err)
end

helpers.describe("entry guard (engine-entry-guard)", function()
	helpers.it("recognises only its own marker table", function()
		local received
		Guard.run("/entry.lua", loader(function(first) received = first end))
		helpers.assert_eq(Guard.is_guarded(received), true)
		helpers.assert_eq(Guard.is_guarded(nil), false)
		helpers.assert_eq(Guard.is_guarded(5), false)
		helpers.assert_eq(Guard.is_guarded("guard"), false)
		helpers.assert_eq(Guard.is_guarded({}), false)
		local key = next(received)
		helpers.assert_eq(Guard.is_guarded({ [key] = 1 }), false, "only literal true marks a run")
	end)

	helpers.it("reports a normal return without failure or traceback", function()
		local path_seen
		local booted, failure, traceback = Guard.run("/entry.lua", function(path)
			path_seen = path
			return function() end
		end)
		helpers.assert_eq(path_seen, "/entry.lua")
		helpers.assert_eq(booted, true)
		helpers.assert_nil(failure)
		helpers.assert_nil(traceback)
	end)

	helpers.it("hands back the raised value itself and a traceback of the raise", function()
		local raised = setmetatable({}, { __tostring = function() return "table failure probe" end })
		local booted, failure, traceback = Guard.run("/entry.lua", loader(function() error(raised) end))
		helpers.assert_eq(booted, false)
		helpers.assert_true(rawequal(failure, raised))
		helpers.assert_eq(type(traceback), "string")
		helpers.assert_contains(traceback, "table failure probe")
		helpers.assert_contains(traceback, "stack traceback")
		local first_frame = traceback:match("stack traceback:%s*\n%s*([^\n]+)")
		helpers.assert_true(first_frame ~= nil and not first_frame:find("entry_guard.lua", 1, true),
			"the handler's own frame is skipped: " .. tostring(first_frame))
	end)

	helpers.it("keeps one run's traceback out of the next and of the globals", function()
		Guard.run("/entry.lua", loader(function() error("first run", 0) end))
		helpers.assert_nil(rawget(_G, "traceback"))
		local _, _, traceback = Guard.run("/entry.lua", loader(function() end))
		helpers.assert_nil(traceback)
	end)
end)

helpers.describe("entry guard refusals and environment (engine-entry-guard)", function()
	helpers.it("refuses an entry that is not a non-empty path, before loading", function()
		local loads = 0
		local function load_seam() loads = loads + 1; return function() end end
		for _, entry in ipairs({ "", 5, false }) do
			local err = refusal(function() Guard.run(entry, load_seam) end)
			helpers.assert_eq((err:gsub("^.-:%d+: ", "")), "the entry guard needs the entry point path")
		end
		helpers.assert_eq(loads, 0)
	end)

	helpers.it("refuses an environment that is not a table", function()
		local err = refusal(function() Guard.run("/entry.lua", loader(function() end), "env") end)
		helpers.assert_eq((err:gsub("^.-:%d+: ", "")), "the entry guard environment must be a table")
	end)

	helpers.it("raises the loader's own reason when the entry does not load", function()
		local err = refusal(function()
			Guard.run("/entry.lua", function() return nil, "syntax error probe" end)
		end)
		helpers.assert_contains(err, "syntax error probe")
	end)

	helpers.it("loads a real file by default and keeps the loader's globals", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "w"))
		file:write("local first = ... \n_G.__entry_guard_engine_probe = first\n")
		file:close()
		local booted, failure = Guard.run(path)
		local probe = rawget(_G, "__entry_guard_engine_probe")
		_G.__entry_guard_engine_probe = nil
		os.remove(path)
		helpers.assert_eq(booted, true, tostring(failure))
		helpers.assert_eq(Guard.is_guarded(probe), true)
	end)

	helpers.it("runs the chunk over the given environment", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "w"))
		file:write("__entry_guard_engine_probe = marker\n")
		file:close()
		local environment = { marker = "outer" }
		local booted, failure = Guard.run(path, nil, environment)
		os.remove(path)
		helpers.assert_eq(booted, true, tostring(failure))
		helpers.assert_eq(environment.__entry_guard_engine_probe, "outer")
		helpers.assert_nil(rawget(_G, "__entry_guard_engine_probe"))
	end)
end)
