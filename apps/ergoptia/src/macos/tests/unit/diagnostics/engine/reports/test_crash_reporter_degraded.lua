--- tests/unit/diagnostics/engine/reports/test_crash_reporter_degraded.lua

--- ==============================================================================
--- MODULE: Crash Reporter On A Degraded Driver
--- DESCRIPTION:
--- A crash report is built and saved while parts of the driver are missing or
--- answering nonsense: each gap leaves its field empty or names itself in the
--- log, and the report still reaches the disk when it can.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local MODULES = {
	MODULE,
	"core.logger.engine.logger",
	"updater.engine",
	"diagnostics.engine.reports.snapshot",
	"diagnostics.ui.healthcheck",
	"settings.engine.paths",
	"core.fs.engine.dir",
	"core.fs.adapters.file_system",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
}

local NAMES = {}
for index = 1, 22 do NAMES[index] = string.format("2026-01-%02dT00-00-00Z.json", index) end

--- A file system that saves every report and records what it deletes.
local function disk(world)
	return {
		create_if_absent = function() return true, "created" end,
		remove_exact = function(path)
			world.removed[#world.removed + 1] = path
			return true
		end,
	}
end

--- Runs body(reporter, world) over a driver changed by options:
--- modules (package.loaded doubles), snapshot (the ring buffer), names (the
--- crash folder), dir (its path) and hs.
local function degraded(options, body)
	local previous_hs = rawget(_G, "hs")
	local world = { errors = {}, warnings = {}, tags = {}, removed = {}, notes = {}, made = {} }
	local ok, err = pcall(helpers.with_stub_scope, MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.ring_buffer_snapshot = options.snapshot or function() return { "line" } end
		logger.redact_message = options.redact or function(text) return text end
		logger.crash_reports_dir = function() return options.dir or "/logs/crash/" end
		logger.error = function(tag, message, ...)
			world.tags[#world.tags + 1] = tag
			world.errors[#world.errors + 1] = string.format(message, ...)
		end
		logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["updater.engine"] = { current_version = function() return "9.1" end }
		package.loaded["diagnostics.engine.reports.snapshot"] = { resolve_commit = function() return "abc", "git" end }
		package.loaded["settings.engine.paths"] = {
			is_initialized = function() return true end, get_config_dir = function() return "/cfg" end }
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return options.names or {}, true end }
		package.loaded["core.fs.adapters.file_system"] = disk(world)
		package.loaded["core.ui.engine.notifications"] = { notify = function(...)
			world.notes[#world.notes + 1] = { ... }
		end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		for name, double in pairs(options.modules or {}) do package.loaded[name] = double end
		_G.hs = options.hs or { fs = {
			attributes = function() return nil end,
			mkdir = function(path) world.made[#world.made + 1] = path end } }
		package.loaded[MODULE] = nil
		body(require(MODULE), world)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

helpers.describe("crash reporter: missing facts", function()
	helpers.it("leaves every field empty that nothing answered", function()
		degraded({ snapshot = function() error("no buffer", 0) end, hs = {} }, function(reporter)
			local record = reporter.report("one line")
			helpers.assert_eq(record.stack_trace, "")
			helpers.assert_eq(record.adapters_ok, "")
			helpers.assert_eq(record.adapters_failed, "")
			helpers.assert_eq(record.log_tail, "")
			helpers.assert_eq(record.script_dir, "")
		end)
	end)

	helpers.it("answers unknown for an updater that is no table", function()
		degraded({ modules = { ["updater.engine"] = true } }, function(reporter, world)
			helpers.assert_eq(reporter.report("e").version, "unknown")
			helpers.assert_eq(world.warnings, { "Crash report version unavailable: true." })
		end)
	end)

	helpers.it("asks nothing of a healthcheck that cannot run", function()
		degraded({ modules = { ["diagnostics.ui.healthcheck"] = {} } }, function(reporter, world)
			local record = reporter.report("e", { system_probes = true })
			helpers.assert_eq(record.os_version, "unknown")
			helpers.assert_eq(world.errors, {})
		end)
	end)
end)

helpers.describe("crash reporter: a save that cannot go through", function()
	helpers.it("names the refusing redactor under its own tag and tells the user", function()
		degraded({ redact = function() return nil end }, function(reporter, world)
			reporter.prompt_user(reporter.report("e"))
			helpers.assert_eq(world.tags, { "crash_reporter" })
			helpers.assert_contains(world.errors[1], "privacy redactor is unavailable")
			helpers.assert_eq(world.notes, { { "crash.report.save_failed", "", "error" } })
		end)
	end)

	local creations = {
		["raises"] = { function() error("disk gone", 0) end, "atomic report creation raised: disk gone" },
		["answers created without creating"] = { function() return false, "created" end, "status=created" },
		["creates without saying so"] = { function() return true, "partial" end, "status=partial" },
	}
	for name, case in pairs(creations) do
		helpers.it("saves nothing when the file system " .. name, function()
			degraded({ modules = { ["core.fs.adapters.file_system"] = { create_if_absent = case[1] } } },
				function(reporter, world)
					helpers.assert_nil(reporter.save(reporter.report("e")))
					helpers.assert_contains(world.errors[1], case[2])
				end)
		end)
	end

	helpers.it("says the atomic create is missing from an adapter without it", function()
		degraded({ modules = { ["core.fs.adapters.file_system"] = { exists = function() end } } },
			function(reporter, world)
				helpers.assert_nil(reporter.save(reporter.report("e")))
				helpers.assert_contains(world.errors[1], "atomic create-if-absent persistence is unavailable")
			end)
	end)

	helpers.it("saves and stays quiet on a driver that cannot notify", function()
		degraded({ modules = { ["core.ui.engine.notifications"] = true } }, function(reporter, world)
			reporter.prompt_user(reporter.report("e"))
			helpers.assert_eq(world.errors, {})
		end)
	end)
end)

helpers.describe("crash reporter: retention", function()
	helpers.it("deletes the oldest reports beyond the cap without a warning", function()
		degraded({ names = NAMES }, function(reporter, world)
			reporter.save(reporter.report("e"))
			helpers.assert_eq(world.removed, { "/logs/crash/" .. NAMES[1], "/logs/crash/" .. NAMES[2] })
			helpers.assert_eq(world.warnings, {})
		end)
	end)

	local function unable(names, expected)
		local adapter = { create_if_absent = function() return true, "created" end }
		degraded({ names = names, modules = { ["core.fs.adapters.file_system"] = adapter } },
			function(reporter, world)
				helpers.assert_not_nil(reporter.save(reporter.report("e")))
				helpers.assert_eq(world.errors, expected)
			end)
	end

	helpers.it("says it cannot delete when the adapter cannot", function()
		unable(NAMES, { "Crash report retention cannot delete: the file system adapter is unavailable." })
	end)

	helpers.it("says nothing when there is nothing to delete", function()
		unable({}, {})
	end)
end)

helpers.describe("crash reporter: the crash folder", function()
	helpers.it("creates a relative folder under its own first component", function()
		degraded({ dir = "logs/crash/" }, function(reporter, world)
			reporter.save(reporter.report("e"))
			helpers.assert_eq(world.made, { "logs/", "logs/crash/" })
		end)
	end)
end)
