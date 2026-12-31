--- tests/unit/core/lifecycle/daemon/test_daemon_prelude.lua

--- ==============================================================================
--- MODULE: Before The Daemon's Main Loop Exists
--- DESCRIPTION:
--- The refusals the entry makes while it loads: a broken lock, a log that cannot
--- be kept private, an unmoved configuration folder, a module that will not load,
--- and what the usage text tells.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Ports = require("tests.support.core.daemon_ports")

local function written(world, name)
	local out = {}
	for _, call in ipairs(world.called(name)) do
		for _, part in ipairs(call) do out[#out + 1] = tostring(part) end
	end
	return table.concat(out, "\n")
end

helpers.describe("the usage text", function()
	helpers.it("lists every option and the default folder", function()
		World.run({ args = { "--help" } }, function(world)
			local text = written(world, "print")
			for _, option in ipairs({ "--config <path>", "--device <path>", "--pointer <path>", "--layout <name>",
				"--tray", "--no-grab", "--dry-run", "--verbose", "--help", "OPTIONS", "Default: auto-detected.",
				"XKBLAYOUT", "qwerty | azerty", "grab" }) do
				helpers.assert_true(text:find(option, 1, true) ~= nil, option)
			end
			local dirs = require("core.fs._generated.app_dirs")
			helpers.assert_true(text:find("~/" .. dirs.linux.config_fallback .. "/" .. dirs.linux.folder_name .. "/"
				.. dirs.config.hotstrings_dir .. "/", 1, true) ~= nil, "the default catalogue folder")
			for _, call in ipairs(world.called("print")) do helpers.assert_true(call[1] ~= nil) end
			helpers.assert_eq(world.count("print"), 17)
		end)
	end)
end)

local function broken(installed, body)
	World.run({ prepare = function(world)
		local sink = package.loaded["core.logger.engine.sink"]
		sink.is_installed = function() return installed end
		package.loaded["hotstrings.engine.injector"] = nil
		package.preload["hotstrings.engine.injector"] = function() error("half updated tree") end
		package.loaded["diagnostics.engine.reports.crash_reporter"].dump = function(...) Ports.note(world, "dump", ...) end
		package.loaded["core.logger.engine.shim"].flush_repeats = function(all) Ports.note(world, "flush", all) end
	end }, function(world)
		package.preload["hotstrings.engine.injector"] = nil
		body(world)
	end)
end

helpers.describe("refusals while loading", function()
	helpers.it("says why the launcher's lock is refused", function()
		World.run({ lock_protects = false }, function(world)
			helpers.assert_eq(written(world, "stderr"), "[session_lock] lock marker refused\n")
		end)
		World.run({ lock_acquires = false }, function(world)
			helpers.assert_eq(written(world, "stderr"), "[session_lock] held elsewhere\n")
		end)
	end)

	for _, case in ipairs({
		{ "the sink refuses", function() return false, "logger_sink: no private user, home" end,
			" (no private user, home)" },
		{ "the sink raises", function() error("logger_sink: cannot redact", 0) end, " (cannot redact)" },
		{ "another error", function() error("/home/me/secret broke", 0) end, "" } }) do
		helpers.it("never starts with a log it cannot keep private: " .. case[1], function()
			World.run({ prepare = function()
				package.loaded["core.logger.engine.sink"] = { install = case[2], is_installed = function() return false end }
			end }, function(world)
				helpers.assert_eq(world.exit, 1)
				-- The controlled exit unwinds where the real one ends the process, so
				-- only the refusal's own line, the first, is read.
				helpers.assert_eq(written(world, "stderr"):match("^[^\n]*\n"),
					"[logger_sink] Privacy initialization refused" .. case[3] .. "; daemon not started.\n")
				helpers.assert_eq(world.called("bootstrap")[1], { "privacy_admission_refused" })
				helpers.assert_eq(world.count("hook.start"), 0)
				helpers.assert_eq(world.count("settings.apply"), 0)
			end)
		end)
	end

	helpers.it("never starts on empty folders when the old ones could not move", function()
		World.run({ prepare = function(world)
			package.loaded["settings.engine.migration.legacy_folder_migration"] = {
				run = function() return { failures = { "config" } } end,
				log = function(_, report) world.logged_report = report end,
				stop_on_failure = function(report) world.stopped_for = report.failures[1] end }
		end }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_eq(world.stopped_for, "config")
			helpers.assert_eq(world.logged_report.failures, { "config" })
			helpers.assert_eq(world.count("hook.start"), 0)
		end)
	end)

	helpers.it("reports a module that will not load like a crash", function()
		broken(true, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "Daemon boot failed before its main loop: "))
			helpers.assert_true(world.logged("error", "half updated tree"))
			local dump = world.called("dump")[1]
			helpers.assert_eq(dump[1], "ergopti_hotstrings")
			helpers.assert_true(dump[2]:find("half updated tree", 1, true) ~= nil)
			helpers.assert_true(dump[3].stack_trace:find("traceback", 1, true) ~= nil)
			helpers.assert_eq(world.called("flush")[1], { true })
			helpers.assert_eq(written(world, "stderr"), "")
		end)
	end)
end)

helpers.describe("refusals while loading (2)", function()
	helpers.it("leaves a code and stderr when no log can take it", function()
		broken(false, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_eq(world.count("dump"), 0)
			helpers.assert_true(written(world, "stderr"):find("Daemon boot failed: ", 1, true) ~= nil)
			helpers.assert_true(written(world, "stderr"):find("half updated tree", 1, true) ~= nil)
			helpers.assert_eq(world.called("bootstrap")[1], { "boot_failed" })
		end)
	end)

	helpers.it("ends on an unhandled error after its withheld lines, even when flushing fails", function()
		World.run({ prepare = function()
			package.loaded["core.logger.engine.shim"].flush_repeats = function() error("log gone") end
			package.loaded["platform.input.keyboard_hook"].start = function() error("native gone") end
		end }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(written(world, "stderr"):find("terminal log flush failed: ", 1, true) ~= nil)
			helpers.assert_true(world.logged("error", "Daemon terminated by an unhandled error: "))
			helpers.assert_eq(world.hook_running ~= true, true)
			helpers.assert_eq(world.count("output.close"), 1, "what was acquired is handed back")
		end)
	end)
end)
