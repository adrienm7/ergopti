--- tests/unit/diagnostics/ui/healthcheck/test_error_dialog.lua

--- ==============================================================================
--- MODULE: Error Window (macOS)
--- DESCRIPTION:
--- Drives the real error window through the logger's error handler and its
--- usercontent message handler, the way init.lua and the shared page do:
--- 1. a logged ERROR opens nothing synchronously: it arms one timer, and the
---    window opens when that timer fires;
--- 2. the shared policy holds: the same signature never opens twice, an error
---    logged while the window is pending or open is folded into it, nothing
---    opens while the Debug menu setting is unticked;
--- 3. the window is presented once through the shared focus helper;
--- 4. "ready" answers with the error and its report, redacted;
--- 5. copy, report and open go through the diagnostics actions with the
---    report the page showed; an unknown action is refused;
--- 6. closing frees the policy, so the next new error opens a window again;
--- 7. the setting persists through Storage and defaults to the manifest;
--- 8. a window that cannot open still tells the user, naming the errors file
---    and offering « Report a bug » (error-window-unavailable).
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")

local HOME = "/Users/jdoe"
local ERRORS_FILE = HOME .. "/" .. AppDirs.macos.relative .. "/Ergoptia_errors_2026-09-24.log"

--- Loads the real window over controlled natives and collaborators.
--- @param controls table|nil { stored = boolean|nil }
--- @return table dialog, table context
local function load_dialog(controls)
	controls = controls or {}
	local Json = require("core.text.engine.json")
	-- Each document is named by its path under common, wherever it lives.
	local function shared_document(relative)
		local file = assert(io.open(helpers.driver_root() .. "/../common/" .. relative, "rb"))
		local value = Json.decode(file:read("*a")); assert(file:close()); return value
	end
	local sharing_schema = require("diagnostics.engine.healthcheck.snapshot").load_config(helpers.shared).schema
	for _, name in ipairs({
		"diagnostics.ui.error_dialog", "diagnostics.ui.healthcheck.core", "diagnostics.ui.healthcheck.report", "core.logger.engine.logger", "core.i18n.engine.i18n",
		"core.i18n.engine.locale", "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.timing.engine.deferred_work", "core.events.timer_scheduler", "core.fs.adapters.storage", "menu.engine.manifest_reader",
		"core.lifecycle.engine.shutdown.termination_coordinator", "settings.engine.scope.script_scope",
	}) do package.loaded[name] = nil end
	package.loaded["tests.stubs.hs"] = nil
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub

	local context = {
		timers = {}, scripts = {}, deleted = 0, released = 0, focused = 0, performed = {}, stored = {},
		errors = {}, warnings = {}, rewritten = {}, alerts = {},
	}
	-- config.toml owns the row (script_config_authority): a change writes it
	-- before the store, held or not. The file itself is the authority's test.
	package.loaded["settings.engine.scope.script_scope"] = {
		rewrite_configured = function(path, value)
			context.rewritten[#context.rewritten + 1] = { path = path, value = value }
			return true
		end,
	}
	local logger = helpers.make_logger_stub()
	logger.error = function(_, message, ...) context.errors[#context.errors + 1] = string.format(message, ...) end
	logger.warn = function(_, message, ...) context.warnings[#context.warnings + 1] = string.format(message, ...) end
	logger.today_errors_path = function() return ERRORS_FILE end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end, get_locale = function() return "en" end,
		format = function(key, ...) return table.concat({ key, ... }, "|") end }
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		terminal_in_progress = function() return context.terminal == true end,
	}
	local function catalogue() return { ["common.error_title"] = "Error" } end
	package.loaded["core.i18n.engine.locale"] = { all = catalogue, catalogue = catalogue }
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn)
			if delay == 0 then
				context.close_cleanup = context.close_cleanup or {}
				context.close_cleanup[#context.close_cleanup + 1] = fn
				return { timer = {} }, true
			end
			context.timers[#context.timers + 1] = { delay = delay, fn = fn }
			return { timer = {} }, true
		end,
		now_ns = function() return (context.now or 0) * 1e9 end,
		cancel = function() return true end,
	}
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key, default)
			if controls.stored ~= nil and key == "script.show_error_dialog" then return controls.stored end
			return default
		end,
		set = function(key, value) context.stored[key] = value; return true end,
	}
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function(path) return path == "script.show_error_dialog" and true or nil end,
		-- The Dock icon follows this window too, and reads its own setting: off.
		find_entry_by_path = function() return { type = "boolean", default = false } end,
	}
	package.loaded["core.ui.ui.builder"] = {
		build_injected_html = function() return "<html></html>" end,
		window_chrome_steps = function() return {} end,
		window_title = function(title) return "Ergoptia — " .. tostring(title) end,
		get_app_geometry = function(id) return id == "error_dialog" and { width = 560, height = 460 } or nil end,
		force_focus = function() context.focused = context.focused + 1; return true end,
	}
	package.loaded["diagnostics.ui.healthcheck.core"] = {
		DRIVER = "macos",
		config = function()
			return {
				redaction = { home_placeholder = "~", account_placeholder = "<user>", secret_placeholder = "<secret>", email_placeholder = "<email>", foreign_home_markers = {}, shared_profile_names = {}, path_name_max_words = 3, config_placeholder = "<config>", config_name_placeholder = "<name>", config_known_names = {},
					min_account_name_length = 3, token_prefixes = {}, bearer_min_length = 8, secret_keys = {},
					secret_value_min_length = 6 },
				templates = shared_document("diagnostics/data/issue_templates.json"), repository = shared_document("updater/data/defaults.json").github, schema = sharing_schema,
			}
		end,
		run = function(opts)
			context.run_opts = opts
			return {
				driver = "macos",
				generated_at = "2026-09-24T08:15:02Z",
				probes = { appleevent_transport = { state = "error", native_status = -1744, ms = 12, cleanup = "settled" } },
				sections = {
					versions = { ergopti_version = context.version or "2.1.0", commit = "abc1234 (build)" },
					system = { os = "macOS 15.1" },
					issues = { warn_count = 1, err_count = 2, recent = { "2026-09-24 10:15:02:117 [ERROR] [keystats] x" } },
					paths = { errors_today = ERRORS_FILE, diagnostics_dir = HOME .. "/" .. AppDirs.macos.relative .. "/diagnostics" },
				},
			}
		end,
	}
	package.loaded["diagnostics.ui.healthcheck.report"] = {
		alert_window_unavailable = function(window_id, body)
			context.alerts[#context.alerts + 1] = { id = window_id, body = body }
			return false
		end,
		log_path_for_alert = function() return "unused: the errors file is known" end,
		redaction_context = function() return { home = HOME, user = "jdoe", case_insensitive = true } end,
		perform = function(action, paths, _, _, _, _, owner)
			context.performed[#context.performed + 1] = { action = action, paths = paths }
			owner.complete({ ok = true })
			return { cancel = function() end }
		end,
	}


	if controls.real_report then
		package.loaded["diagnostics.ui.healthcheck.report"] = nil
		local actual = require("diagnostics.ui.healthcheck.report")
		local native_perform, native_context = actual.perform, actual.redaction_context
		actual.redaction_context = function()
			return native_context({ identity = function() return { home = HOME, user = "synthetic" } end })
		end
		actual.perform = function(action, paths, documents, context_value, _, snapshot, owner)
			return native_perform(action, paths, documents, context_value, {
				copy = function(text)
					context.copied = text
					return controls.copy ~= false
				end,
				save = function(dir, name, text)
					context.saved = { dir = dir, name = name, text = text }
					return dir .. "/" .. name
				end,
				reveal = function(path, done) context.revealed = path; done({ ok = true }); return { cancel = function() end } end,
				open_url = function(url, done) context.opened = url; done({ ok = true }); return { cancel = function() end } end,
			}, snapshot, owner)
		end
	end

	local webview = setmetatable({}, {})
	for _, method in ipairs({
		"windowStyle", "windowTitle", "allowTextEntry", "allowNewWindows", "allowGestures", "level", "html",
		"show", "shadow",
	}) do webview[method] = function(self) return self end end
	webview.windowTitle = function(self, title) context.title = title; return self end
	-- The packaged methods have boolean getters, fluent setters and C defaults.
	function webview:allowNewWindows(value)
		if value == nil then return self.children ~= false end
		self.children = value
		return self
	end
	function webview:deleteOnClose(value)
		if value == nil then return self.automatic_close == true end
		self.automatic_close = value
		return self
	end
	function webview:show() self.presented = true; return self end
	webview.windowCallback = function(self, callback) context.window_callback = callback; return self end
	webview.navigationCallback = function(self, callback) context.navigation_callback = callback; return self end
	webview.evaluateJavaScript = function(self, script)
		context.scripts[#context.scripts + 1] = script
		return self
	end
	webview.delete = function(self) context.deleted = context.deleted + 1; setmetatable(self, nil) end
	hs_stub.webview.new = function()
		if webview.presented or getmetatable(webview) == nil then
			local fresh = {}; for key, value in pairs(webview) do if type(value) == "function" then fresh[key] = value end end
			webview = setmetatable(fresh, {})
		end
		context.windows = (context.windows or 0) + 1; context.webview = webview; return webview end
	hs_stub.webview.usercontent.new = function(name)
		context.handler_name = name
		return {
			setCallback = function(self, callback)
				if callback == nil then context.released = context.released + 1 end
				context.page = callback
				return self
			end,
		}
	end
	hs_stub.webview.windowMasks = { titled = 1, closable = 2, miniaturizable = 4, resizable = 8 }

	local dialog = require("diagnostics.ui.error_dialog")
	return dialog, context
end

--- Receives the inline completion supplied by synchronous report fixtures.
local function completed_report(dialog, record)
	local result
	dialog.report(record, function(ok) result = ok end, function() return true end)
	assert(result ~= nil, "The synchronous report fixture must complete inline")
	return result
end

--- Fires every armed timer once, in order.
--- @param context table
local function fire_timers(context)
	local timers = context.timers
	context.timers = {}
	for _, timer in ipairs(timers) do timer.fn() end
end

--- The messages the host evaluated in the page, decoded.
--- @param context table
--- @return table
local function page_messages(context)
	local messages = {}
	for _, script in ipairs(context.scripts) do
		local json = script:match("window%.receiveErrorDialog%((.*)%)$")
		if json then messages[#messages + 1] = hs.json.decode(json) end
	end
	return messages
end

helpers.describe("error window (macOS): policy and deferral (error-dialog-macos)", function()
	for _, failure in ipairs({ "frame", "chrome" }) do
		helpers.it("presentation failure releases resources and admits the next error: " .. failure .. " (error-dialog-exception)", function()
			local dialog, context = load_dialog()
			local builder = package.loaded["core.ui.ui.builder"]
			local saved_screen, saved_chrome = hs.screen.mainScreen, builder.window_chrome_steps
			if failure == "frame" then
				hs.screen.mainScreen = function() return { frame = function() error("frame refused") end } end
			else
				builder.window_chrome_steps = function() error("chrome refused") end
			end
			helpers.assert_true(dialog.init())
			dialog.on_error("old", "Old failure", "Old failure")
			local ok, err = pcall(fire_timers, context)
			hs.screen.mainScreen, builder.window_chrome_steps = saved_screen, saved_chrome
			helpers.assert_true(ok, "presentation exceptions must be contained: " .. tostring(err))
			helpers.assert_true(#context.errors > 0, "the presentation failure must be reported")
			if failure == "chrome" then
				helpers.assert_eq(context.deleted, 1, "the partially created window must be released")
				helpers.assert_eq(context.released, 1, "the partial message handler must be released")
			end
			dialog.on_error("new", "New failure", "New failure")
			helpers.assert_eq(#context.timers, 1, "a failed presentation must release the pending slot")
			fire_timers(context)
			context.page({ body = "ready" })
			helpers.assert_eq(page_messages(context)[1].module, "new")
		end)
	end

	helpers.it("a refused web view still tells the user where the error is logged (error-window-unavailable)", function()
		local dialog, context = load_dialog()
		local native_new = hs.webview.new
		-- hs.webview.new answers nil when WebKit refuses the window
		hs.webview.new = function() return nil end
		helpers.assert_true(dialog.init())
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		fire_timers(context)
		hs.webview.new = native_new
		helpers.assert_eq(#context.alerts, 1, "the error is not lost with its window")
		helpers.assert_eq(context.alerts[1].id, "error_dialog")
		helpers.assert_eq(context.alerts[1].body, "dialog.window_unavailable.error_body|" .. ERRORS_FILE,
			"the alert names today's errors file")
		dialog.on_error("other", "Other failure", "Other failure")
		helpers.assert_eq(#context.timers, 1, "the refused window freed the policy for the next error")
	end)

	helpers.it("disabling invalidates queued windows across reactivation (error-dialog-cancel)", function()
		local dialog, context = load_dialog()
		helpers.assert_true(dialog.init())
		dialog.on_error("old", "Old failure", "Old failure")
		local stale = context.timers[1].fn
		context.timers = {}
		helpers.assert_true(dialog.set_enabled(false))
		stale()
		helpers.assert_eq(context.windows, nil, "disabled windows must not open")
		helpers.assert_true(dialog.set_enabled(true))
		dialog.on_error("new", "New failure", "New failure")
		helpers.assert_eq(#context.timers, 1, "cancellation must release the pending slot")
		stale()
		helpers.assert_eq(context.windows, nil, "reactivation must not revive an old callback")
		fire_timers(context)
		helpers.assert_eq(context.windows, 1)
		context.page({ body = "ready" })
		helpers.assert_eq(page_messages(context)[1].module, "new")
	end)

	helpers.it("a logged ERROR arms one timer and opens nothing synchronously (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		helpers.assert_true(dialog.init(), "the shipped policy must load")
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		helpers.assert_eq(#context.timers, 1, "one timer must be armed")
		helpers.assert_eq(context.windows, nil, "no window may open inside the logging call")
		helpers.assert_true(context.timers[1].delay > 0, "the window must open later, on the timer")
		fire_timers(context)
		helpers.assert_eq(context.windows, 1, "the timer must open the window")
		helpers.assert_eq(context.handler_name, "error_dialog", "the page posts to the error_dialog handler")
		helpers.assert_eq(context.focused, 1,
			"the error window is raised and focused once through the shared helper (ui-focus-not-topmost)")
		helpers.assert_eq(context.title, "Ergoptia — common.error_title", "the window is titled Error")
	end)

	helpers.it("opens nothing while a reload or quit owns the process (error-dialog-during-reload)", function()
		local dialog, context = load_dialog()
		dialog.init()
		context.terminal = true
		dialog.on_error("karabiner", "Revocation failed: %s", "Revocation failed: x")
		helpers.assert_eq(#context.timers, 0, "an error logged mid-reload arms no window")

		-- A window decided before the reload started is dropped when it would open
		context.terminal = false
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		helpers.assert_eq(#context.timers, 1)
		context.terminal = true
		fire_timers(context)
		helpers.assert_eq(context.windows, nil, "the reload began before the window opened")

		-- The dropped window freed the policy: after an aborted reload a new error opens one
		context.terminal = false
		dialog.on_error("menu", "New failure", "New failure")
		fire_timers(context)
		helpers.assert_eq(context.windows, 1)
	end)

	helpers.it("the same signature opens once; errors while pending or open are folded (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		dialog.on_error("keystats", "Other failure", "Other failure")
		helpers.assert_eq(#context.timers, 1, "an error logged while a window is pending must not arm another")
		fire_timers(context)
		context.page({ body = "ready" })
		local init = page_messages(context)[1]
		helpers.assert_eq(init.more, 1, "the folded error must be counted in the window")
		dialog.on_error("gestures", "Third", "Third")
		local more = page_messages(context)[2]
		helpers.assert_eq(more and more.type, "more", "a fold while open must update the window")
		helpers.assert_eq(more and more.count, 2)
		context.page({ body = { action = "close" } })
		helpers.assert_eq(context.deleted, 1, "close must delete the window")
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: again")
		helpers.assert_eq(#context.timers, 0, "a signature already shown this session must not open again")
		dialog.on_error("menu", "New failure", "New failure")
		helpers.assert_eq(#context.timers, 1, "after close, a new error opens a window again")
	end)

	-- A lease failure is followed by a bounded recovery with a fresh lease; the
	-- window for one that recovered by itself alarmed the user about nothing.
	local LEASE_FAILURE = "Karabiner lease %s failed; fencing before publishing failure: %s"

	--- Installs a lease controller stub reporting a phase.
	local function lease_phase(phase)
		package.loaded["keyboard.adapters.karabiner.lease_controller"] = { status = function() return phase, { phase = phase } end }
	end

	helpers.it("holds a Karabiner lease failure and opens nothing once the lease runs again (hold-recoverable-error)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("karabiner.lease", LEASE_FAILURE, "Karabiner lease abc failed; fencing before publishing failure: PONG")
		helpers.assert_eq(#context.timers, 1, "only the hold timer is armed, not the window's")
		helpers.assert_eq(context.timers[1].delay, dialog.RECOVERY_GRACE_SEC)
		lease_phase("active")
		fire_timers(context)
		fire_timers(context)
		package.loaded["keyboard.adapters.karabiner.lease_controller"] = nil
		helpers.assert_eq(context.windows, nil, "a failure that recovered by itself never opens the window")
	end)

	helpers.it("still opens the window for a lease failure nothing recovered (hold-recoverable-error)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("karabiner.lease", LEASE_FAILURE, "Karabiner lease abc failed; fencing before publishing failure: PONG")
		helpers.assert_eq(context.windows, nil)
		lease_phase("fenced")
		fire_timers(context)
		fire_timers(context)
		package.loaded["keyboard.adapters.karabiner.lease_controller"] = nil
		helpers.assert_eq(context.windows, 1, "after the grace period the failure is decided like any error")
	end)

	helpers.it("the held template is the one the lease controller logs (hold-recoverable-error)", function()
		local source = helpers.read_driver_source('local LOG = "karabiner.lease"')
		helpers.assert_not_nil(source, "the lease controller declares the module the window holds")
		helpers.assert_true(source:find('Logger.error(LOG, "Karabiner lease %s failed; fencing before publishing failure: %s"', 1, true) ~= nil,
			"the lease controller must log the failure the error window holds")
	end)

	helpers.it("nothing opens while the setting is unticked (error-dialog-macos)", function()
		local dialog, context = load_dialog({ stored = false })
		dialog.init()
		helpers.assert_eq(dialog.is_enabled(), false)
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		helpers.assert_eq(#context.timers, 0, "an unticked setting must keep every error quiet")
		helpers.assert_true(dialog.set_enabled(true))
		helpers.assert_eq(context.stored["script.show_error_dialog"], true, "the setting must persist")
		helpers.assert_eq(context.rewritten, { { path = "script.show_error_dialog", value = true } },
			"and config.toml is written first, so the next start keeps it")
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		helpers.assert_eq(#context.timers, 1, "ticked again, the error opens a window")
	end)

	helpers.it("a second init is refused (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		helpers.assert_true(dialog.init())
		helpers.assert_eq(dialog.init(), false, "a duplicate initialisation must be refused")
		helpers.assert_true(#context.errors == 1, "the refusal must be logged")
	end)
end)

helpers.describe("error window (macOS): page and actions (error-dialog-macos)", function()
	helpers.it("ready sends the error and its report, redacted (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: " .. HOME .. "/notes.txt")
		fire_timers(context)
		context.page({ body = "ready" })
		local init = page_messages(context)[1]
		helpers.assert_eq(init.type, "init")
		helpers.assert_eq(init.kind, "error")
		helpers.assert_eq(init.module, "keystats")
		helpers.assert_eq(init.message, "Flush failed: ~/notes.txt", "the message must be redacted")
		helpers.assert_eq(init.log_path, "~/" .. AppDirs.macos.relative .. "/Ergoptia_errors_2026-09-24.log")
		helpers.assert_true(init.text:find("# Ergoptia diagnostics", 1, true) ~= nil, "the report must be sent")
		-- A report copied from the window said "configuration: pending"
		helpers.assert_true(type(context.run_opts) == "table" and context.run_opts.complete_local == true,
			"the window's snapshot collects the configuration")
		helpers.assert_true(init.text:find(HOME, 1, true) == nil, "the report must be redacted")
		helpers.assert_true(init.text:find("Flush failed: disk full", 1, true) == nil,
			"the sharing preview must not add the local error message")
	end)

	helpers.it("copy, report and open act on the report the page showed (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		fire_timers(context)
		local focused_at_open = context.focused
		context.page({ body = "ready" })
		context.page({ body = { action = "copy" } })
		context.page({ body = { action = "report" } })
		context.page({ body = { action = "open_log" } })
		helpers.assert_eq(#context.performed, 3, "three actions must reach the diagnostics actions")
		local copy, report, open = context.performed[1].action, context.performed[2].action, context.performed[3].action
		helpers.assert_eq(copy.action, "copy")
		helpers.assert_true(copy.text:find("Flush failed: disk full", 1, true) == nil, "shared copy excludes free error text")
		helpers.assert_eq(report.action, "report")
		helpers.assert_eq(report.text, copy.text, "report sends the same report")
		helpers.assert_eq(report.fields.title, nil, "a shared title never contains free error text")
		-- The report owner derives the attachment name from its retained snapshot.
		helpers.assert_eq(report.name, nil, "a report names no file to save")
		helpers.assert_true(report.fields.diagnostics:find("# Ergoptia diagnostics", 1, true) == 1,
			"the report field is the compact report built from the same snapshot")
		helpers.assert_true(report.fields.diagnostics:find("Flush failed: disk full", 1, true) == nil, "the compact report excludes free error text")
		helpers.assert_true(report.fields.diagnostics:find("```json", 1, true) == nil, "the compact report has no JSON block")
		helpers.assert_eq(report.fields.driver, "macOS", "the Driver dropdown option")
		helpers.assert_eq(context.focused, focused_at_open, "reporting never brings the error window back to the front")
		helpers.assert_eq(open.action, "open_path")
		helpers.assert_eq(open.id, "errors_today", "open_log opens today's errors file, by id")
		helpers.assert_eq(context.performed[3].paths.errors_today, ERRORS_FILE)
		local results = page_messages(context)
		helpers.assert_eq(results[#results].type, "action")
		helpers.assert_eq(results[#results].ok, true)
	end)

	helpers.it("an unknown action is refused and changes nothing (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
		fire_timers(context)
		context.page({ body = { action = "open_path", id = "config_dir" } })
		context.page({ body = { action = "copy", text = "forged" } })
		helpers.assert_eq(#context.performed, 1, "only the named copy runs, and never the forged text")
		helpers.assert_true(context.performed[1].action.text ~= "forged", "the page cannot choose what is copied")
		helpers.assert_eq(#context.warnings, 1, "the refusal must be logged")
	end)

	helpers.it("the close box frees the policy too (error-dialog-macos)", function()
		local dialog, context = load_dialog()
		dialog.init()
		dialog.on_error("a", "one", "one")
		fire_timers(context)
		local page = context.page
		context.window_callback("closing")
		helpers.assert_eq(context.released, 1, "the message handler must be released")
		dialog.on_error("a", "two", "two")
		helpers.assert_eq(#context.timers, 1, "after the close box, a new error opens a window again")
		page({ body = { action = "copy" } })
		helpers.assert_eq(#context.performed, 0, "a message of the closed window is inert")
	end)
end)


helpers.describe("error window sharing uses the real report sink", function()
	helpers.it("retains the host snapshot and excludes the local error from the issue (error-sharing-owner)", function()
		local dialog, context = load_dialog({ real_report = true })
		helpers.assert_true(completed_report(dialog, { kind = "error", module = "synthetic", message = "CANARY-private.invalid/notes", time = "local" }))
		helpers.assert_type(context.copied, "string")
		helpers.assert_type(context.opened, "string")
		helpers.assert_true(context.copied:find("CANARY", 1, true) == nil)
		helpers.assert_true(context.opened:find("CANARY", 1, true) == nil)
		helpers.assert_type(context.saved, "table", "the issue owns a complete local attachment")
		helpers.assert_eq(context.saved.text, context.copied)
		helpers.assert_eq(context.revealed, context.saved.dir .. "/" .. context.saved.name)
		helpers.assert_contains(context.saved.text, "# Ergoptia diagnostics")
		local refusing, refusal = load_dialog({ real_report = true, copy = false })
		helpers.assert_eq(completed_report(refusing, { kind = "error", module = "synthetic", message = "CANARY", time = "local" }), false)
		helpers.assert_nil(refusal.opened, "clipboard refusal must prevent the browser")
		helpers.assert_nil(refusal.saved, "clipboard refusal must prevent attachment publication")
	end)
end)


helpers.describe("error window sharing preview", function()
	helpers.it("shows exactly the text copied from the retained diagnostics snapshot", function()
		local dialog, context = load_dialog({ real_report = true })
		dialog.init()
		dialog.on_error("synthetic", "failure", "private local detail")
		fire_timers(context)
		context.page({ body = "ready" })
		local preview = page_messages(context)[1].text
		context.page({ body = { action = "copy" } })
		helpers.assert_type(context.copied, "string")
		helpers.assert_eq(preview, context.copied, "the preview must describe exactly what is copied")
		context.page({ body = { action = "report" } })
		helpers.assert_type(context.saved, "table")
		helpers.assert_eq(preview, context.saved.text, "the attachment must match the preview")
	end)
end)

helpers.describe("error window retains its captured sharing identity", function()
	helpers.it("keeps local details and shares its own snapshot after another collection (error-sharing-owner)", function()
		local dialog, context = load_dialog({ real_report = true })
		dialog.init()
		dialog.on_error("synthetic", "Private sentinel", "CANARY-private.invalid/notes")
		fire_timers(context)
		context.page({ body = "ready" })
		helpers.assert_true(page_messages(context)[1].message:find("CANARY", 1, true) ~= nil, "local detail remains visible separately")
		context.version = "9.9.9"
		context.page({ body = { action = "copy", text = "forged" } })
		helpers.assert_type(context.copied, "string")
		helpers.assert_true(context.copied:find("CANARY", 1, true) == nil)
		helpers.assert_true(context.copied:find("2.1.0", 1, true) ~= nil)
		helpers.assert_true(context.copied:find("9.9.9", 1, true) == nil)
		helpers.assert_true(context.copied:find("-1744", 1, true) ~= nil, "admitted technical status remains useful")
	end)
end)


helpers.describe("error dialog asynchronous action ownership", function()
	for _, change in ipairs({ "close", "module", "replacement" }) do
		helpers.it("does not acknowledge a pending opener after " .. change, function()
			local dialog, context = load_dialog()
			dialog.init()
			dialog.on_error("synthetic", "failure", "failure")
			fire_timers(context)
			local owners = {}
			package.loaded["diagnostics.ui.healthcheck.report"].perform = function(_, _, _, _, _, _, owner)
				owners[#owners + 1] = owner
				return { cancel = function() end }
			end
			context.page({ body = { action = "open_log" } })
			if change == "module" then package.loaded["diagnostics.ui.error_dialog"] = {}
			elseif change == "replacement" then context.page({ body = { action = "copy" } })
			else context.page({ body = { action = "close" } }) end
			local scripts = #context.scripts
			owners[1].complete({ ok = true })
			helpers.assert_eq(#context.scripts, scripts)
			helpers.assert_eq(owners[1].current(), false)
		end)
	end
end)


--- Installs the native fluent submission contract and independently delivered callbacks.
--- @param context table Existing error-window fixture.
--- @param mode string|nil Optional native submission refusal.
--- @return table evaluations Native requests and their completion callbacks.
local function install_evaluator(context, mode)
	local evaluations = {}
	context.webview.evaluateJavaScript = function(self, script, callback)
		context.scripts[#context.scripts + 1] = script
		evaluations[#evaluations + 1] = { callback = callback, view = self }
		if mode == "throw" then error("PRIVATE_NATIVE_SCRIPT_FAILURE", 0) end
		if mode == "nil" then return nil end
		if mode == "false" then return false end
		return self
	end
	return evaluations
end

--- Opens one healthy window before injecting the JavaScript native boundary.
--- @return table dialog
--- @return table context
local function open_delivery_window()
	local dialog, context = load_dialog()
	helpers.assert_eq(dialog.init(), true)
	dialog.on_error("synthetic", "Initial failure", "Initial failure")
	fire_timers(context)
	helpers.assert_type(context.webview, "table")
	helpers.assert_eq(#context.errors, 0)
	return dialog, context
end

helpers.describe("error dialog native JavaScript receipts", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("(error-dialog-js-receipt) reports a native submission " .. mode, function()
			local _, context = open_delivery_window()
			local evaluations = install_evaluator(context, mode)
			context.page({ body = "ready" })
			helpers.assert_eq(#evaluations, 1)
			helpers.assert_eq(#context.errors, 1)
			helpers.assert_eq(table.concat(context.errors):find("PRIVATE_NATIVE_SCRIPT_FAILURE", 1, true), nil,
				"A native exception may contain the complete private page payload")
		end)
	end
	for _, sentinel in ipairs({ "nil", "code_zero" }) do
		helpers.it("(error-dialog-js-receipt) preserves a native success " .. sentinel, function()
			local _, context = open_delivery_window()
			local evaluations = install_evaluator(context)
			context.page({ body = "ready" })
			helpers.assert_eq(#evaluations, 1)
			if evaluations[1].callback then
				evaluations[1].callback(nil, sentinel == "code_zero" and { code = 0 } or nil)
			end
			helpers.assert_eq(#context.errors, 0)
			helpers.assert_eq(page_messages(context)[1].type, "init")
		end)
	end
	helpers.it("(error-dialog-js-receipt) reports an asynchronous native script error without its payload", function()
		local _, context = open_delivery_window()
		local evaluations = install_evaluator(context)
		context.page({ body = "ready" })
		helpers.assert_type(evaluations[1].callback, "function", "Observe the actual WebKit completion")
		helpers.assert_eq(#context.errors, 0)
		evaluations[1].callback(nil, { code = 4, domain = "WKErrorDomain", localizedDescription = "PRIVATE_PAGE_PAYLOAD" })
		helpers.assert_eq(#context.errors, 1)
		helpers.assert_eq(table.concat(context.errors):find("PRIVATE_PAGE_PAYLOAD", 1, true), nil)
	end)
	for _, replacement in ipairs({ false, true }) do
		helpers.it("(error-dialog-js-receipt) ignores a closed page callback with successor=" .. tostring(replacement), function()
			local dialog, context = open_delivery_window()
			local evaluations = install_evaluator(context)
			context.page({ body = "ready" })
			helpers.assert_type(evaluations[1].callback, "function")
			context.page({ body = { action = "close" } })
			if replacement then
				dialog.on_error("synthetic", "Successor failure", "Successor failure")
				fire_timers(context)
				helpers.assert_eq(context.windows, 2)
			end
			local errors = #context.errors
			evaluations[1].callback(nil, { code = 4, domain = "WKErrorDomain" })
			helpers.assert_eq(#context.errors, errors)
		end)
	end
	helpers.it("(error-dialog-js-receipt) observes localization script completion too", function()
		local _, context = open_delivery_window()
		local evaluations = install_evaluator(context)
		context.navigation_callback("didFinishNavigation")
		helpers.assert_eq(#evaluations, 1)
		helpers.assert_type(evaluations[1].callback, "function")
		evaluations[1].callback(nil, { code = 4, domain = "WKErrorDomain", localizedDescription = "PRIVATE_LOCALE_PAYLOAD" })
		helpers.assert_eq(#context.errors, 1)
		helpers.assert_eq(table.concat(context.errors):find("PRIVATE_LOCALE_PAYLOAD", 1, true), nil)
	end)
	helpers.it("(error-dialog-js-receipt) bounds diagnostic feedback from a failed folded update", function()
		local dialog, context = open_delivery_window()
		local evaluations = install_evaluator(context)
		context.page({ body = "ready" })
		helpers.assert_type(evaluations[1].callback, "function")
		local logger = package.loaded["core.logger.engine.logger"]
		local record_error = logger.error
		logger.error = function(module, message, ...)
			record_error(module, message, ...)
			dialog.on_error(module, message, string.format(message, ...))
		end
		evaluations[1].callback(nil, { code = 4, domain = "WKErrorDomain" })
		helpers.assert_eq(#context.errors, 1)
		helpers.assert_eq(#evaluations, 2, "The recorded failure is folded into the open window")
		helpers.assert_type(evaluations[2].callback, "function")
		evaluations[2].callback(nil, { code = 4, domain = "WKErrorDomain" })
		helpers.assert_eq(#context.errors, 1, "The same delivery category is already visible for this session")
		helpers.assert_eq(#evaluations, 2, "A failed folded update must not feed another failure update")
	end)
end)
