--- tests/unit/diagnostics/ui/test_error_dialog_mutants.lua

--- ==============================================================================
--- MODULE: Error Window Ownership And Reentry (Linux)
--- DESCRIPTION:
--- What the error window bridge keeps consistent when a native callback, a page
--- message or a scope transaction interleaves with its own steps, and the
--- lifecycle lines it leaves in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.support.diagnostics.error_dialog_bridge")

local SETTING, with_bridge, run, page, open, logged, token =
	Bridge.SETTING, Bridge.with_bridge, Bridge.run, Bridge.page, Bridge.open, Bridge.logged, Bridge.token

--- with_bridge, after init().
local function initialised(body)
	with_bridge(function(bridge, c)
		bridge.init()
		body(bridge, c)
	end)
end

--- Sends one page action.
local function act(bridge, c, action)
	return bridge.on_message({ action = action }, {}, page(c))
end

--- A window manager method replaced for the rest of the test.
local function window() return package.loaded["core.ui.ui.webview_manager"] end

--- Runs body with the JSON encoder replaced.
local function with_encoder(encode, body)
	local Json = require("core.text.engine.json")
	local real = Json.encode
	Json.encode = encode
	local ok, err = pcall(body)
	Json.encode = real
	if not ok then error(err, 0) end
end

--- Whether any error line was logged.
local function errored(c)
	for _, line in ipairs(c.logs) do if line:find("^error:") then return true end end
	return false
end

helpers.describe("error window (linux): switch and admission", function()
	helpers.it("caches the switch that init read and reports it", function()
		with_bridge(function(bridge, c)
			helpers.assert_eq(bridge.init(), true)
			helpers.assert_true(logged(c, "success: Error window ready (enabled)."))
			c.stored = false
			helpers.assert_eq(bridge.is_enabled(), true)
		end)
	end)

	helpers.it("refuses init while a transaction holds the switch", function()
		with_bridge(function(bridge)
			helpers.assert_eq(bridge.scope_acquire(token(SETTING)), true)
			helpers.assert_eq(bridge.init(), false)
		end)
	end)

	helpers.it("admits a foreign scope before init", function()
		with_bridge(function(bridge)
			helpers.assert_eq(bridge.scope_acquire(token("script.other")), true)
		end)
	end)

	helpers.it("refuses a foreign scope while a page still holds a session", function()
		initialised(function(bridge, c)
			bridge.on_error("a", "t", "m")
			helpers.assert_true(bridge.on_message("ready", {}, page(c)) ~= nil)
			bridge.set_enabled(false)
			helpers.assert_eq(bridge.scope_acquire(token("script.other")), false)
		end)
	end)

	helpers.it("keeps the open window's error when the switch is turned off", function()
		initialised(function(bridge, c)
			open(bridge, c)
			bridge.set_enabled(false)
			local again = bridge.on_message("ready", {}, page(c))
			helpers.assert_eq(again and again.module, "first")
		end)
	end)
end)

helpers.describe("error window (linux): deferred opening", function()
	helpers.it("logs the opening and no error when it succeeds", function()
		initialised(function(bridge, c)
			open(bridge, c)
			helpers.assert_true(logged(c, "start: Opening the error window…"))
			helpers.assert_eq(errored(c), false)
		end)
	end)

	helpers.it("says why it stays closed while the process is ending", function()
		initialised(function(bridge, c)
			bridge.shutdown_requested = function() return true end
			bridge.on_error("a", "t", "m")
			run(c)
			helpers.assert_eq(#c.shown, 0)
			helpers.assert_true(logged(c, "info: A reload or quit is under way; the error window stays closed."))
		end)
	end)

	helpers.it("frees the policy when the switch was withdrawn before the window opened", function()
		initialised(function(bridge, c)
			bridge.on_error("a", "t", "m")
			local owner = token(SETTING)
			bridge.scope_acquire(owner)
			bridge.scope_apply(owner, bridge.scope_capture(owner), false)
			bridge.scope_release(owner)
			run(c)
			helpers.assert_eq(#c.shown, 0)
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
		end)
	end)

	helpers.it("restores the pending error after the replaced window's close hook", function()
		initialised(function(bridge, c)
			c.epoch = 4
			window().hide = function()
				c.epoch = nil
				bridge.on_window_closed(nil)
				return true
			end
			local message = open(bridge, c)
			helpers.assert_true(logged(c, "success: Error window opened."))
			helpers.assert_eq(message and message.module, "first")
		end)
	end)

	helpers.it("pushes the folded count on the next loop turn", function()
		initialised(function(bridge, c)
			open(bridge, c)
			bridge.on_error("b", "t", "m")
			helpers.assert_eq(c.deferred[1].delay, 0)
			run(c)
			local json = c.pushed[1][2]:match("receiveErrorDialog%((.*)%)$")
			helpers.assert_eq(require("core.text.engine.json").decode(json), { type = "more", count = 1 })
		end)
	end)
end)

helpers.describe("error window (linux): stale pushes", function()
	--- Folds one error into an open window, then makes that window stale.
	local function stale_push(bridge, c)
		open(bridge, c)
		bridge.on_error("b", "t", "m")
		c.epoch = c.epoch + 1
	end

	helpers.it("drops a stale push before encoding it", function()
		initialised(function(bridge, c)
			stale_push(bridge, c)
			with_encoder(function() error("must not be encoded") end, function() run(c) end)
			helpers.assert_eq(#c.pushed, 0)
			helpers.assert_eq(errored(c), false)
		end)
	end)

	helpers.it("drops a push whose window changed while it was encoded", function()
		initialised(function(bridge, c)
			open(bridge, c)
			bridge.on_error("b", "t", "m")
			with_encoder(function() c.epoch = c.epoch + 1; return "{}" end, function() run(c) end)
			helpers.assert_eq(#c.pushed, 0)
		end)
	end)
end)

helpers.describe("error window (linux): page reentry", function()
	--- Opens a window whose report request runs, then calls nested() when it is cancelled.
	local function running_report(bridge, c, nested)
		open(bridge, c)
		c.perform = function()
			return { cancel = function()
				c.cancels = c.cancels + 1
				local step = nested
				nested = nil
				if step then step() end
			end }
		end
		act(bridge, c, "report")
	end

	helpers.it("drops an action overtaken while it cancelled its predecessor", function()
		initialised(function(bridge, c)
			running_report(bridge, c, function() act(bridge, c, "open_log") end)
			helpers.assert_nil(act(bridge, c, "copy"))
			helpers.assert_eq({ #c.performed, c.performed[2].action }, { 2, "open_path" })
			helpers.assert_eq(c.cancels, 1, "a retired request is cancelled once")
		end)
	end)

	helpers.it("drops a ready overtaken while it cancelled the previous action", function()
		initialised(function(bridge, c)
			running_report(bridge, c, function() act(bridge, c, "copy") end)
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
			helpers.assert_eq(#c.performed, 2)
		end)
	end)

	helpers.it("drops a ready whose page was replaced while the report was built", function()
		initialised(function(bridge, c)
			bridge.on_error("a", "t", "m")
			run(c)
			c.on_snapshot = function() c.epoch = c.epoch + 1 end
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
		end)
	end)

	helpers.it("says nothing and cancels nothing for a report that became stale", function()
		initialised(function(bridge, c)
			running_report(bridge, c)
			c.on_snapshot = function() c.epoch = c.epoch + 1; error("late failure") end
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
			helpers.assert_eq(errored(c), false)
			c.on_snapshot = function() c.epoch = c.epoch + 1 end
			bridge.on_message("ready", {}, page(c))
			helpers.assert_eq(c.cancels, 0)
		end)
	end)
end)

helpers.describe("error window (linux): action ports", function()
	helpers.it("logs each page action by its name", function()
		initialised(function(bridge, c)
			open(bridge, c)
			act(bridge, c, "copy")
			helpers.assert_true(logged(c, "info: Error window action: copy."))
		end)
	end)

	helpers.it("opens the log without composing a share document", function()
		initialised(function(bridge, c)
			open(bridge, c)
			local Share = require("diagnostics.engine.healthcheck.share")
			local real = Share.document
			Share.document = function() error("no document for this action") end
			local ok, err = pcall(act, bridge, c, "open_log")
			Share.document = real
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(c.performed[1] and c.performed[1].action, "open_path")
		end)
	end)

	helpers.it("reports another window's failure under the report's redaction context", function()
		initialised(function(bridge)
			local Report = package.loaded["diagnostics.ui.healthcheck.report"]
			local received
			Report.perform = function(_, _, _, context)
				received = context
				return { cancel = function() end }
			end
			bridge.report({ kind = "error", module = "m", message = "x", time = "t" },
				function() end, function() return true end)
			helpers.assert_eq(received, Report.redaction_context())
		end)
	end)
end)
