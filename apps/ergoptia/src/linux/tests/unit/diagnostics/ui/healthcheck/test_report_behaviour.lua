--- tests/unit/diagnostics/ui/healthcheck/test_report_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Exports Production Effects (Linux)
--- DESCRIPTION:
--- The production side effects of the diagnostics exports, driven through the
--- public actions over recorded adapters: the exact clipboard, shell, file,
--- opener and notifier calls, and their refusals. Then the arguments of each
--- menu report's snapshot and the windowless delivery's words.
--- ==============================================================================

local helpers = require("tests.helpers")

local REPORT = "diagnostics.ui.healthcheck.report"
local DIR = "/logs/diagnostics"

--- The shipped diagnostics documents.
--- @return table
local function documents()
	return require("diagnostics.engine.healthcheck.snapshot").load_config(function(path)
		return helpers.driver_root() .. "/../common/" .. path
	end)
end

--- A minimal snapshot.
--- @return table
local function snapshot()
	return { schema_version = 2, driver = "linux", generated_at = "2026-09-24T10:00:00Z", probes = {},
		sections = { versions = { ergopti_version = "2.4.0" }, system = { os = "Fedora Linux 41" },
			paths = { diagnostics_dir = DIR } } }
end

--- The approved document of that snapshot.
--- @return table
local function approved()
	local config = documents()
	return require("diagnostics.engine.healthcheck.share").document(snapshot(), config.schema,
		require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key))
end

--- Runs body(Report, w) with every host adapter replaced by a recorder.
--- @param body function
local function with_report(body)
	local w = { calls = {}, warnings = {}, snapshots = {}, write = function() return true end, mkdir = true,
		kind = "file", clip = true }
	local function record(...) w.calls[#w.calls + 1] = { ... } end
	local stubs = {
		["clipboard.adapters.clipboard"] = { write = function(text) record("copy", text); return w.clip end },
		["core.process.adapters.shell_runner"] = {
			quote = function(value) return "<" .. value .. ">" end,
			run = function(command) record("run", command); return w.mkdir end,
		},
		["core.fs.adapters.file_system"] = { write_new = function(path, text) record("write", path); w.text = text; return w.write(path) end },
		["core.fs.engine.native_directory"] = { target_kind = function(path)
			record("kind", path)
			if w.kind == "raise" then error("stat boom") end
			return w.kind
		end },
		["apps.adapters.desktop_opener"] = { open = function(target, done, current)
			record("open", target)
			w.current = current
			done(w.receipt or { ok = true, code = 0 })
			return { cancel = function() end }
		end },
		["platform.focus.application_notifier"] = { send = function(body_, opts) record("notify", body_, opts) end },
		["settings.engine.paths"] = setmetatable({ home = function() return "/home/jdoe" end,
			get_config_dir = function() return "/home/jdoe/conf" end }, { __index = require("settings.engine.paths") }),
		["diagnostics.ui.healthcheck.bridge"] = { config = documents, build_snapshot = function(...)
			w.snapshots[#w.snapshots + 1] = { n = select("#", ...), ... }
			return snapshot()
		end },
		["core.ui.ui.webview_manager"] = { get_daemon_state = function() return "daemon" end },
	}
	local saved, saved_report = {}, package.loaded[REPORT]
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	local logger = require("core.logger.engine.shim")
	local warn = logger.warn
	logger.warn = function(_, message, ...) w.warnings[#w.warnings + 1] = string.format(message, ...) end
	local ok, err = xpcall(function() body(helpers.load_module(REPORT), w) end, debug.traceback)
	logger.warn = warn
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	package.loaded[REPORT] = saved_report
	if not ok then error(err, 0) end
end

--- Performs one action with the production effects.
--- @return table|nil result
local function perform(Report, action, paths)
	local result
	Report.perform(action, paths or { diagnostics_dir = DIR }, documents(),
		{ home = "/home/jdoe", user = "jdoe", case_insensitive = false }, nil, snapshot(),
		{ current = function() return true end, complete = function(value) result = value end })
	return result
end

--- A save or report action of the approved document.
local function export(kind)
	local document = approved()
	return { action = kind, text = document.text, name = document.name, fields = document.fields }
end

--- The recorded calls of one kind.
local function calls(w, kind)
	local out = {}
	for _, call in ipairs(w.calls) do if call[1] == kind then out[#out + 1] = call end end
	return out
end

helpers.describe("diagnostics exports (linux): production save", function()
	helpers.it("creates the folder, writes a new file and opens its folder", function()
		with_report(function(Report, w)
			local name = approved().name
			local result = perform(Report, export("save"))
			helpers.assert_eq(result.ok, true)
			helpers.assert_eq(result.path, DIR .. "/" .. name)
			local mkdir = require("core.process.engine.system_commands").path("mkdir")
			helpers.assert_eq(w.calls[1], { "run", mkdir .. " -p <" .. DIR .. ">" })
			helpers.assert_eq(w.calls[2], { "write", DIR .. "/" .. name })
			helpers.assert_eq(w.calls[3], { "open", DIR })
			helpers.assert_eq(w.text, approved().text)
		end)
	end)

	for _, collision in ipairs({ 17, "EEXIST" }) do
		helpers.it("numbers the next name before the extension after " .. tostring(collision), function()
			with_report(function(Report, w)
				local stem, extension = approved().name:match("^(.*)(%.[^.]+)$")
				local tries = 0
				w.write = function() tries = tries + 1; if tries < 3 then return false, collision end return true end
				helpers.assert_eq(perform(Report, export("save")).path, DIR .. "/" .. stem .. "-2" .. extension)
				helpers.assert_eq(calls(w, "write")[2][2], DIR .. "/" .. stem .. "-1" .. extension)
			end)
		end)
	end

	helpers.it("stops at another write error", function()
		with_report(function(Report, w)
			w.write = function() return false, 28 end
			helpers.assert_eq(perform(Report, export("save")).ok, false)
			helpers.assert_eq(#calls(w, "write"), 1)
		end)
	end)

	helpers.it("gives up after a thousand taken names", function()
		with_report(function(Report, w)
			w.write = function() return false, 17 end
			helpers.assert_eq(perform(Report, export("save")).ok, false)
			helpers.assert_eq(#calls(w, "write"), 1000)
			helpers.assert_contains(calls(w, "write")[1000][2], "-999")
		end)
	end)

	helpers.it("warns about a folder that did not open, with status and reason", function()
		with_report(function(Report, w)
			w.receipt = { ok = false, code = 23, error = "no handler" }
			helpers.assert_eq(perform(Report, export("save")).ok, true)
			helpers.assert_eq(w.warnings, { "The saved report's folder could not be opened (status=23, reason=no handler)." })
		end)
	end)
end)

helpers.describe("diagnostics exports (linux): production clipboard and openers", function()
	for _, receipt in ipairs({ "true", 1 }) do
		helpers.it("refuses the clipboard receipt " .. type(receipt), function()
			with_report(function(Report, w)
				w.clip = receipt
				helpers.assert_eq(perform(Report, export("copy")).ok, false)
			end)
		end)
	end

	helpers.it("copies the report, then opens the folder and the URL", function()
		with_report(function(Report, w)
			helpers.assert_eq(perform(Report, export("report")).ok, true)
			helpers.assert_eq(calls(w, "copy")[1][2], approved().text)
			local opened = calls(w, "open")
			helpers.assert_eq(opened[1][2], DIR)
			helpers.assert_contains(opened[2][2], "https://github.com/")
			helpers.assert_eq(w.current(), false, "the opener holds the finished action's authority")
		end)
	end)

	helpers.it("opens a collected file after checking it exists", function()
		with_report(function(Report, w)
			helpers.assert_eq(perform(Report, { action = "open_path", id = "errors_today" }, { errors_today = "/logs/e.log" }).ok, true)
			helpers.assert_eq(w.calls, { { "kind", "/logs/e.log" }, { "open", "/logs/e.log" } })
		end)
	end)

	for _, kind in ipairs({ "none", "raise" }) do
		helpers.it("says a file is missing when the lookup answers " .. kind, function()
			with_report(function(Report, w)
				w.kind = kind ~= "none" and kind or nil
				local result = perform(Report, { action = "open_path", id = "errors_today" }, { errors_today = "/logs/e.log" })
				helpers.assert_eq({ result.ok, result.missing }, { false, true })
				helpers.assert_eq(#calls(w, "open"), 0)
			end)
		end)
	end

	helpers.it("fails a folder that cannot be created", function()
		with_report(function(Report, w)
			w.mkdir = false
			helpers.assert_eq(perform(Report, { action = "open_path", id = "logs_dir" }, { logs_dir = "/logs" }).ok, false)
			helpers.assert_eq(#calls(w, "open"), 0)
		end)
	end)

	helpers.it("identifies the machine for redaction with a case-sensitive file system", function()
		with_report(function(Report)
			local getenv, environment = os.getenv, { USER = "jdoe", LOGNAME = "other" }
			os.getenv = function(name) return environment[name] end
			local first = Report.redaction_context()
			environment.USER = nil
			local second = Report.redaction_context()
			os.getenv = getenv
			helpers.assert_eq(first, { home = "/home/jdoe", user = "jdoe", config_dir = "/home/jdoe/conf", case_insensitive = false })
			helpers.assert_eq(second.user, "other")
		end)
	end)
end)

helpers.describe("diagnostics exports (linux): menu snapshots and the module's owner", function()
	helpers.it("completes the local configuration for a bug report only", function()
		with_report(function(Report, w)
			Report.report_bug()
			Report.suggest_feature()
			Report.report_field_run("check=field_report verdict=pass request=a-1", "text")
			helpers.assert_eq(#w.snapshots, 3)
			for index, complete in ipairs({ true, false, false }) do
				local call = w.snapshots[index]
				helpers.assert_eq({ call[1], call[2], call[3], call[4], call.n }, { "daemon", false, false, complete, 4 })
			end
		end)
	end)

	helpers.it("starts no menu request once the module was reloaded, and still performs a page action", function()
		with_report(function(Report, w)
			package.loaded[REPORT] = {}
			helpers.assert_nil(Report.report_bug())
			helpers.assert_eq(#w.snapshots, 0)
			helpers.assert_eq(perform(Report, export("copy")).ok, true)
		end)
	end)
end)

helpers.describe("diagnostics exports (linux): delivery without a window", function()
	--- Delivers with a translation that echoes its key and the placeholders.
	local function deliver(info, extra)
		local out = {}
		with_report(function(Report, w)
			local i18n = package.loaded["core.i18n.engine.i18n"]
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) if key:find("notice", 1, true) then return key .. " {1} {2}" end return "T:" .. key end,
				get_locale = function() return "de" end,
			}
			local overrides = { save = function(dir, name, html) out.dir, out.name, out.html = dir, name, html; return "/r/x.html" end }
			for key, value in pairs(extra or {}) do overrides[key] = value end
			local ok, result = pcall(Report.deliver_without_window, info, overrides)
			package.loaded["core.i18n.engine.i18n"] = i18n
			helpers.assert_true(ok, tostring(result))
			out.result, out.notice, out.snapshot = result, calls(w, "notify")[1], w.snapshots[1]
			out.opened = calls(w, "open")[1]
		end)
		return out
	end

	helpers.it("titles the page with the window's name and announces the file and the component", function()
		local out = deliver({ component = "lgi", locale = "fr" })
		local title = "T:" .. require("core.ui._generated.window_titles").key_for_app("healthcheck")
		helpers.assert_eq(out.result, true)
		helpers.assert_eq(out.dir, DIR)
		helpers.assert_contains(out.html, '<html lang="fr">')
		helpers.assert_contains(out.html, "<title>" .. title .. "</title>")
		helpers.assert_contains(out.html, "<p>T:healthcheck.file_fallback.lead</p>")
		helpers.assert_eq(out.opened[2], "/r/x.html")
		helpers.assert_eq(out.notice, { "notify", "healthcheck.file_fallback.notice_missing /r/x.html lgi",
			{ title = title, level = "info" } })
		helpers.assert_eq(out.snapshot[4], true, "a file report is complete")
	end)

	helpers.it("uses the session locale and the plain notice without a component", function()
		local out = deliver(nil)
		helpers.assert_contains(out.html, '<html lang="de">')
		helpers.assert_eq(out.notice[2], "healthcheck.file_fallback.notice /r/x.html ")
		helpers.assert_contains(deliver({ locale = 4 }).html, '<html lang="de">')
	end)

	helpers.it("titles the notice body with the title when the body is empty", function()
		local sent
		with_report(function(Report, w)
			local i18n = package.loaded["core.i18n.engine.i18n"]
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) if key:find("notice", 1, true) then return "" end return "T" end,
				get_locale = function() return "en" end,
			}
			local ok, err = pcall(Report.deliver_without_window, nil, { save = function() return "/r/x.html" end })
			package.loaded["core.i18n.engine.i18n"] = i18n
			helpers.assert_true(ok, tostring(err))
			sent = calls(w, "notify")[1]
		end)
		helpers.assert_eq(sent, { "notify", "T", { title = "T", level = "info" } })
	end)

	helpers.it("answers false when the report cannot be saved", function()
		local out = deliver(nil, { save = function() return nil, "full" end })
		helpers.assert_eq(out.result, false)
		helpers.assert_nil(out.notice)
	end)
end)
