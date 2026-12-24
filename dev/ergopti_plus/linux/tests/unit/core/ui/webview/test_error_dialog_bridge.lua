--- tests/unit/core/ui/webview/test_error_dialog_bridge.lua

--- ==============================================================================
--- MODULE: Error Window Bridge (Linux)
--- DESCRIPTION:
--- Drives the real error window bridge the way the shared logger core, the
--- webview manager and the shared page call it:
--- 1. a logged ERROR opens nothing synchronously: the window opens from a
---    callback deferred on the daemon's loop;
--- 2. the shared policy holds: the same signature never opens twice, an error
---    logged while the window is pending or open is folded into it, nothing
---    opens while the Debug menu setting is unticked;
--- 3. "ready" answers with the error and its report, redacted;
--- 4. copy, report and open go through the diagnostics actions with the
---    report the page showed; an unknown action is refused;
--- 5. closing, by the page or by the close box, frees the policy;
--- 6. the newest crash dump is announced once, as a crash notice.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application folder under every XDG base, from the shared registry.
local FOLDER = require("core.fs.engine.app_dirs").linux.folder_name

local HOME = "/home/jdoe"
local ERRORS_FILE = HOME .. "/.local/state/" .. FOLDER .. "/logs/Ergoptia_errors_2026-09-24.log"

--- Loads the real bridge with controlled collaborators.
--- @param controls table|nil { stored = boolean|nil, show = boolean|nil, newest = string|nil }
--- @return table bridge, table context
local function load_bridge(controls)
	controls = controls or {}
	local Json = require("core.text.engine.json")
	-- Each document is named by its path under _shared, wherever it lives.
	local function shared_document(relative)
		local file = assert(io.open(helpers.driver_root() .. "/../_shared/" .. relative, "rb"))
		local value = Json.decode(file:read("*a")); assert(file:close()); return value
	end
	local sharing_schema = require("diagnostics.engine.healthcheck.snapshot").load_config(function(path)
		return helpers.driver_root() .. "/../_shared/" .. path
	end).schema
	local context = {
		deferred = {}, shown = 0, hidden = 0, pushed = {}, performed = {}, stored = {}, warnings = {},
		notified = {}, epoch = nil, now = 0,
	}
	for _, name in ipairs({ "diagnostics.ui.error_dialog", "diagnostics.ui.healthcheck.bridge", "diagnostics.ui.healthcheck.report" }) do
		package.loaded[name] = nil
	end
	local stubs = {
		["core.ui.ui.webview_manager"] = {
			current_epoch = function() return context.epoch end,
			show = function(app)
				context.shown = context.shown + 1
				context.shown_app = app
				if context.on_show then return context.on_show() end
				if controls.show == false then return false end
				context.epoch = (context.epoch or 0) + 1
				return true
			end,
			hide = function()
				context.hidden = context.hidden + 1
				context.epoch = nil
				if context.on_hide then context.on_hide() end
				return true
			end,
			eval_js = function(_, js) context.pushed[#context.pushed + 1] = js; return true end,
			get_daemon_state = function() return {} end,
		},
		["diagnostics.ui.healthcheck.bridge"] = {
			DRIVER = "linux",
			config = function()
				return { redaction = context.redaction, templates = shared_document("diagnostics/data/issue_templates.json"), repository = shared_document("updater/data/defaults.json").github, schema = sharing_schema }
			end,
			build_snapshot = function(_, _, _, complete_local)
				context.complete_local = complete_local
				if context.on_snapshot then context.on_snapshot() end
				return {
					driver = "linux",
					generated_at = "2026-09-24T08:15:02Z",
					probes = { appleevent_transport = { state = "error", native_status = -1744, ms = 12, cleanup = "settled" } },
					sections = {
						versions = { ergopti_version = context.version or "2.1.0", commit = "abc1234 (git)" },
						system = { os = "Fedora Linux 41" },
						issues = { warn_count = 0, err_count = 1, recent = {} },
						paths = { errors_today = ERRORS_FILE, diagnostics_dir = HOME .. "/diagnostics" },
					},
				}
			end,
		},
		["diagnostics.ui.healthcheck.report"] = {
			redaction_context = function() return { home = HOME, user = "jdoe", case_insensitive = false } end,
			perform = function(action, paths, _, _, _, _, owner)
				context.performed[#context.performed + 1] = { action = action, paths = paths }
				if controls.deferred_report then
					context.report_owner = owner
					return { cancel = function() context.report_cancelled = true; if context.on_cancel then context.on_cancel() end end }
				end
				owner.complete({ ok = true })
				return { cancel = function() end }
			end,
		},
		["core.fs.adapters.storage"] = {
			get = function(key, default)
				if controls.stored ~= nil and key == "script.show_error_dialog" then return controls.stored end
				return default
			end,
			set = function(key, value) context.stored[key] = value; return true end,
		},
		["settings.engine.scope.script_scope"] = {
			retry_edit = function() return true end,
			edit_setting = function(key, value)
				context.stored[key] = value
				local bridge = require("diagnostics.ui.error_dialog")
				local token = { pending = function() return false end, edit_key = key }
				assert(bridge.scope_acquire(token))
				local receipt = assert(bridge.scope_capture(token))
				local applied = bridge.scope_apply(token, receipt, value)
				assert(bridge.scope_release(token)); assert(bridge.scope_forget(token, receipt))
				return applied
			end,
		},
		["menu.engine.manifest_reader"] = {
			default_for = function(path) return path == "script.show_error_dialog" and true or nil end,
		},
		["core.i18n.engine.i18n"] = { get = function(key) return key end, get_locale = function() return "en" end },
		["platform.focus.application_notifier"] = {
			send = function(message, opts) context.notified[#context.notified + 1] = { message = message, opts = opts } end,
		},
	}
	local saved = {}
	for name, stub in pairs(stubs) do
		saved[name] = package.loaded[name]
		package.loaded[name] = stub
	end
	local fh = io.open(helpers.driver_root() .. "/../_shared/diagnostics/data/redaction.json", "rb")
	context.redaction = require("core.text.engine.json").decode(fh:read("*a"))
	fh:close()


	if controls.real_report then
		package.loaded["diagnostics.ui.healthcheck.report"] = nil
		local actual = require("diagnostics.ui.healthcheck.report")
		package.loaded["diagnostics.ui.healthcheck.report"] = {
			redaction_context = function() return actual.redaction_context({ identity = function() return { home = HOME, user = "synthetic" } end }) end,
			perform = function(action, paths, documents, context_value, _, snapshot, owner)
				return actual.perform(action, paths, documents, context_value, {
					copy = function(text)
						context.copied = text
						return controls.copy ~= false
					end,
					save = function(dir, name, text)
						context.saved = { dir = dir, name = name, text = text }
						return dir .. "/" .. name
					end,
					reveal = function(path, done) context.revealed = path; done({ ok = true, code = 0 }) end,
					open_url = function(url, done) context.opened = url; done({ ok = true, code = 0 }) end,
				}, snapshot, owner)
			end,
		}
	end

	local bridge = helpers.load_module("diagnostics.ui.error_dialog")
	bridge.defer = function(fn, delay_ms)
		context.deferred[#context.deferred + 1] = { fn = fn, delay = delay_ms }
		return true
	end
	bridge.clock = function() return context.now end
	local logger = require("core.logger.engine.shim")
	local warn = logger.warn
	logger.warn = function(_, message, ...) context.warnings[#context.warnings + 1] = string.format(message, ...) end
	context.restore = function()
		logger.warn = warn
		for name in pairs(stubs) do package.loaded[name] = saved[name] end
		package.loaded["diagnostics.ui.error_dialog"] = nil
	end
	return bridge, context
end

--- Runs a body over a fresh bridge, restoring the collaborators afterwards.
--- @param controls table|nil
--- @param body function(bridge, context)
local function with_bridge(controls, body)
	local bridge, context = load_bridge(controls)
	local ok, err = xpcall(function() body(bridge, context) end, debug.traceback)
	context.restore()
	if not ok then error(err, 0) end
end

--- Runs every deferred callback once, in order.
--- @param context table
local function run_deferred(context)
	local queued = context.deferred
	context.deferred = {}
	for _, item in ipairs(queued) do item.fn() end
end

--- The page context the webview manager hands every message.
--- @param context table
--- @return table
local function page(context)
	return { app_name = "error_dialog", epoch = context.epoch, close_owned_window = function()
		context.closed = (context.closed or 0) + 1
		return true
	end }
end

--- Standalone reports complete inline only because these ports supply closed receipts.
local function reported(bridge, record)
	local outcome
	bridge.report(record, function(value) outcome = value end, function() return true end)
	return outcome
end

helpers.describe("error window bridge (linux): policy and deferral (error-dialog-linux)", function()
	helpers.it("(error-dialog-ready-owner) discards a report when its page closes during collection", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			local owner = page(context)
			context.on_snapshot = function()
				context.on_snapshot = nil
				context.epoch = nil
				bridge.on_window_closed(owner.epoch)
			end
			helpers.assert_nil(bridge.on_message("ready", {}, owner))
			helpers.assert_nil(bridge.on_message({ action = "copy" }, {}, owner))
		end)
	end)

	helpers.it("(error-dialog-ready-owner) preserves a replacement report during collection", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			local owner = page(context)
			context.on_snapshot = function()
				context.on_snapshot = nil
				context.epoch = nil
				bridge.on_window_closed(owner.epoch)
				bridge.on_error("second", "second failure", "second failure")
				run_deferred(context)
				helpers.assert_eq(bridge.on_message("ready", {}, page(context)).module, "second")
			end
			helpers.assert_nil(bridge.on_message("ready", {}, owner))
			local answer = bridge.on_message({ action = "copy" }, {}, page(context))
			helpers.assert_true(answer and answer.ok)
		end)
	end)

	helpers.it("(error-dialog-open-owner) failed old opening preserves a reentrant replacement", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			context.on_show = function()
				context.on_show = nil
				context.epoch = 1
				bridge.on_window_closed(context.epoch)
				context.epoch = nil
				bridge.on_error("second", "second failure", "second failure")
				run_deferred(context)
				helpers.assert_eq(bridge.on_message("ready", {}, page(context)).module, "second")
				return false
			end
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			helpers.assert_eq(#context.notified, 0)
			local answer = bridge.on_message({ action = "copy" }, {}, page(context))
			helpers.assert_true(answer and answer.ok)
		end)
	end)

	helpers.it("(error-dialog-open-owner) retiring an old window preserves a reentrant replacement", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			context.epoch = 1
			context.on_hide = function()
				context.on_hide = nil
				bridge.on_window_closed(1)
				bridge.on_error("second", "second failure", "second failure")
				run_deferred(context)
				helpers.assert_eq(bridge.on_message("ready", {}, page(context)).module, "second")
			end
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			local answer = bridge.on_message({ action = "copy" }, {}, page(context))
			helpers.assert_true(answer and answer.ok)
			helpers.assert_eq(context.shown, 1)
		end)
	end)

	helpers.it("(error-dialog-open-owner) disabling during old window close cancels the pending opening", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			context.epoch = 1
			context.on_hide = function()
				context.on_hide = nil
				bridge.on_window_closed(1)
				helpers.assert_true(bridge.set_enabled(false))
			end
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			helpers.assert_eq(context.shown, 0)
			helpers.assert_eq(#context.notified, 0)
		end)
	end)

	helpers.it("(error-dialog-close-refusal) retains the report until its window closes", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			local attempts = 0
			local owner = { app_name = "error_dialog", epoch = context.epoch, close_owned_window = function()
				attempts = attempts + 1
				return attempts > 1
			end }
			bridge.on_message({ action = "close" }, {}, owner)
			local result = bridge.on_message({ action = "copy" }, {}, owner)
			helpers.assert_true(result and result.ok, "the still-open page retains its report")
			bridge.on_message({ action = "close" }, {}, owner)
			helpers.assert_eq(attempts, 2)
			helpers.assert_nil(bridge.on_message({ action = "copy" }, {}, owner))
		end)
	end)

	helpers.it("(error-dialog-close-refusal) a close callback cannot settle a replacement session", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			local old = context.epoch
			bridge.on_message({ action = "close" }, {}, { app_name = "error_dialog", epoch = old,
				close_owned_window = function()
					context.epoch = nil
					bridge.on_window_closed(old)
					bridge.on_error("second", "second failure", "second failure")
					run_deferred(context)
					bridge.on_message("ready", {}, page(context))
					return true
				end })
			local result = bridge.on_message({ action = "copy" }, {}, page(context))
			helpers.assert_true(result and result.ok, "the replacement retains its own report")
		end)
	end)
	helpers.it("disabling invalidates queued windows across reactivation (error-dialog-cancel)", function()
		with_bridge(nil, function(bridge, context)
			helpers.assert_true(bridge.init())
			bridge.on_error("old", "Old failure", "Old failure")
			local stale = context.deferred[1].fn
			context.deferred = {}
			helpers.assert_true(bridge.set_enabled(false))
			stale()
			helpers.assert_eq(context.shown, 0, "disabled windows must not open")
			helpers.assert_true(bridge.set_enabled(true))
			bridge.on_error("new", "New failure", "New failure")
			helpers.assert_eq(#context.deferred, 1, "cancellation must release the pending slot")
			stale()
			helpers.assert_eq(context.shown, 0, "reactivation must not revive an old callback")
			run_deferred(context)
			helpers.assert_eq(context.shown, 1)
			helpers.assert_eq(bridge.on_message("ready", {}, page(context)).module, "new")
		end)
	end)

	helpers.it("a logged ERROR defers the window; nothing opens inside the logging call (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			helpers.assert_true(bridge.init(), "the shipped policy must load")
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			helpers.assert_eq(context.shown, 0, "no window may open inside the logging call")
			helpers.assert_eq(#context.deferred, 1, "one callback must be deferred")
			helpers.assert_true(context.deferred[1].delay > 0, "the window opens after the policy's delay")
			run_deferred(context)
			helpers.assert_eq(context.shown, 1, "the deferred callback opens the window")
			helpers.assert_eq(context.shown_app, "error_dialog")
			-- A report copied from the window said "configuration: pending";
			-- the page's "ready" builds the snapshot behind the window.
			helpers.assert_eq(context.complete_local, nil, "no snapshot is built before the page asks")
			helpers.assert_true(bridge.on_message("ready", {}, page(context)), "the page receives its report")
			helpers.assert_eq(context.complete_local, true, "the window's snapshot collects the configuration")
		end)
	end)

	for _, cause in ipairs({ "shutdown", "restart" }) do
		helpers.it("(error-dialog-ending) a window due during a requested " .. cause .. " stays closed", function()
			with_bridge(nil, function(bridge, context)
				local restarter = require("updater.engine.restarter")
				local original, ending = restarter.own_stop_requested, false
				local function answer() return ending end
				if cause == "shutdown" then bridge.shutdown_requested = answer else restarter.own_stop_requested = answer end
				local ok, err = pcall(function()
					bridge.init()
					bridge.on_error("reload", "Refused: %s", "Refused: busy")
					ending = true
					run_deferred(context)
					helpers.assert_eq(context.shown, 0, "no window opens in a process that is ending")
					helpers.assert_eq(#context.notified, 0, "nor is it announced: the log keeps the error")
					ending = false
					bridge.on_error("menu", "Other", "Other")
					run_deferred(context)
					helpers.assert_eq(context.shown, 1, "the policy is free when the process lives on")
				end)
				restarter.own_stop_requested = original
				if not ok then error(err, 0) end
			end)
		end)
	end

	helpers.it("the same signature opens once; errors while pending or open are folded (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			bridge.on_error("menu", "Other: %s", "Other: x")
			helpers.assert_eq(#context.deferred, 1, "an error logged while a window is pending must not queue another")
			run_deferred(context)
			local init = bridge.on_message("ready", {}, page(context))
			helpers.assert_eq(init.more, 1, "the folded error is counted in the window")
			bridge.on_error("gestures", "Third", "Third")
			run_deferred(context)
			helpers.assert_true(#context.pushed == 1 and context.pushed[1]:find('"count":2', 1, true) ~= nil,
				"a fold while open updates the window")
			bridge.on_message({ action = "close" }, {}, page(context))
			helpers.assert_eq(context.closed, 1, "close closes the page it came from")
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: again")
			helpers.assert_eq(#context.deferred, 0, "a signature already shown this session never opens again")
			bridge.on_error("updater", "New failure", "New failure")
			helpers.assert_eq(#context.deferred, 1, "after close, a new error opens a window again")
		end)
	end)

	helpers.it("(error-dialog-fold-owner) a deferred fold cannot update a replacement window", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("first", "first failure", "first failure")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			bridge.on_error("second", "second failure", "second failure")
			local old_fold = context.deferred[1].fn
			context.deferred = {}
			bridge.on_message({ action = "close" }, {}, page(context))
			context.epoch = nil
			bridge.on_error("third", "third failure", "third failure")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			old_fold()
			helpers.assert_eq(#context.pushed, 0, "the old fold must not reach its successor")
		end)
	end)

	helpers.it("nothing opens while the setting is unticked (error-dialog-linux)", function()
		with_bridge({ stored = false }, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			helpers.assert_eq(#context.deferred, 0, "an unticked setting keeps every error quiet")
			helpers.assert_true(bridge.set_enabled(true))
			helpers.assert_eq(context.stored["script.show_error_dialog"], true, "the setting must persist")
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			helpers.assert_eq(#context.deferred, 1)
		end)
	end)

	helpers.it("a window that cannot open is announced and frees the policy (error-dialog-linux)", function()
		with_bridge({ show = false }, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			run_deferred(context)
			helpers.assert_eq(#context.notified, 1, "without a window the error is announced")
			bridge.on_error("menu", "Other", "Other")
			helpers.assert_eq(#context.deferred, 1, "the policy is free for the next error")
		end)
	end)
end)

helpers.describe("error window bridge (linux): page and actions (error-dialog-linux)", function()
	helpers.it("ready answers with the error and its report, redacted (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: " .. HOME .. "/notes.txt")
			run_deferred(context)
			local init = bridge.on_message("ready", {}, page(context))
			helpers.assert_eq(init.type, "init")
			helpers.assert_eq(init.kind, "error")
			helpers.assert_eq(init.message, "Flush failed: ~/notes.txt", "the message is redacted")
			helpers.assert_eq(init.log_path, "~/.local/state/" .. FOLDER .. "/logs/Ergoptia_errors_2026-09-24.log")
			helpers.assert_true(init.text:find("# Ergoptia diagnostics", 1, true) ~= nil, "the report is sent")
			helpers.assert_true(init.text:find(HOME, 1, true) == nil, "the report is redacted")
		end)
	end)

	helpers.it("copy, report and open act on the report the page showed (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			local copied = bridge.on_message({ action = "copy" }, {}, page(context))
			bridge.on_message({ action = "report" }, {}, page(context))
			bridge.on_message({ action = "open_log" }, {}, page(context))
			helpers.assert_eq(copied.type, "action")
			helpers.assert_eq(copied.ok, true)
			helpers.assert_eq(#context.performed, 3)
			local copy, report, open = context.performed[1].action, context.performed[2].action, context.performed[3].action
			helpers.assert_eq(copy.action, "copy")
			helpers.assert_eq(report.action, "report")
			helpers.assert_eq(report.text, copy.text, "report sends the report copy sends")
			helpers.assert_eq(report.fields.title, nil, "a shared title never contains free error text")
			-- The report owner derives the attachment name from its retained snapshot.
			helpers.assert_eq(report.name, nil, "a report names no file to save")
			helpers.assert_true(report.fields.diagnostics:find("# Ergoptia diagnostics", 1, true) == 1,
				"the report field is the compact report built from the same snapshot")
			helpers.assert_true(report.fields.diagnostics:find("Flush failed: disk full", 1, true) == nil, "the compact report excludes free error text")
			helpers.assert_true(report.fields.diagnostics:find("```json", 1, true) == nil, "the compact report has no JSON block")
			helpers.assert_eq(open.action, "open_path")
			helpers.assert_eq(open.id, "errors_today")
			helpers.assert_eq(context.performed[3].paths.errors_today, ERRORS_FILE)
		end)
	end)

	helpers.it("an unknown action is refused; the page cannot choose the text (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("keystats", "Flush failed: %s", "Flush failed: disk full")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			helpers.assert_eq(bridge.on_message({ action = "open_path", id = "config_dir" }, {}, page(context)), nil)
			bridge.on_message({ action = "copy", text = "forged" }, {}, page(context))
			helpers.assert_eq(#context.performed, 1)
			helpers.assert_true(context.performed[1].action.text ~= "forged")
			helpers.assert_eq(#context.warnings, 1, "the refusal is logged")
		end)
	end)

	helpers.it("the close box frees the policy (error-dialog-linux)", function()
		with_bridge(nil, function(bridge, context)
			bridge.init()
			bridge.on_error("a", "one", "one")
			run_deferred(context)
			bridge.on_message("ready", {}, page(context))
			bridge.on_window_closed(context.epoch)
			helpers.assert_eq(bridge.on_message({ action = "copy" }, {}, page(context)), nil,
				"a message of a closed window is inert")
			bridge.on_error("a", "two", "two")
			helpers.assert_eq(#context.deferred, 1, "after the close box a new error opens a window again")
		end)
	end)
end)

helpers.describe("error window bridge (linux): no next-start crash notice (error-dialog-linux)", function()
	helpers.it("offers no crash dialog: a crash is announced by the crash reporter's notification only (error-dialog-linux)", function()
		with_bridge(nil, function(bridge)
			helpers.assert_eq(bridge.notify_last_crash, nil, "the next-start crash dialog is gone")
			helpers.assert_eq(bridge.parse_crash_dump, nil, "the bridge no longer reads crash reports")
		end)
	end)
end)


helpers.describe("error window sharing uses the real report sink", function()
	helpers.it("retains the host snapshot and excludes the local error from the issue (error-sharing-owner)", function()
		with_bridge({ real_report = true }, function(bridge, context)
			helpers.assert_true(reported(bridge, { kind = "error", module = "synthetic", message = "CANARY-private.invalid/notes", time = "local" }))
			helpers.assert_type(context.copied, "string")
			helpers.assert_type(context.opened, "string")
			helpers.assert_true(context.copied:find("CANARY", 1, true) == nil)
			helpers.assert_true(context.opened:find("CANARY", 1, true) == nil)
			helpers.assert_type(context.saved, "table", "the issue owns a complete local attachment")
			helpers.assert_eq(context.saved.text, context.copied)
			helpers.assert_eq(context.revealed, context.saved.dir .. "/" .. context.saved.name)
			helpers.assert_contains(context.saved.text, "# Ergoptia diagnostics")
		end)
		with_bridge({ real_report = true, copy = false }, function(bridge, context)
			helpers.assert_eq(reported(bridge, { kind = "error", module = "synthetic", message = "CANARY", time = "local" }), false)
			helpers.assert_nil(context.opened, "clipboard refusal must prevent the browser")
			helpers.assert_nil(context.saved, "clipboard refusal must prevent attachment publication")
		end)
	end)
end)


helpers.describe("error window retains its captured sharing identity", function()
	helpers.it("keeps local details and shares its own snapshot after another collection (error-sharing-owner)", function()
		with_bridge({ real_report = true }, function(bridge, context)
			bridge.init()
			bridge.on_error("synthetic", "Private sentinel", "CANARY-private.invalid/notes")
			run_deferred(context)
			local initial = bridge.on_message("ready", {}, page(context))
			helpers.assert_true(initial.message:find("CANARY", 1, true) ~= nil, "local detail remains visible separately")
			context.version = "9.9.9"
			helpers.assert_true(bridge.on_message({ action = "copy", text = "forged" }, {}, page(context)).ok)
			helpers.assert_type(context.copied, "string")
			helpers.assert_eq(initial.text, context.copied, "the preview must equal the copied report")
			helpers.assert_true(context.copied:find("CANARY", 1, true) == nil)
			helpers.assert_true(context.copied:find("2.1.0", 1, true) ~= nil)
			helpers.assert_true(context.copied:find("9.9.9", 1, true) == nil)
			helpers.assert_true(context.copied:find("-1744", 1, true) ~= nil, "admitted technical status remains useful")
		end)
	end)
end)


helpers.describe("error report asynchronous ownership", function()
	for _, retirement in ipairs({ "ready", "close", "epoch" }) do
		helpers.it("(error-opener-session) " .. retirement .. " rejects old action completion", function()
			with_bridge({ deferred_report = true }, function(bridge, c)
				bridge.init(); bridge.on_error("synthetic", "failed", "failed"); run_deferred(c)
				bridge.on_message("ready", {}, page(c))
				helpers.assert_nil(bridge.on_message({ action = "report" }, {}, page(c)))
				local old = c.report_owner
				if retirement == "ready" then bridge.on_message("ready", {}, page(c))
				elseif retirement == "close" then bridge.on_message({ action = "close" }, {}, page(c))
				else c.epoch = c.epoch + 1 end
				local pushed = #c.pushed
				old.complete({ ok = true }); helpers.assert_eq(#c.pushed, pushed)
				helpers.assert_eq(old.current(), false)
			end)
		end)
	end
end)

helpers.describe("error opener cancellation reentry", function()
	for _, transition in ipairs({ "report", "ready", "native_close" }) do
		helpers.it("(opener-cancel-reentry) error " .. transition .. " preserves a replacement", function()
			with_bridge({ deferred_report = true }, function(bridge, c)
				bridge.init(); bridge.on_error("synthetic", "failed", "failed"); run_deferred(c)
				bridge.on_message("ready", {}, page(c)); bridge.on_message({ action = "report" }, {}, page(c))
				local nested
				c.on_cancel = function()
					c.on_cancel = nil
					if transition == "native_close" then bridge.on_error("synthetic-new", "next", "next"); run_deferred(c) end
					bridge.on_message("ready", {}, page(c)); bridge.on_message({ action = "report" }, {}, page(c)); nested = c.report_owner
				end
				if transition == "native_close" then bridge.on_window_closed(c.epoch)
				elseif transition == "ready" then bridge.on_message("ready", {}, page(c))
				else bridge.on_message({ action = "report" }, {}, page(c)) end
				helpers.assert_eq(#c.performed, 2)
				helpers.assert_true(nested.current())
				local before = #c.pushed; nested.complete({ ok = true }); helpers.assert_eq(#c.pushed, before + 1)
			end)
		end)
	end
end)
