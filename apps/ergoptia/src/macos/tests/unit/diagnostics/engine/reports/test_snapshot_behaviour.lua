--- tests/unit/diagnostics/engine/reports/test_snapshot_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostic Snapshot Collector Behaviour
--- DESCRIPTION:
--- The exact values the collector builds from its context and probes, the
--- feature counts, the level name, the commit lookup with its single warning
--- and the once-per-state line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Snapshot = require("diagnostics.engine.snapshot")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.reports.snapshot" }

--- Loads a fresh collector with a recording logger.
local function with_collector(body)
	helpers.with_stub_scope(MODULES, function()
		local world = { warnings = {}, infos = {} }
		local logger = helpers.make_logger_stub()
		logger.LEVELS = { TRACE = 1, DEBUG = 2, INFO = 3 }
		logger.current_level = 2
		logger.logs_dir = function() return "/h/u/logs" end
		logger.warn = function(tag, message, ...)
			world.warnings[#world.warnings + 1] = tag .. "|" .. string.format(message, ...)
		end
		logger.info = function(tag, message, ...)
			world.infos[#world.infos + 1] = tag .. "|" .. string.format(message, ...)
		end
		world.logger = logger
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["diagnostics.engine.reports.snapshot"] = nil
		body(require("diagnostics.engine.reports.snapshot"), world)
	end)
end

local SHA = string.rep("ab12", 10)

local function no_git() return { read = function() return nil end, exists = function() return false end } end

local function stamped()
	return { read = function(path) if path == "/shared/build_stamp.txt" then return "commit=" .. SHA end end,
		exists = function(path) return path == "/shared/build_stamp.txt" end }
end

local function system(changes)
	local probes = {
		os_version = "15.5", arch = "arm64", runtime_version = "1.2", elevated = "false",
		keyboard_layout = "French", monitor_count = 2, main_screen_scale = 1.5, home = "/h/u",
	}
	for key, value in pairs(changes or {}) do probes[key] = value end
	local result = {}
	for _, key in ipairs({ "os_version", "arch", "runtime_version", "elevated", "keyboard_layout", "monitor_count",
		"main_screen_scale", "home" }) do
		result[key] = function()
			if probes[key] == "none" then return nil end
			return probes[key]
		end
	end
	return result
end

helpers.describe("snapshot collector: values", function()
	helpers.it("builds every field from the context and the probes", function()
		with_collector(function(M)
			local values = M.collect({ version = "3.0", locale = "fr", config_dir = "/h/u/cfg", boot_ms = 12.6,
				state = { a = true, b = false, c = "x", hotstrings = { d = true, e = true } },
				git_fs = stamped(), shared_root = "/shared", source_dir = "/src" }, system())
			helpers.assert_eq(values, {
				driver = "macos", version = "3.0", commit = SHA:sub(1, 9), os = "macOS", os_version = "15.5",
				arch = "arm64", runtime = "Hammerspoon 1.2", elevated = "false", locale = "fr",
				keyboard_layout = "French", monitors = 2, dpi = "1.5x", display = "quartz", config_dir = "~/cfg",
				logs_dir = "~/logs", log_level = "DEBUG", features_enabled = "3/4", boot_ms = "13",
			})
		end)
	end)

	helpers.it("leaves unknown what the probes and context do not say", function()
		with_collector(function(M, world)
			world.logger.current_level = 99
			local values = M.collect({ git_fs = stamped(), shared_root = "/shared", source_dir = "/src" },
				system({ runtime_version = "none", main_screen_scale = "none" }))
			for _, field in ipairs({ "version", "runtime", "dpi", "config_dir", "log_level", "features_enabled",
				"boot_ms", "locale" }) do
				helpers.assert_nil(values[field], field)
			end
		end)
	end)

	helpers.it("counts an empty state as none of none", function()
		with_collector(function(M)
			local values = M.collect({ state = {}, git_fs = stamped(), shared_root = "/shared" }, system())
			helpers.assert_eq(values.features_enabled, "0/0")
		end)
	end)
end)

helpers.describe("snapshot collector: commit and emission", function()
	helpers.it("answers the build stamp silently", function()
		with_collector(function(M, world)
			local commit, source = M.resolve_commit({ fs = stamped(), shared_root = "/shared", source_dir = "/src" })
			helpers.assert_eq(commit, SHA:sub(1, 9))
			helpers.assert_eq(source, Snapshot.COMMIT_SOURCE_BUILD)
			helpers.assert_eq(world.warnings, {})
		end)
	end)

	helpers.it("warns once when the commit is unknown", function()
		with_collector(function(M, world)
			local commit, source = M.resolve_commit({ fs = no_git(), shared_root = "/shared", source_dir = "/src" })
			helpers.assert_eq(commit, Snapshot.UNKNOWN)
			helpers.assert_eq(source, Snapshot.COMMIT_SOURCE_UNKNOWN)
			helpers.assert_eq(#world.warnings, 1)
			helpers.assert_contains(world.warnings[1], "BuildCommit|Build commit unknown: ")
		end)
	end)

	helpers.it("logs one line per state, again after a reset", function()
		with_collector(function(M, world)
			local ctx = { git_fs = stamped(), shared_root = "/shared" }
			local first = M.emit_once(ctx, system())
			helpers.assert_eq(first, Snapshot.format(M.collect(ctx, system())))
			helpers.assert_nil(M.emit_once(ctx, system()))
			helpers.assert_eq(world.infos, { Snapshot.MODULE .. "|" .. first })
			M._reset_for_test()
			helpers.assert_eq(M.emit_once(ctx, system()), first)
			helpers.assert_eq(#world.infos, 2)
		end)
	end)
end)
