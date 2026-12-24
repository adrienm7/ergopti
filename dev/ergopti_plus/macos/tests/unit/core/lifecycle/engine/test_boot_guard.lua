--- tests/unit/core/lifecycle/engine/test_boot_guard.lua

--- ==============================================================================
--- MODULE: Boot Guard Tests
--- DESCRIPTION:
--- init.lua ran its top part unguarded: an error there after hs.reload(), such as
--- a module that will not load from a half-updated tree, reached Hammerspoon's
--- console only and left the driver dead with no launcher alert. These tests pin
--- that the guard reports such a failure through the fatal reporter and exits,
--- raises it again when no launcher heard it, and that init.lua enters the guard
--- before anything else.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.lifecycle.engine.boot_guard"] = nil
local BootGuard = require("core.lifecycle.engine.boot_guard")

--- Builds a failing or succeeding entry chunk and records what it received.
--- @param fail boolean Whether the chunk raises.
--- @return table seams { loadfile, received }
local function entry(fail)
	local seams = { received = nil }
	seams.loadfile = function(path)
		helpers.assert_eq(path, "/app/macos/init.lua")
		return function(first)
			seams.received = first
			if fail then error("half-updated tree probe", 0) end
		end
	end
	return seams
end

helpers.describe("boot guard", function()
	helpers.it("runs the entry point once more, marked as guarded", function()
		local seams = entry(false)
		local booted = BootGuard.run("/app/macos/init.lua", { loadfile = seams.loadfile,
			report = function() error("a healthy boot reports nothing") end,
			exit = function() error("a healthy boot never exits") end })
		helpers.assert_eq(booted, true)
		helpers.assert_true(BootGuard.is_guarded(seams.received), "the inner run must know it is guarded")
		helpers.assert_true(not BootGuard.is_guarded(nil), "Hammerspoon's own run is not guarded")
	end)

	helpers.it("shares its guarded marker with the Linux daemon", function()
		-- The Linux entry point runs itself through the same shared module: a
		-- marker spelled per driver could drift and re-run the boot forever.
		local EntryGuard = require("core.lifecycle.engine.entry_guard")
		local received = nil
		local booted = EntryGuard.run("/app/linux/ergopti_hotstrings.lua", function()
			return function(first) received = first end
		end)
		helpers.assert_eq(booted, true)
		helpers.assert_true(BootGuard.is_guarded(received), "the shared marker must be the one macOS checks")
	end)

	helpers.it("runs the guarded entry point over the globals of the outer run", function()
		-- A harness that runs the Linux daemon over a controlled require saw the
		-- guarded re-run load the real modules: loadfile gave it the real globals.
		local EntryGuard = require("core.lifecycle.engine.entry_guard")
		local path = os.tmpname()
		local file = assert(io.open(path, "w"))
		file:write("entry_guard_probe = entry_guard_marker\n")
		file:close()
		local environment = setmetatable({ entry_guard_marker = "outer globals" }, { __index = _G })
		local booted, failure = EntryGuard.run(path, nil, environment)
		os.remove(path)
		helpers.assert_eq(booted, true, tostring(failure))
		helpers.assert_eq(environment.entry_guard_probe, "outer globals")
		helpers.assert_eq(rawget(_G, "entry_guard_probe"), nil, "the guarded run must not write the real globals")
	end)

	helpers.it("reports a top-level boot failure to the launcher and exits 1", function()
		local seams, reported, exited = entry(true), nil, nil
		BootGuard.run("/app/macos/init.lua", { loadfile = seams.loadfile,
			report = function(failure, traceback)
				reported = { failure = failure, traceback = traceback }
				return true
			end,
			exit = function(code) exited = code end })
		helpers.assert_eq(exited, 1, "a failed boot the launcher heard must end the process")
		helpers.assert_eq(reported.failure, "half-updated tree probe")
		helpers.assert_contains(reported.traceback, "half-updated tree probe")
		helpers.assert_contains(reported.traceback, "stack traceback", "the stack is captured before the unwind")
	end)

	helpers.it("raises the failure again when no launcher received it", function()
		local seams = entry(true)
		local ok, err = pcall(BootGuard.run, "/app/macos/init.lua", { loadfile = seams.loadfile,
			report = function() return false end,
			exit = function() error("an unheard failure must not exit silently") end })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "half-updated tree probe")
	end)

	helpers.it("names the running boot stage and the stack in the fatal report", function()
		local previous = {}
		for _, name in ipairs({ "diagnostics.adapters.boot_fatal", "core.logger.engine.boot_profiler",
			"core.i18n.engine.i18n" }) do previous[name] = package.loaded[name] or false end
		local call = nil
		package.loaded["diagnostics.adapters.boot_fatal"] = { report = function(stage, detail, message)
			call = { stage = stage, detail = detail, message = message }
			return true
		end }
		package.loaded["core.logger.engine.boot_profiler"] = { current_stage = function() return "Core module requires" end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "text:" .. key end }
		local ok, notified = pcall(BootGuard.report, "probe", "probe\nstack traceback: here")
		for name, value in pairs(previous) do package.loaded[name] = value or nil end
		helpers.assert_eq(ok, true, tostring(notified))
		helpers.assert_eq(notified, true)
		helpers.assert_eq(call.stage, "Core module requires")
		helpers.assert_contains(call.detail, "stack traceback")
		helpers.assert_eq(call.message, "text:dialog.fatal_error.cannot_start")
	end)

	helpers.it("pauses the collector for the boot, and starts it again however the boot ends (hs-perf-boot-collector)", function()
		local during = nil
		--- @param finish function|nil What the entry point does last.
		local function boot(finish, load)
			during = nil
			return pcall(BootGuard.run, "/app/macos/init.lua", {
				loadfile = load or function()
					return function()
						during = collectgarbage("isrunning")
						if finish then finish() end
					end
				end,
				report = function() return false end,
			})
		end
		local was_running = collectgarbage("isrunning")
		collectgarbage("restart")
		local ok, err = pcall(function()
			helpers.assert_eq(boot(), true)
			helpers.assert_eq(during, false, "a boot must not pay for collections")
			helpers.assert_eq(collectgarbage("isrunning"), true, "a finished boot must collect again")
			helpers.assert_eq(boot(function() error("probe", 0) end), false)
			helpers.assert_eq(collectgarbage("isrunning"), true, "a failed boot must collect again")
			local loaded, message = boot(nil, function() return nil, "init.lua does not compile" end)
			helpers.assert_eq(loaded, false)
			helpers.assert_contains(tostring(message), "does not compile")
			helpers.assert_eq(collectgarbage("isrunning"), true, "an entry point that does not load must too")
			collectgarbage("stop")
			boot()
			helpers.assert_eq(collectgarbage("isrunning"), false, "a host that had stopped it keeps its choice")
		end)
		collectgarbage(was_running and "restart" or "stop")
		if not ok then error(err, 0) end
	end)

	helpers.it("is entered by init.lua before its first module load", function()
		local source = assert(helpers.read_driver_unit("BootGuard.run(entry)"))
		local guard = source:find("BootGuard.run(entry)", 1, true)
		local first_require = source:find("require(", 1, true)
		helpers.assert_not_nil(guard, "init.lua must run itself under the boot guard")
		helpers.assert_true(guard < first_require, "the guard must precede every module load")
	end)
end)
