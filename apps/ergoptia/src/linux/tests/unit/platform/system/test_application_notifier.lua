--- tests/unit/platform/system/test_application_notifier.lua

--- ==============================================================================
--- MODULE: Application Notification Captions
--- DESCRIPTION:
--- Records the actual native adapter boundary while preserving generic port
--- behavior. Shared application captions own branding before native decoration.
--- ==============================================================================

local helpers = require("tests.helpers")





-- =======================================
-- =======================================
-- ======= 1/ Application Captions =======
-- =======================================
-- =======================================

helpers.describe("application notification captions", function()
	helpers.it("composes application labels without changing the generic port (application-caption-policy)", function()
		local Paths = require("core.fs.engine.paths")
		local fixture = assert(loadfile(Paths.shared("tests/fixtures/application_notification_titles.lua")))()
		fixture.run(helpers.assert_eq, "linux", require("core.ui._generated.window_titles").compose, {
			default = "Ergoptia", named = "Ergoptia — Bare label", decorated = "Ergoptia — ⚠ Bare label",
		})
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Owned Application Notices =======
-- ============================================
-- ============================================

--- Exercises actual notice adapters and Manager over scoped recording ports.
--- The document fixture models GTK, timers and close acknowledgement only.
--- No native window, desktop command, notification delivery or click is observed.
--- @param body function Receives recording ports and actual notice owners.
local function with_owned_notice(body)
	local names = { "platform.focus.application_notifier", "platform.system.notifier", "platform.focus.application_notifier_core",
		"core.ui._generated.window_titles", "core.process.adapters.shell_runner", "core.logger.engine.shim", "core.i18n.engine.i18n", "core.i18n.engine.locale" }
	local saved, native = {}, nil
	for _, name in ipairs(names) do saved[name] = { value = package.loaded[name] } end
	local c = { commands = {}, argv = {}, quoted = {}, available = true, native_result = true }
	package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
	package.loaded["core.ui._generated.window_titles"] = nil
	package.loaded["core.i18n.engine.i18n"] = {
		get_locale = function() return "en" end,
		get = function(key)
			if key == "error_dialog.heading" then return "Refusal heading" end
			if key == "error_dialog.intro" then return "Owned refusal body % ' 😀" end
			return "Ordinary app label"
		end,
	}
	package.loaded["core.i18n.engine.locale"] = { catalogue = function() return { ordinary = "Controlled locale" } end }
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function(command)
			helpers.assert_eq(command, "notify-send")
			if c.on_probe then c.on_probe() end
			return c.available
		end,
		quote = function(value)
			c.quoted[#c.quoted + 1] = value
			if c.on_quote then c.on_quote(value) end
			return "Q[" .. value .. "]"
		end,
		run = function() error("notify-send runs as an argv, never a shell line") end,
		-- The native start (NUI-003): native_result false is a refused spawn.
		run_async = function(executable, args, _options, callback)
			c.argv[#c.argv + 1] = args
			c.commands[#c.commands + 1] = executable .. " " .. table.concat(args, " ")
			if c.native_result ~= true then return nil, "spawn failed: controlled" end
			callback({ ok = true, code = 0 })
			return { cancel = function() return true end, on_settled = function() return true end }
		end,
	}
	package.loaded["platform.focus.application_notifier"], package.loaded["platform.system.notifier"] = nil, nil
	local ok, detail = xpcall(function()
		local generic = require("platform.system.notifier")
		local application = require("platform.focus.application_notifier")
		local function manager()
			native = require("tests.support.document_fixture").new("changelog", {
				bridge_name = "changelog_bridge", on_message = function() end,
			}, {})
			-- Rejoin the actual dispatchers after the scoped document caller mock.
			package.loaded["platform.system.notifier"], package.loaded["platform.focus.application_notifier"] = generic, application
			native.start_load()
			return native
		end
		body(c, application, generic, manager)
	end, debug.traceback)
	local closed, retired = true, true
	if native then closed, retired = pcall(native.close) end
	for _, name in ipairs(names) do package.loaded[name] = saved[name].value end
	if not ok then error(detail, 0) end
	if not closed then error(retired, 0) end
	helpers.assert_eq(retired, true, "the controlled document fixture must retire before returning")
end

helpers.describe("owned application notifications", function()
	helpers.it("brands the actual Manager timeout notice once without changing its body", function()
		local ttl = require("core.timing.engine.timings").ms("ui", "notification_ttl_ms")
		with_owned_notice(function(c, _, _, manager)
			local native = manager()
			native.now = 5100
			native.timers[1].expired()
			native.timers[1].expired()
			helpers.assert_eq(#c.commands, 1)
			helpers.assert_eq(c.commands[1], "notify-send --app-name=" .. require("core.text._generated.identifiers").app.display_name
				.. " --urgency=normal --expire-time="
				.. string.format("%d", ttl)
				.. " -- Ergoptia — ✖ Refusal heading Owned refusal body % ' 😀")
			helpers.assert_eq(#native.effects, 0)
		end)
	end)
	helpers.it("refuses the old Manager notice after capability-probe successor reentry", function()
		with_owned_notice(function(c, _, _, manager)
			local native = manager()
			c.on_probe = function() c.on_probe = nil; native.start_load() end
			native.now = 5100
			native.timers[1].expired()
			helpers.assert_eq(#c.commands, 0)
		end)
	end)
	helpers.it("leaves no shell-quoting window between admission and the native start", function()
		-- The notice used to be quoted into a shell line after its admission, a
		-- window a reentry could pause; notify-send now takes an argv (NUI-003).
		with_owned_notice(function(c, _, _, manager)
			local native = manager()
			native.now = 5100
			native.timers[1].expired()
			helpers.assert_eq(#c.commands, 1)
			helpers.assert_eq(#c.quoted, 0, "nothing is quoted on the way to notify-send")
		end)
	end)
	helpers.it("preserves the exact callback, body, options and independent generic title", function()
		with_owned_notice(function(c, application, generic)
			local click, admitted = function() error("notify-send does not invoke onClick", 0) end, 0
			local opts = { title = "Bare label", level = "error", onClick = click }
			helpers.assert_eq(application.send_owned("Owned body", opts, function()
				admitted = admitted + 1
				helpers.assert_eq(#c.commands, 0)
				return true
			end), true)
			helpers.assert_eq(admitted, 1)
			helpers.assert_eq(c.argv[1][5], "Ergoptia — ✖ Bare label")
			helpers.assert_eq(c.argv[1][6], "Owned body")
			helpers.assert_eq(opts.title, "Bare label")
			helpers.assert_eq(opts.level, "error")
			helpers.assert_eq(opts.onClick, click)
			helpers.assert_eq(generic.send_owned("External body", opts, function() return true end), true)
			helpers.assert_eq(c.argv[2][5], "✖ Bare label")
			helpers.assert_eq(c.argv[2][6], "External body")
		end)
	end)
	helpers.it("requires exact true from every current-owner admission callback", function()
		with_owned_notice(function(c, application)
			local opts = { title = "Bare label", level = "error" }
			helpers.assert_eq(application.send_owned("Owned body", opts, function() return false end), false)
			helpers.assert_eq(application.send_owned("Owned body", opts, function() error("controlled refusal", 0) end), false)
			helpers.assert_eq(application.send_owned("Owned body", opts, function() return 1 end), false)
			helpers.assert_eq(application.send_owned("Owned body", opts, nil), false)
			helpers.assert_eq(#c.commands, 0)
		end)
	end)
	helpers.it("keeps unavailable and refused native commands false", function()
		with_owned_notice(function(c, application)
			c.available = false
			helpers.assert_eq(application.send_owned("Owned body", {}, function() error("unavailable native must not admit", 0) end), false)
			helpers.assert_eq(#c.commands, 0)
		end)
		with_owned_notice(function(c, application)
			c.native_result = false
			helpers.assert_eq(application.send_owned("Owned body", {}, function() return true end), false)
			helpers.assert_eq(#c.commands, 1)
		end)
	end)
	helpers.it("restores the exact scoped dependency owners after a fixture-body refusal", function()
		local names = { "platform.focus.application_notifier", "platform.system.notifier", "platform.focus.application_notifier_core",
			"core.ui._generated.window_titles", "core.process.adapters.shell_runner", "core.logger.engine.shim", "core.i18n.engine.i18n", "core.i18n.engine.locale",
			"lgi", "core.logger.engine.monotonic", "core.timing.engine.timings", "core.network.engine.managed_http_deadline", "core.events.loop",
			"core.ui.ui.webkit_host", "core.ui.ui.webview_manager", "updater.ui.changelog.bridge" }
		local previous = {}
		for _, name in ipairs(names) do previous[name] = { value = package.loaded[name] } end
		local marker = {}
		local ok, detail = pcall(with_owned_notice, function(_, _, _, manager) manager(); error(marker, 0) end)
		helpers.assert_eq(ok, false)
		-- xpcall preserves the thrown table; it is not turned into a fallback result.
		helpers.assert_eq(detail, marker)
		for _, name in ipairs(names) do helpers.assert_eq(package.loaded[name], previous[name].value) end
	end)
end)
