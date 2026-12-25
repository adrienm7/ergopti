--- tests/unit/diagnostics/ui/healthcheck/test_report_mutants.lua

--- ==============================================================================
--- MODULE: Diagnostics Export Refusal Texts (Linux)
--- DESCRIPTION:
--- The folder creation command, the reason of each refused save, a name without
--- an extension, the quiet success paths and the redaction a report needs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")

local REPORT = "diagnostics.ui.healthcheck.report"
local TAG = "diagnostics.engine.healthcheck.report"
local DIR = "/logs/diagnostics"

local function documents()
	return require("diagnostics.engine.healthcheck.snapshot").load_config(function(path)
		return helpers.driver_root() .. "/../_shared/" .. path
	end)
end

local function snapshot()
	return { schema_version = 2, driver = "linux", generated_at = "2026-09-24T10:00:00Z", probes = {},
		sections = { paths = { diagnostics_dir = DIR } } }
end

--- Runs body(Report, world) over recording adapters.
local function with_report(body)
	local logger, lines = Tagged.new()
	local world = { lines = lines, commands = {}, paths = {}, notices = 0, mkdir = true,
		write = function() return true end }
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.process.adapters.shell_runner"] = {
			quote = function(value) return "<" .. value .. ">" end,
			run = function(command) world.commands[#world.commands + 1] = command; return world.mkdir end,
		},
		["core.fs.adapters.file_system"] = { write_new = function(path)
			world.paths[#world.paths + 1] = path
			return world.write(#world.paths)
		end },
		["core.fs.engine.native_directory"] = { target_kind = function() return "directory" end },
		["apps.adapters.desktop_opener"] = { open = function(_, done)
			done({ ok = true, code = 0 })
			return { cancel = function() end }
		end },
		["platform.focus.application_notifier"] = { send = function() world.notices = world.notices + 1 end },
		["clipboard.adapters.clipboard"] = { write = function() world.copied = true; return true end },
		["diagnostics.ui.healthcheck.bridge"] = { config = documents, build_snapshot = snapshot },
		["core.ui.ui.webview_manager"] = { get_daemon_state = function() return {} end },
	}, { REPORT }, function() body(require(REPORT), world) end)
end

--- Performs one action with the production effects.
local function perform(Report, action, paths, docs)
	local result
	Report.perform(action, paths, docs or documents(), {}, nil, snapshot(),
		{ current = function() return true end, complete = function(value) result = value end })
	return result
end

--- A save action of the approved document of `docs`.
local function save(docs)
	local document = require("diagnostics.engine.healthcheck.share").document(snapshot(), docs.schema,
		require("core.i18n.engine.i18n").get(docs.schema.share_policy.notice_key))
	return { action = "save", text = document.text, fields = document.fields }, document.name
end

--- The first line of `level`, nil when none was logged.
local function logged(world, level)
	for _, line in ipairs(world.lines) do
		if line:sub(1, #level + 1) == level .. "|" then return line end
	end
	return nil
end

helpers.describe("diagnostics export folders", function()
	helpers.it("creates a missing folder with mkdir -p, then opens it", function()
		with_report(function(Report, world)
			local result = perform(Report, { action = "open_path", id = "logs_dir" }, { logs_dir = "/logs" })
			helpers.assert_eq(result.ok, true)
			local mkdir = require("core.process.engine.system_commands").path("mkdir")
			helpers.assert_eq(world.commands, { mkdir .. " -p </logs>" })
		end)
	end)

	helpers.it("saves and reveals without a warning, under the page's log tag", function()
		with_report(function(Report, world)
			local docs = documents()
			helpers.assert_eq(perform(Report, save(docs), { diagnostics_dir = DIR }, docs).ok, true)
			helpers.assert_nil(logged(world, "warn"))
			helpers.assert_eq(logged(world, "success"), "success|" .. TAG .. "|Diagnostics action 'save' done.")
		end)
	end)

	helpers.it("numbers a name that has no extension at its end", function()
		with_report(function(Report, world)
			local docs = documents()
			docs.schema.report.name_suffix = ""
			local action, name = save(docs)
			world.write = function(try) if try == 1 then return false, "EEXIST" end return true end
			helpers.assert_eq(perform(Report, action, { diagnostics_dir = DIR }, docs).path, DIR .. "/" .. name .. "-1")
			helpers.assert_eq(world.paths[1], DIR .. "/" .. name)
		end)
	end)

	for _, case in ipairs({
		{ "a folder that cannot be created", function(w) w.mkdir = false end,
			function() return "cannot create " .. DIR end },
		{ "a refused write", function(w) w.write = function() return false, 28 end end,
			function(w) return "cannot complete writing " .. w.paths[1] end },
		{ "every name taken", function(w) w.write = function() return false, 17 end end,
			function() return "no unused diagnostic report name" end },
	}) do
		helpers.it("says why " .. case[1] .. " saved nothing", function()
			with_report(function(Report, world)
				case[2](world)
				local docs = documents()
				helpers.assert_eq(perform(Report, save(docs), { diagnostics_dir = DIR }, docs).ok, false)
				helpers.assert_contains(logged(world, "error"), "the report could not be saved: " .. case[3](world))
			end)
		end)
	end
end)

helpers.describe("diagnostics export identity", function()
	helpers.it("delivers the file notice by default without a warning", function()
		with_report(function(Report, world)
			local delivered = Report.deliver_without_window(nil, { save = function() return "/r/x.html" end })
			helpers.assert_eq(delivered, true)
			helpers.assert_eq(world.notices, 1)
			helpers.assert_nil(logged(world, "warn"))
		end)
	end)

	helpers.it("reports no bug when the machine cannot be redacted", function()
		with_report(function(Report, world)
			local request = Report.report_bug({ identity = function() return { home = "" } end })
			helpers.assert_nil(request)
			helpers.assert_nil(world.copied)
			helpers.assert_contains(logged(world, "error"), "the home folder is unknown")
		end)
	end)
end)
