--- tests/unit/diagnostics/ui/test_error_dialog_behaviour.lua

--- ==============================================================================
--- MODULE: Error Window Edges (Linux)
--- DESCRIPTION:
--- The refusals, boundaries and exact port calls of the error window bridge
--- that tests/unit/core/ui/webview/test_error_dialog_bridge.lua does not reach:
--- the setting's persistence receipts, a window that cannot be replaced,
--- scheduled or opened, the page answers of each outcome, action ownership and
--- the scope transaction's admission.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.support.diagnostics.error_dialog_bridge")

local SETTING, shared_document, with_bridge, run, page, open, logged, token =
	Bridge.SETTING, Bridge.shared_document, Bridge.with_bridge, Bridge.run, Bridge.page, Bridge.open, Bridge.logged, Bridge.token

local BRIDGE = "diagnostics.ui.error_dialog"

helpers.describe("error window (linux): setting and initialisation", function()
	helpers.it("ignores errors before init and refuses a second init", function()
		with_bridge(function(bridge, c)
			helpers.assert_nil(bridge.on_error("a", "t", "m"))
			helpers.assert_eq(#c.deferred, 0)
			helpers.assert_eq(bridge.init(), true)
			helpers.assert_eq(bridge.init(), false)
		end)
	end)

	helpers.it("reads the stored switch before the manifest default", function()
		with_bridge(function(bridge, c)
			c.stored, c.default = false, true
			helpers.assert_eq(bridge.is_enabled(), false)
			c.stored, c.default = nil, false
			helpers.assert_eq(bridge.is_enabled(), false)
			c.default = true
			helpers.assert_eq(bridge.is_enabled(), true)
		end)
	end)

	helpers.it("saves only an admitted boolean, under the setting's key", function()
		with_bridge(function(bridge, c)
			bridge.init()
			helpers.assert_eq(bridge.set_enabled("no"), false)
			helpers.assert_eq(#c.edits, 0)
			c.retry = false
			helpers.assert_eq(bridge.set_enabled(false), false)
			helpers.assert_eq(c.edits, { { "retry", SETTING } })
			c.retry, c.edit, c.edits = true, false, {}
			helpers.assert_eq(bridge.set_enabled(false), false)
			helpers.assert_eq(c.edits, { { "retry", SETTING }, { "edit", SETTING, false } })
			c.edit = true
			helpers.assert_eq(bridge.set_enabled(false), true)
		end)
	end)

	helpers.it("disabling drops a scheduled window with its folded errors", function()
		with_bridge(function(bridge, c)
			bridge.init()
			bridge.on_error("a", "one", "one")
			bridge.on_error("b", "two", "two")
			c.deferred = {}
			bridge.set_enabled(false)
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)), "the pending error is gone")
			helpers.assert_eq(open(bridge, c, "c").more, 0)
		end)
	end)

	helpers.it("disabling keeps an open window and its report", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			bridge.set_enabled(false)
			bridge.on_message({ action = "copy" }, {}, page(c))
			helpers.assert_eq(#c.performed, 1)
		end)
	end)

	helpers.it("lends the switch to a scope transaction and refuses changes meanwhile", function()
		with_bridge(function(bridge, c)
			bridge.init()
			local owner = token(SETTING)
			helpers.assert_eq(bridge.scope_acquire(owner), true)
			helpers.assert_eq(bridge.init(), false)
			helpers.assert_eq(bridge.set_enabled(false), false)
			helpers.assert_eq(bridge._reset(), false)
			helpers.assert_eq(bridge.on_error("a", "t", "m"), false)
			helpers.assert_eq(#c.deferred, 0)
			local receipt = assert(bridge.scope_capture(owner))
			helpers.assert_eq(bridge.scope_apply(owner, receipt, "false"), false, "only a boolean is published")
			helpers.assert_eq(bridge.scope_apply(owner, receipt, false), true)
			helpers.assert_eq(bridge.is_enabled(), false)
			helpers.assert_eq(bridge.scope_release(owner), true)
		end)
	end)
end)

helpers.describe("error window (linux): setting and initialisation", function()
	helpers.it("admits a foreign scope only while no window is scheduled or open", function()
		with_bridge(function(bridge, c)
			bridge.init()
			local other = token("script.other")
			helpers.assert_eq(bridge.scope_acquire(other), true)
			bridge.scope_release(other)
			bridge.on_error("a", "t", "m")
			helpers.assert_eq(bridge.scope_acquire(other), false, "scheduled")
			helpers.assert_eq(bridge.scope_acquire(token(SETTING)), true, "its own switch is always lendable")
		end)
	end)

	helpers.it("_reset forgets the policy and the pending window", function()
		with_bridge(function(bridge, c)
			bridge.init()
			bridge.on_error("a", "t", "m")
			bridge._reset()
			run(c)
			helpers.assert_eq(#c.shown, 0)
			bridge.on_error("b", "t", "m")
			helpers.assert_eq(#c.deferred, 0, "no policy, no window")
			helpers.assert_eq(bridge.init(), true)
		end)
	end)
end)

helpers.describe("error window (linux): opening", function()
	helpers.it("shows the page in the session's locale after the policy delay", function()
		with_bridge(function(bridge, c)
			bridge.init()
			bridge.on_error("a", "t", "m")
			helpers.assert_eq(c.deferred[1].delay, shared_document("diagnostics/data/error_policy.json").present_delay_ms)
			run(c)
			helpers.assert_eq(c.shown, { { "error_dialog", "de" } })
			helpers.assert_eq(#c.hidden, 0)
			helpers.assert_true(logged(c, "success: Error window opened."))
		end)
	end)

	helpers.it("replaces a left-over window by its own epoch", function()
		with_bridge(function(bridge, c)
			bridge.init()
			c.epoch = 9
			bridge.on_error("a", "t", "m")
			run(c)
			helpers.assert_eq(c.hidden, { { "error_dialog", 9 } })
			helpers.assert_eq(#c.shown, 1)
		end)
	end)

	helpers.it("gives up, and stays free, when the old window cannot be replaced", function()
		with_bridge(function(bridge, c)
			bridge.init()
			c.epoch, c.refuse_hide = 9, true
			bridge.on_error("a", "t", "m")
			run(c)
			helpers.assert_eq(#c.shown, 0)
			helpers.assert_true(logged(c, "error: The open error window could not be replaced."))
			bridge.on_error("b", "t", "m")
			helpers.assert_eq(#c.deferred, 1)
		end)
	end)

	helpers.it("announces a window that cannot open with the error's own text", function()
		with_bridge(function(bridge, c)
			bridge.init()
			c.on_show = function() return false end
			bridge.on_error("a", "t %s", "t boom")
			run(c)
			helpers.assert_eq(c.notified, { { "t boom", { title = "common.error_title", level = "error" } } })
			helpers.assert_true(logged(c, "warn: The error window could not open; the error was announced"))
		end)
	end)

	helpers.it("logs a raising opening and frees the policy", function()
		with_bridge(function(bridge, c)
			bridge.init()
			c.on_show = function() error("native boom") end
			bridge.on_error("a", "t", "m")
			run(c)
			helpers.assert_true(logged(c, "error: The error window could not open: "))
			helpers.assert_true(logged(c, "native boom"))
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
			bridge.on_error("b", "t", "m")
			helpers.assert_eq(#c.deferred, 1)
		end)
	end)

	helpers.it("frees the policy when the loop refuses the callback", function()
		with_bridge(function(bridge, c)
			bridge.init()
			local defer = bridge.defer
			bridge.defer = function() return false end
			bridge.on_error("a", "t", "m")
			helpers.assert_true(logged(c, "error: The error window could not be scheduled."))
			bridge.defer = defer
			bridge.on_error("b", "t", "m")
			helpers.assert_eq(#c.deferred, 1)
		end)
	end)
end)

helpers.describe("error window (linux): opening", function()
	helpers.it("spends the window budget on the injected clock", function()
		with_bridge(function(bridge, c)
			local policy = shared_document("diagnostics/data/error_policy.json")
			bridge.init()
			for index = 1, policy.max_dialogs do
				open(bridge, c, "m" .. index)
				bridge.on_message({ action = "close" }, {}, page(c))
				c.epoch = nil
			end
			bridge.on_error("late", "t", "m")
			helpers.assert_eq(#c.deferred, 0)
			c.now = policy.window_sec + 1
			bridge.on_error("late", "t", "m")
			helpers.assert_eq(#c.deferred, 1)
		end)
	end)

	helpers.it("defaults the clock to seconds and the deferral to the daemon's loop", function()
		local names = { "core.logger.engine.monotonic", "core.events.loop", BRIDGE }
		local saved, got = {}, nil
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		package.loaded[names[1]] = { now_ms = function() return 2500 end }
		package.loaded[names[2]] = { defer = function(fn, delay) got = { fn, delay }; return "queued" end }
		local ok, err = pcall(function()
			local bridge = helpers.load_module(BRIDGE)
			helpers.assert_eq(bridge.clock(), 2.5)
			local fn = function() end
			helpers.assert_eq(bridge.defer(fn, 7), "queued")
			helpers.assert_true(got[1] == fn and got[2] == 7)
			helpers.assert_eq(bridge.shutdown_requested(), false)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("error window (linux): page messages", function()
	helpers.it("warns and stays silent without a pending error or a window", function()
		with_bridge(function(bridge, c)
			bridge.init()
			helpers.assert_nil(bridge.on_message("ready", {}, page(c)))
			helpers.assert_true(logged(c, "warn: The error window asked for an error while none is pending."))
			helpers.assert_nil(bridge.on_message({ action = "close" }, {}, page(c)))
			helpers.assert_true(logged(c, "warn: An error window message arrived for a window that is gone."))
		end)
	end)

	helpers.it("builds the snapshot from the daemon state with the local configuration", function()
		with_bridge(function(bridge, c)
			bridge.init()
			local message = open(bridge, c)
			local call = c.snapshots[1]
			helpers.assert_true(call[1] == c.daemon)
			helpers.assert_eq({ call[2], call[3], call[4], call.n }, { false, false, true, 4 })
			helpers.assert_eq(message.module, "first")
			helpers.assert_eq(message.message, "it failed")
			helpers.assert_eq(message.log_path, "/logs/errors.log")
			helpers.assert_eq(message.more, 0)
		end)
	end)

	helpers.it("logs a report that cannot be built and answers nothing", function()
		with_bridge(function(bridge, c)
			bridge.init()
			c.on_snapshot = function() error("collector boom") end
			helpers.assert_nil(open(bridge, c))
			helpers.assert_true(logged(c, "error: The error report could not be built: "))
			helpers.assert_true(logged(c, "collector boom"))
		end)
	end)

	helpers.it("refuses a message that is not a page action", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			for _, payload in ipairs({ "copy", { action = "erase" }, { action = 3 }, {} }) do
				c.logs = {}
				helpers.assert_nil(bridge.on_message(payload, {}, page(c)))
				helpers.assert_eq(c.logs, { "warn: Refused an error window message that is not one of its actions." })
			end
			helpers.assert_eq(#c.performed, 0)
		end)
	end)

	helpers.it("answers an inline outcome and cancels the finished request", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			local result = { ok = true }
			c.perform = function(_, owner)
				owner.complete(result)
				owner.complete({ ok = false })
				return { cancel = function() c.cancels = c.cancels + 1 end }
			end
			helpers.assert_eq(bridge.on_message({ action = "copy" }, {}, page(c)),
				{ type = "action", action = "copy", ok = true, missing = false })
			helpers.assert_eq(c.cancels, 1)
			helpers.assert_eq(#c.pushed, 0)
			result = { ok = false, missing = true }
			helpers.assert_eq(bridge.on_message({ action = "open_log" }, {}, page(c)),
				{ type = "action", action = "open_log", ok = false, missing = true })
		end)
	end)
end)

helpers.describe("error window (linux): page messages", function()
	helpers.it("pushes a later outcome once and keeps its request cancellable", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			helpers.assert_nil(bridge.on_message({ action = "report" }, {}, page(c)))
			helpers.assert_eq(c.cancels, 0, "a running request is retained")
			local owner = c.owner
			owner.complete({ ok = true })
			owner.complete({ ok = false })
			helpers.assert_eq(#c.pushed, 1)
			helpers.assert_eq(c.pushed[1][1], "error_dialog")
			local prefix, suffix = "if(window.receiveErrorDialog)window.receiveErrorDialog(", ")"
			local js = c.pushed[1][2]
			helpers.assert_eq(js:sub(1, #prefix), prefix)
			helpers.assert_eq(require("core.text.engine.json").decode(js:sub(#prefix + 1, -#suffix - 1)),
				{ type = "action", action = "report", ok = true, missing = false })
			bridge.on_message({ action = "close" }, {}, page(c))
			helpers.assert_eq(c.cancels, 0, "a completed request is no longer held")
		end)
	end)

	helpers.it("cancels a running request when the next action or close retires it", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			bridge.on_message({ action = "report" }, {}, page(c))
			bridge.on_message({ action = "copy" }, {}, page(c))
			helpers.assert_eq(c.cancels, 1)
			bridge.on_message({ action = "close" }, {}, page(c))
			helpers.assert_eq(c.cancels, 2)
		end)
	end)

	helpers.it("logs a message that cannot be encoded instead of pushing it", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			bridge.on_message({ action = "report" }, {}, page(c))
			local Json = require("core.text.engine.json")
			local encode = Json.encode
			Json.encode = function() error("unencodable") end
			local ok, err = pcall(c.owner.complete, { ok = true })
			Json.encode = encode
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#c.pushed, 0)
			helpers.assert_true(logged(c, "error: An error window message could not be encoded: "))
		end)
	end)

	helpers.it("answers a raising action as a failure of that action", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			c.perform = function() error("sink boom") end
			helpers.assert_eq(bridge.on_message({ action = "copy" }, {}, page(c)),
				{ type = "action", action = "copy", ok = false })
			helpers.assert_true(logged(c, "error: The error window action 'copy' failed: "))
		end)
	end)

	helpers.it("closes without a routed context and frees the policy", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			helpers.assert_nil(bridge.on_message({ action = "close" }, {}, nil))
			helpers.assert_true(logged(c, "info: Error window closed."))
			helpers.assert_nil(bridge.on_message({ action = "copy" }, {}, page(c)))
			helpers.assert_eq(#c.performed, 0)
		end)
	end)
end)

helpers.describe("error window (linux): page messages", function()
	helpers.it("warns when its close is refused", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			bridge.on_message({ action = "close" }, {}, { epoch = c.epoch, close_owned_window = function() return false end })
			helpers.assert_true(logged(c, "warn: Error window close was refused; its report remains available."))
		end)
	end)

	helpers.it("settles on the close box only for the current or an unknown epoch", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c)
			bridge.on_window_closed(c.epoch - 1)
			bridge.on_message({ action = "copy" }, {}, page(c))
			helpers.assert_eq(#c.performed, 1, "a stale close box changes nothing")
			bridge.on_window_closed(nil)
			helpers.assert_nil(bridge.on_message({ action = "copy" }, {}, page(c)))
			helpers.assert_eq(#c.performed, 1)
		end)
	end)

	helpers.it("counts the next window's folded errors from zero", function()
		with_bridge(function(bridge, c)
			bridge.init()
			open(bridge, c, "a")
			bridge.on_error("b", "t", "m")
			bridge.on_message({ action = "close" }, {}, page(c))
			c.epoch = nil
			helpers.assert_eq(open(bridge, c, "c").more, 0)
		end)
	end)

	helpers.it("answers the manager's windowless delivery itself", function()
		with_bridge(function(bridge)
			helpers.assert_eq(bridge.bridge_name, "error_dialog")
			helpers.assert_eq(bridge.on_window_unavailable({ app_name = "error_dialog" }), true)
		end)
	end)
end)
