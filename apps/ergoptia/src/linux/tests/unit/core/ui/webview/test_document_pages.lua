--- tests/unit/core/ui/webview/test_document_pages.lua

--- ==============================================================================
--- MODULE: Pages That Must Prove Which Document They Are
--- DESCRIPTION:
--- The versions, download, model and personal-information pages are written to
--- long after they open. Each load proves itself to its host (a nonce it
--- reads, a challenge it returns) before anything reaches its bridge or is
--- written into it, and the proof ends with that load. A load that never
--- proves itself is announced once, and its timer is closed before the manager
--- calls itself stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP, BRIDGE = "changelog", "changelog_bridge"

--- Opens the page with a daemon that is running, not paused.
--- @param manager table
--- @param native table
--- @param handler table|nil
--- @return table bridge
local function open(manager, native, handler)
	native.state = native.state or { is_paused = function() return native.paused == true end }
	manager.set_daemon_state(native.state)
	local bridge = Double.bridge(native, APP, handler)
	helpers.assert_eq(manager.show(APP, "fr"), true)
	return bridge
end

--- Every script given to WebKit.
--- @param native table
--- @return string[]
local function scripts(native)
	local found = {}
	for _, call in ipairs(Double.calls(native, "view.run_javascript")) do found[#found + 1] = call.args[1] end
	return found
end

--- A list of page arguments as the host writes them.
--- @param metadata table
--- @return string
local function arguments(metadata)
	return require("core.text.engine.json").encode({ BRIDGE, metadata.generation, metadata.token, metadata.page_nonce })
end

--- The script a leased write is wrapped in.
--- @param metadata table
--- @param code string
--- @return string
local function owned(metadata, code)
	return "if(typeof runLinuxOwnedDocumentEffect==='function')runLinuxOwnedDocumentEffect.apply(null,"
		.. arguments(metadata) .. ".concat([function(){" .. code .. "}]));"
end

helpers.describe("a document page's proof (Linux)", function()

	helpers.it("is a nonce read, a challenge, a confirmation, then its first ready", function()
		Double.with(nil, function(manager, native)
			local bridge = open(manager, native)
			local metadata = Double.challenge(native, APP)
			helpers.assert_eq(scripts(native), {
				"typeof getLinuxDocumentNonce==='function'?getLinuxDocumentNonce(\"" .. BRIDGE .. "\"):null",
				"if(typeof initializeLinuxDocumentBridge==='function')initializeLinuxDocumentBridge.apply(null,"
					.. arguments(metadata) .. ");",
			})
			for _, call in ipairs(Double.calls(native, "view.run_javascript")) do
				helpers.assert_eq(call.n, call.args[3] and 3 or 4)
			end
			helpers.assert_eq(native.timers[1].deadline, native.now
				+ require("core.timing.engine.timings").ms("ui", "document_initialization_ack_timeout_ms"))
			Double.post(native, APP, { __ergopti_document = metadata, payload = "ready" })
			helpers.assert_eq(#bridge.messages, 0, "ready before the challenge came back")
			Double.post(native, APP, { __ergopti_document_ack = metadata })
			helpers.assert_eq(#bridge.messages, 0, "a proof is no message")
			helpers.assert_eq(scripts(native)[3],
				"if(typeof confirmLinuxDocumentBridge==='function')confirmLinuxDocumentBridge.apply(null," .. arguments(metadata) .. ");")
			helpers.assert_nil(manager.capture_document_owner(APP), "not before it is ready")
			Double.post(native, APP, { __ergopti_document = metadata, payload = "ready" })
			helpers.assert_eq(bridge.messages[1].payload, "ready", "the bridge reads the message, not its envelope")
			local lease = manager.capture_document_owner(APP)
			helpers.assert_eq(type(lease), "table")
			helpers.assert_true(rawequal(bridge.messages[1].context.document_owner, lease))
		end)
	end)

	helpers.it("lets through only its own messages, from its own window", function()
		Double.with(nil, function(manager, native)
			local bridge = open(manager, native)
			local metadata = Double.admit(native, APP)
			local epoch = manager.current_epoch(APP)
			local foreign = { generation = metadata.generation, token = metadata.token, page_nonce = string.rep("b", 36) }
			for label, message in pairs({
				["words"] = "ready", ["a number"] = 3, ["no proof"] = { payload = "save" }, ["another page's proof"] = { __ergopti_document = foreign, payload = "save" },
			}) do
				helpers.assert_nil(manager.route_message(APP, BRIDGE, message, epoch), label)
			end
			helpers.assert_nil(manager.route_message(APP, BRIDGE, { __ergopti_document = metadata, payload = "save" }),
				"a message that names no window")
			helpers.assert_eq(#bridge.messages, 1, "only its ready went through")
			bridge.answer = function() return "word" end
			local result, lease = manager.route_message(APP, BRIDGE, { __ergopti_document = metadata, payload = { n = 1 } }, epoch)
			helpers.assert_eq(result, "word")
			helpers.assert_eq(bridge.messages[2].payload, { n = 1 })
			helpers.assert_true(rawequal(lease, manager.capture_document_owner(APP)), "the answer goes back under its proof")
		end)
	end)

end)

helpers.describe("what a document proof lets through (Linux)", function()

	helpers.it("is asked of every page written to later", function()
		for _, app in ipairs({ "changelog", "download_window", "model_browser", "personal_info_editor" }) do
			Double.with(nil, function(manager, native)
				local bridge = Double.bridge(native, app)
				helpers.assert_eq(manager.show(app, "fr"), true)
				manager.route_message(app, bridge.bridge_name, "ready", manager.current_epoch(app))
				helpers.assert_eq(#bridge.messages, 0, app .. " proved nothing yet")
				manager.hide(app)
				local answered, result = pcall(manager.route_message, app, bridge.bridge_name, { payload = "ready" })
				helpers.assert_eq({ answered, result, #bridge.messages }, { true, nil, 0 }, app .. " has no window")
			end)
		end
	end)

	helpers.it("covers the answer and every write until the page loads again", function()
		Double.with(nil, function(manager, native)
			local bridge = open(manager, native)
			helpers.assert_eq(manager.eval_js(APP, "init()"), false, "nothing is written before the proof")
			local metadata = Double.admit(native, APP)
			bridge.answer = function() return "word" end
			Double.post(native, APP, { __ergopti_document = metadata, payload = "save" })
			local reply = "if(window.__hostBridgeResponse)window.__hostBridgeResponse('" .. BRIDGE .. "',true,'"
				.. require("core.lifecycle.engine.compat.base64").encode('"word"') .. "')"
			helpers.assert_eq(scripts(native)[4], owned(metadata, reply))
			helpers.assert_eq(manager.eval_js(APP, "init()"), true)
			helpers.assert_eq(scripts(native)[5], owned(metadata, "init()"))
			local calls = Double.calls(native, "view.run_javascript")
			helpers.assert_eq(calls[5].n, 4)

			local lease = manager.capture_document_owner(APP)
			for label, bad in pairs({ ["no script"] = "", ["not a script"] = 3 }) do
				helpers.assert_eq(manager.eval_owned_js(APP, lease, bad), false, label)
			end
			helpers.assert_eq(manager.eval_owned_js("ergotype", lease, "init()"), false, "a page without a proof")
			helpers.assert_eq(manager.eval_owned_js(APP, {}, "init()"), false, "somebody else's proof")
			helpers.assert_eq(#scripts(native), 5)
			native.on["view.run_javascript"] = function() error("refused") end
			helpers.assert_eq(manager.eval_owned_js(APP, lease, "init()"), false)
			native.on["view.run_javascript"] = function() native.views[1].on_load_changed(native.views[1], "STARTED") end
			helpers.assert_eq(manager.eval_owned_js(APP, lease, "init()"), false, "it loaded again under the write")
			native.on = {}
			helpers.assert_eq(manager.eval_owned_js(APP, lease, "init()"), false)
			helpers.assert_eq({ manager.document_owner_current(lease), manager.document_owner_retained(lease) }, { false, false })
		end)
	end)

end)

helpers.describe("how long a document proof lasts (Linux)", function()

	helpers.it("is current while the page is, and retained while a load is only announced", function()
		Double.with(nil, function(manager, native)
			open(manager, native)
			Double.bridge(native, "model_browser")
			manager.show("model_browser", "fr")
			local other = Double.admit(native, "model_browser")
			helpers.assert_eq(type(other), "table")
			helpers.assert_nil(manager.capture_document_owner(APP), "one page's proof is not another's")
			local lease = manager.capture_document_owner("model_browser")
			for _, value in ipairs({ "lease", 3, false, {} }) do
				helpers.assert_eq(manager.document_owner_current(value), false)
				helpers.assert_eq(manager.document_owner_retained(value), false)
			end
			helpers.assert_eq(manager.document_owner_current(nil), false)
			helpers.assert_eq(manager.document_owner_retained(nil), false)
			helpers.assert_eq({ manager.document_owner_current(lease), manager.document_owner_retained(lease) }, { true, true })
			native.views[2].is_loading = true
			helpers.assert_eq({ manager.document_owner_current(lease), manager.document_owner_retained(lease) }, { false, true })
			native.views[2].is_loading = false
			native.views[2].uri = "file:///elsewhere"
			helpers.assert_eq(manager.document_owner_current(lease), false, "another address")
			native.views[2].uri = "file:///"
			manager.hide("model_browser")
			helpers.assert_eq({ manager.document_owner_current(lease), manager.document_owner_retained(lease) }, { false, false })
			helpers.assert_eq(manager.is_visible(APP), true)
		end)
	end)

	helpers.it("ends an answer, and a close, asked by the load before", function()
		Double.with(nil, function(manager, native)
			local view
			local bridge = open(manager, native)
			view = native.views[1]
			local metadata = Double.admit(native, APP)
			local close = bridge.messages[1].context.close_owned_window
			local before = #scripts(native)
			bridge.answer = function() view.on_load_changed(view, "STARTED"); return "word" end
			helpers.assert_nil(manager.route_message(APP, BRIDGE,
				{ __ergopti_document = metadata, payload = "save" }, manager.current_epoch(APP)))
			helpers.assert_eq(#scripts(native), before)
			helpers.assert_eq(close(), false, "the page that asked is gone")
			helpers.assert_eq(manager.is_visible(APP), true)
			bridge.answer = nil
			Double.admit(native, APP)
			helpers.assert_eq(bridge.messages[#bridge.messages].context.close_owned_window(), true)
			helpers.assert_nil(manager.current_epoch(APP))
		end)
	end)
end)

helpers.describe("how a document proof ends and starts again (Linux)", function()

	helpers.it("ends as its window starts to close, and an old window ends no newer proof", function()
		Double.with(nil, function(manager, native)
			open(manager, native)
			Double.admit(native, APP)
			local lease, retained = manager.capture_document_owner(APP), nil
			native.on["view.destroy"] = function() retained = manager.document_owner_retained(lease) end
			helpers.assert_eq(manager.hide(APP), true)
			helpers.assert_eq(retained, false)
			native.on = {}
			open(manager, native)
			Double.admit(native, APP)
			lease = manager.capture_document_owner(APP)
			native.views[1].on_destroy()
			native.views[1].on_web_process_terminated()
			native.windows[1].on_destroy()
			helpers.assert_eq(manager.document_owner_current(lease), true)
		end)
	end)

	helpers.it("starts again with each load, by either spelling of WebKit's events", function()
		Double.with(nil, function(manager, native)
			open(manager, native)
			local view = native.views[1]
			for index, events in ipairs({ { 0, 3 }, { "STARTED", "FINISHED" } }) do
				view.is_loading = true
				view.on_load_changed(view, events[1])
				helpers.assert_eq(#native.timers, index, "a load begins its proof")
				view.is_loading = false
				view.on_load_changed(view, "COMMITTED")
				view.on_load_changed(view, 2)
				helpers.assert_eq(#scripts(native), index - 1, "nothing is asked before it is loaded")
				view.on_load_changed(view, events[2])
				helpers.assert_eq(#scripts(native), index)
			end
			manager.hide(APP)
			view.on_load_changed(view, "STARTED")
			helpers.assert_eq(#native.timers, 2, "a closed window proves nothing")
		end)
	end)

end)

helpers.describe("a proof that comes too late (Linux)", function()

	helpers.it("ignores a nonce that comes after the window is gone", function()
		Double.with(nil, function(manager, native)
			open(manager, native)
			local view = native.views[1]
			view.on_load_changed(view, "STARTED")
			view.on_load_changed(view, "FINISHED")
			local answer = Double.calls(native, "view.run_javascript")[1].args[3]
			manager.hide(APP)
			local read = 0
			view.run_javascript_finish = function() read = read + 1 end
			answer(view, Double.PAGE_NONCE)
			helpers.assert_eq(read, 0, "a closed window's result is not read")
			helpers.assert_eq(#scripts(native), 1, "no challenge is sent")
		end)
	end)

end)

--- What the notice says, translated.
--- @return table[]
local function announced()
	local I18n = require("core.i18n.engine.i18n")
	return { { message = I18n.get("error_dialog.intro"), options = { title = I18n.get("error_dialog.heading"), level = "error" } } }
end

helpers.describe("a document page that never proves itself (Linux)", function()

	helpers.it("is announced once, by its timer or by the windows' idle handler", function()
		for label, expire in pairs({
			["timer"] = function(native) native.timers[1].expired() end,
			["idle handler"] = function(native)
				native.idles[1]()
				helpers.assert_eq(#native.notices, 0, "it still has time")
				native.now = native.timers[1].deadline
				native.idles[1]()
				native.idles[1]()
			end,
			["an unreadable nonce"] = function(native)
				local view = native.views[1]
				view.run_javascript_finish = function() error("no result") end
				view.on_load_changed(view, "FINISHED")
				local asked = Double.calls(native, "view.run_javascript")
				asked[1].args[3](view, Double.PAGE_NONCE)
			end,
		}) do
			Double.with(nil, function(manager, native)
				open(manager, native)
				native.views[1].on_load_changed(native.views[1], "STARTED")
				expire(native)
				helpers.assert_eq(native.notices, announced(), label)
				helpers.assert_eq(#Double.logged(native, "error"), 1, label)
			end)
		end
	end)

end)

helpers.describe("who hears of an unproven document (Linux)", function()

	helpers.it("is announced only by a running daemon that is still the same", function()
		local I18n = require("core.i18n.engine.i18n")
		local real_get = I18n.get
		local function wording(key, value)
			return function() I18n.get = function(asked) if asked == key then return value end return real_get(asked) end end
		end
		local cases = {
			{ "paused", function(native) native.paused = true end },
			{ "pause unknown", function(native) native.state.is_paused = nil end },
			{ "pause unreadable", function(native) native.state.is_paused = function() error("no") end end },
			{ "pause unclear", function(native) native.state.is_paused = function() return nil end end },
			{ "no notifier", function() package.loaded["platform.focus.application_notifier"] = {} end },
			{ "another daemon state meanwhile", function(native)
				native.before_notice = function() native.manager.set_daemon_state({ is_paused = function() return false end }) end
			end },
			{ "another pause check meanwhile", function(native)
				native.before_notice = function() native.state.is_paused = function() return false end end
			end },
			{ "paused meanwhile", function(native) native.before_notice = function() native.paused = true end end },
			{ "closed meanwhile", function(native) native.before_notice = function() native.manager.hide(APP) end end },
			{ "loaded again meanwhile", function(native)
				native.before_notice = function() native.views[1].on_load_changed(native.views[1], "STARTED") end
			end },
			{ "state replaced by the pause check", function(native)
				native.state.is_paused = function() native.manager.set_daemon_state({}); return false end
			end },
			{ "closed by the pause check", function(native)
				native.state.is_paused = function() native.manager.hide(APP); return false end
			end },
			{ "no heading", wording("error_dialog.heading", nil) }, { "an empty heading", wording("error_dialog.heading", "") },
			{ "an untranslated heading", wording("error_dialog.heading", "error_dialog.heading") },
			{ "no words", wording("error_dialog.intro", 3) }, { "empty words", wording("error_dialog.intro", "") },
			{ "untranslated words", wording("error_dialog.intro", "error_dialog.intro") },
		}
		for _, case in ipairs(cases) do
			Double.with(nil, function(manager, native)
				open(manager, native)
				native.views[1].on_load_changed(native.views[1], "STARTED")
				case[2](native)
				local before_notice, pause, asked = native.before_notice, native.state.is_paused, 0
				if before_notice then
					native.state.is_paused = function() asked = asked + 1; return pause() end
					native.before_notice = function() before_notice(); asked = 0 end
				end
				local ok, failure = pcall(native.timers[1].expired)
				I18n.get = real_get
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(#native.notices, 0, case[1])
				helpers.assert_eq(asked, case[1] == "paused meanwhile" and 1 or 0, case[1] .. ": the old pause check is over")
			end)
		end
	end)

end)

helpers.describe("a document page without its window (Linux)", function()

	helpers.it("lost while its window opens is announced, unless a later window took over", function()
		for _, later in ipairs({ false, true }) do
			Double.with(nil, function(manager, native)
				native.state = { is_paused = function() return false end }
				manager.set_daemon_state(native.state)
				Double.bridge(native, APP, { on_window_closed = function()
					if later then Double.bridge(native, "ergotype"); manager.show("ergotype", "fr") end
				end })
				native.on["window.present"] = function()
					native.on = {}
					native.windows[1]:destroy()
				end
				helpers.assert_eq(manager.show(APP, "fr"), false)
				helpers.assert_eq(native.notices, later and {} or announced())
			end)
		end
		Double.with(nil, function(manager, native)
			manager.set_daemon_state({ is_paused = function() return false end })
			for _, app in ipairs({ APP, "ergotype" }) do
				Double.bridge(native, app)
				native.on["window.present"] = function() native.windows[#native.windows]:destroy() end
				native.on["signal.disconnect"] = function() return false end
				helpers.assert_eq(manager.show(app, "fr"), false)
				helpers.assert_eq(native.notices, announced(), app .. ": only the document, even still closing")
			end
		end)
	end)

	helpers.it("has no window at all without a precise clock, the load signal or a page of its own", function()
		local function without_clock(native) native.no_hires = true end
		local function without_signal(native)
			native.on["WebKit2.WebView"] = function()
				setmetatable(native.views[1], { __newindex = function(self, key, value)
					if key == "on_load_changed" then error("refused") end
					rawset(self, key, value)
				end })
			end
		end
		for label, arrange in pairs({ ["clock"] = without_clock, ["signal"] = without_signal }) do
			Double.with(nil, function(manager, native)
				arrange(native)
				local detail
				Double.bridge(native, APP, { on_window_unavailable = function(info) detail = info.detail; return true end })
				helpers.assert_eq(manager.show(APP, "fr"), false, label)
				helpers.assert_eq(detail, "document admission unavailable", label)
				local errors = Double.logged(native, "error")
				helpers.assert_eq(#errors, label == "clock" and 1 or 0, label)
				if errors[1] then helpers.assert_true(errors[1]:find("monotonic clock", 1, true) ~= nil, errors[1]) end
				helpers.assert_eq(#Double.calls(native, "view.load_html"), 0, label)
				helpers.assert_eq(manager.open_app_names(), {}, label .. ": no document is left registered")
				helpers.assert_eq(manager.shutdown(), true, label)
			end)
		end
		Double.with(nil, function(manager, native)
			local created, detail = manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
			helpers.assert_eq({ created, detail }, { false, "document window replaced during initialization" })
			helpers.assert_eq(#Double.calls(native, "view.load_html"), 0)
		end)
	end)

end)

helpers.describe("a document page's timer (Linux)", function()

	helpers.it("is closed before the manager is stopped, and the loop stays awake for it", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open(manager, native)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			helpers.assert_eq(manager.hide(APP), true, "the window itself is closed")
			helpers.assert_eq(native.idles[1](), true, "a timer is still closing")
			helpers.assert_eq(manager.shutdown(), false)
			native.timers[1]:acknowledge()
			helpers.assert_eq(native.idles[1](), false)
			helpers.assert_eq(manager.shutdown(), true)
		end)
	end)

	helpers.it("is closed after everything the window gives back, whoever ended the window", function()
		for label, finish in pairs({
			["asked"] = function(manager) manager.hide(APP) end, ["view"] = function(_, native) native.views[1]:destroy() end,
			["window"] = function(_, native) native.windows[1]:destroy() end,
			["web process"] = function(_, native) native.views[1].on_web_process_terminated() end,
		}) do
			Double.with(nil, function(manager, native)
				open(manager, native)
				native.views[1].on_load_changed(native.views[1], "STARTED")
				finish(manager, native)
				local names = Double.names(native)
				helpers.assert_eq(names[#names], "timer.cancel", label)
				helpers.assert_eq(#Double.calls(native, "timer.cancel"), 1, label)
			end)
		end
	end)

	helpers.it("that stayed open is closed again by the next stop, one stop at a time", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open(manager, native)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			local nested
			native.on["timer.cancel"] = function()
				if nested == nil then nested = true; nested = manager.shutdown() end
			end
			helpers.assert_eq(manager.hide(APP), true)
			helpers.assert_eq(nested, false)
			local asked = #Double.calls(native, "timer.cancel")
			native.hold_timers = false
			helpers.assert_eq(manager.shutdown(), true, "the timer closes this time")
			helpers.assert_eq(#Double.calls(native, "timer.cancel"), asked + 1)
		end)
	end)

	helpers.it("found closed by the idle handler is forgotten", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open(manager, native)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			manager.hide(APP)
			-- Closed without its listeners being told, as a lost callback would leave it
			native.timers[1].settled = true
			helpers.assert_eq(native.idles[1](), false)
			helpers.assert_eq(manager.shutdown(), true)
		end)
	end)

end)
