--- tests/unit/core/lifecycle/engine/test_boot_guard_report.lua

--- ==============================================================================
--- MODULE: Boot Guard Report Fallbacks
--- DESCRIPTION:
--- Pins what a failed boot reports when the modules that enrich the report are
--- themselves missing or broken, and the exact error Hammerspoon shows when no
--- launcher heard it.
---
--- FEATURES & RATIONALE:
--- 1. The guard runs when the tree may be half updated: every module it asks may
---    be absent, of the wrong shape, or raise.
--- 2. The re-raised error is the only trace of the failure in a plain Hammerspoon
---    run, so it carries the entry point's stack and nothing of the guard's own.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.boot_guard"
local FATAL = "diagnostics.adapters.boot_fatal"
local PROFILER = "core.logger.engine.boot_profiler"
local I18N = "core.i18n.engine.i18n"
local ENTRY = "/app/macos/init.lua"

--- Runs a case over a fresh guard and the modules a report may ask.
--- @param modules table Values cached under FATAL, PROFILER and I18N.
--- @param callback function Receives the guard.
local function with_guard(modules, callback)
	helpers.with_fresh_modules({ MODULE, FATAL, PROFILER, I18N }, function()
		local guard = require(MODULE)
		package.loaded[PROFILER], package.loaded[I18N] = nil, nil
		for name, value in pairs(modules) do package.loaded[name] = value end
		callback(guard)
	end)
end

--- Builds a fatal reporter that records its arguments and answers `answer`.
local function reporter(answer)
	local calls = {}
	return { report = function(...)
		calls[#calls + 1] = table.pack(...)
		if answer == "raise" then error("no disk") end
		return answer
	end }, calls
end

helpers.describe("boot guard: the fatal report", function()
	for _, case in ipairs({
		{ "no profiler", nil, "init" },
		{ "a profiler of another shape", true, "init" },
		{ "a profiler without a stage reader", { current_stage = "Loading" }, "init" },
		{ "a stage reader that raises", { current_stage = function() error("profiler broken") end }, "init" },
		{ "an empty stage", { current_stage = function() return "" end }, "init" },
		{ "a stage of another type", { current_stage = function() return 3 end }, "init" },
		{ "a running stage", { current_stage = function() return "Loading" end }, "Loading" },
	}) do
		helpers.it("names the stage with " .. case[1], function()
			local fatal, calls = reporter(true)
			with_guard({ [FATAL] = fatal, [PROFILER] = case[2] }, function(guard)
				helpers.assert_eq(guard.report("failure", "failure\nstack"), true)
				helpers.assert_eq(calls, { { n = 3, case[3], "failure\nstack", nil } })
			end)
		end)
	end

	for _, case in ipairs({
		{ "translations of another shape", true, nil },
		{ "translations without a reader", { get = "text" }, nil },
		{ "a reader that raises", { get = function() error("locale broken") end }, nil },
		{ "a reader without the text", { get = function() return nil end }, nil },
		{ "a reader answering another type", { get = function() return 12 end }, nil },
		{ "a translated text", { get = function(key) return "<" .. key .. ">" end }, "<dialog.fatal_error.cannot_start>" },
	}) do
		helpers.it("words the alert with " .. case[1], function()
			local fatal, calls = reporter(true)
			with_guard({ [FATAL] = fatal, [I18N] = case[2] }, function(guard)
				guard.report("failure")
				helpers.assert_eq(calls, { { n = 3, "init", "failure", case[3] } },
					"without a stack the raised error is the detail")
			end)
		end)
	end

	for _, case in ipairs({ { true, true }, { false, false }, { nil, false }, { "yes", false }, { "raise", false } }) do
		helpers.it("counts the launcher as told for a reporter answering " .. tostring(case[1]) .. ": " .. tostring(case[2]), function()
			local fatal, calls = reporter(case[1])
			with_guard({ [FATAL] = fatal }, function(guard)
				helpers.assert_eq(guard.report("failure"), case[2])
				helpers.assert_eq(#calls, 1)
			end)
		end)
	end

	helpers.it("tells no launcher when the reporter does not load or has another shape", function()
		with_guard({ [FATAL] = true }, function(guard)
			helpers.assert_eq(guard.report("failure"), false)
		end)
		local previous = package.preload[FATAL]
		package.preload[FATAL] = function() error("half-updated reporter") end
		local ok, err = pcall(with_guard, {}, function(guard) helpers.assert_eq(guard.report("failure"), false) end)
		package.preload[FATAL] = previous
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("boot guard: the guarded run", function()
	--- An entry point that fails with `failure`.
	local function failing(failure)
		return function() return function() error(failure, 0) end end
	end

	helpers.it("raises the entry point's own stack, with nothing added", function()
		with_guard({}, function(guard)
			local given
			local ok, err = pcall(guard.run, ENTRY, { loadfile = failing("module not found"), report = function(_, traceback)
				given = traceback
				return false
			end })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(given, "stack traceback")
			helpers.assert_eq(err, given)
		end)
	end)

	for name, report in pairs({
		raising = function() error("reporter broken") end,
		vague = function() return "sent" end,
	}) do
		helpers.it("raises again and never exits after a " .. name .. " reporter", function()
			with_guard({}, function(guard)
				local exits = 0
				local ok, err = pcall(guard.run, ENTRY, { loadfile = failing("module not found"),
					report = report, exit = function() exits = exits + 1 end })
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "module not found")
				helpers.assert_eq(exits, 0)
			end)
		end)
	end

	helpers.it("reports through its own reporter by default, and has not booted once the exit returns", function()
		local fatal, calls = reporter(true)
		with_guard({ [FATAL] = fatal }, function(guard)
			local code
			helpers.assert_eq(guard.run(ENTRY, { loadfile = failing("module not found"),
				exit = function(value) code = value end }), false)
			helpers.assert_eq(code, 1)
			helpers.assert_eq(#calls, 1)
			helpers.assert_contains(calls[1][2], "module not found")
		end)
	end)

	helpers.it("raises the compile error of an entry point that does not load", function()
		with_guard({}, function(guard)
			local ok, err = pcall(guard.run, ENTRY, { loadfile = function() return nil, "init.lua:9: '=' expected" end })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err:sub(-#"init.lua:9: '=' expected"), "init.lua:9: '=' expected")
			helpers.assert_nil(err:find("boot_guard.lua", 1, true), "the guard adds no position of its own")
		end)
	end)
end)

helpers.describe("boot guard: its own arguments", function()
	helpers.it("needs no seams", function()
		with_guard({}, function(guard)
			for _, seams in ipairs({ false, "seams" }) do
				local ok, err = pcall(guard.run, helpers.driver_root() .. "no_such_entry.lua", seams or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "no_such_entry.lua", "the real loader names the missing file")
			end
		end)
	end)

	for name, entry in pairs({ none = false, empty = "", number = 5 }) do
		helpers.it("refuses the entry path '" .. name .. "' itself", function()
			with_guard({}, function(guard)
				local ok, err = pcall(guard.run, entry or nil, { loadfile = function() error("not reached") end })
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "the boot guard needs the entry point path")
			end)
		end)
	end

	helpers.it("refuses to load from outside a driver tree", function()
		-- The guard finds the shared entry guard from its own path: a copy placed
		-- elsewhere would load a guard of another tree, or none.
		local chunk = assert(load(assert(helpers.read_module_source(MODULE)), "@/elsewhere/boot_guard.lua"))
		local ok, err = pcall(chunk)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the boot guard is outside its driver tree")
	end)
end)

return true
