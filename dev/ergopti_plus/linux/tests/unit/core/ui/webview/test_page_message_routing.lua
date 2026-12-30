--- tests/unit/core/ui/webview/test_page_message_routing.lua

--- ==============================================================================
--- MODULE: Page Messages, Replies And Pushes
--- DESCRIPTION:
--- What a page posts reaches its own bridge as a Lua value, with the daemon
--- state and the identity of the window it came from; the bridge's answer goes
--- back to that window; and the daemon can push a script into an open page.
--- Nothing reaches a page, or a bridge, that is no longer the one addressed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")
local Json = require("core.text.engine.json")

local APP, BRIDGE = "metrics_typing", "metrics_typing_bridge"

--- A JavaScriptCore value of one kind.
--- @param kind string "string", "number", "boolean", "null", "undefined", "object" or "symbol".
--- @param value any What its conversion gives.
--- @return table
local function js(kind, value)
	local converted = {}
	for _, name in ipairs({ "string", "number", "boolean", "null", "undefined", "object" }) do
		converted["is_" .. name] = function() return name == kind end
	end
	-- Each conversion answers only for its own kind, as JavaScriptCore's text of a value differs from the value
	converted.to_string = function() return (kind == "string" or kind == "symbol") and value or "text of a " .. kind end
	converted.to_double = function() return kind == "number" and value or 0 end
	converted.to_boolean = function() return value end
	converted.to_json = function(_, indent) return indent == 0 and value or "null" end
	return converted
end

--- Opens the page under test.
--- @param native table
--- @param handler table|nil
--- @return table bridge
local function open(native, handler)
	local bridge = Double.bridge(native, APP, handler)
	helpers.assert_eq(native.manager.show(APP, "fr"), true)
	return bridge
end

--- Posts a message as the page's own script channel does.
--- @param native table
--- @param value table JavaScriptCore value.
--- @param index integer|nil Window number (default the first).
local function post(native, value, index)
	native.ucms[index or 1].receivers[BRIDGE](nil, { get_js_value = function() return value end })
end

--- The scripts a view was given.
--- @param native table
--- @return string[]
local function scripts(native)
	local found = {}
	for _, call in ipairs(Double.calls(native, "view.run_javascript")) do found[#found + 1] = call.args[1] end
	return found
end

helpers.describe("page messages (Linux)", function()

	helpers.it("reach the bridge as the value the page posted", function()
		Double.with(nil, function(_, native)
			local bridge = open(native)
			local cases = {
				{ "a word", js("string", "ready"), "ready" },
				{ "a number", js("number", 4.5), 4.5 },
				{ "yes", js("boolean", true), true },
				{ "no", js("boolean", false), false },
				{ "null", js("null"), nil },
				{ "undefined", js("undefined"), nil },
				{ "an object", js("object", '{"action":"save","n":[1,2]}'), { action = "save", n = { 1, 2 } } },
				{ "an object with no text", js("object", ""), nil },
				{ "an object that is not JSON", js("object", "{"), nil },
				{ "another kind", js("symbol", "Symbol(x)"), "Symbol(x)" },
				{ "a value that raises", { is_string = function() error("gone") end }, nil },
			}
			for index, case in ipairs(cases) do
				post(native, case[2])
				helpers.assert_eq(#bridge.messages, index, case[1] .. " is delivered")
				helpers.assert_eq(bridge.messages[index].payload, case[3], case[1])
			end
			post(native, nil)
			helpers.assert_eq(bridge.messages[#cases + 1].payload, nil, "no value at all")
			helpers.assert_eq(#Double.logged(native, "warn"), 1, "only the unreadable JSON is worth a warning")
		end)
	end)

	helpers.it("carry the daemon state and the window they came from", function()
		Double.with(nil, function(manager, native)
			local state = { engine = {} }
			manager.set_daemon_state(state)
			local bridge = open(native)
			post(native, js("string", "ready"))
			local message = bridge.messages[1]
			helpers.assert_true(rawequal(message.state, state))
			helpers.assert_eq(message.context.app_name, APP)
			helpers.assert_eq(message.context.epoch, manager.current_epoch(APP))
			helpers.assert_nil(message.context.document_owner, "an ordinary page holds no document lease")
			manager.set_daemon_state("not a state")
			helpers.assert_eq(manager.get_daemon_state(), {})
			manager.set_daemon_state(state)
			manager.route_message(APP, BRIDGE, "by hand")
			helpers.assert_eq(bridge.messages[2].context.epoch, manager.current_epoch(APP), "an unstamped message is the open page's")
		end)
	end)

	helpers.it("are answered in the page, as encoded JSON", function()
		Double.with(nil, function(_, native)
			local bridge = open(native)
			local answers = { { saved = true, text = "l'été" }, "word", false, 0 }
			for index, answer in ipairs(answers) do
				bridge.answer = function() return answer end
				post(native, js("string", "ready"))
				local call = Double.calls(native, "view.run_javascript")[index]
				local encoded = require("core.lifecycle.engine.compat.base64").encode(Json.encode(answer))
				helpers.assert_eq(call.args[1], "if(window.__hostBridgeResponse)window.__hostBridgeResponse('"
					.. BRIDGE .. "',true,'" .. encoded .. "')")
				helpers.assert_eq(call.n, 4, "WebKit's four arguments")
			end
			bridge.answer = function() return nil end
			post(native, js("string", "ready"))
			helpers.assert_eq(#scripts(native), #answers, "no answer sends nothing")
			native.manager._send_response_to_js_for_test(nil, BRIDGE, "word")
			helpers.assert_eq(#scripts(native), #answers, "no page to answer")
			native.manager._send_response_to_js_for_test(native.views[1], BRIDGE, nil)
			helpers.assert_eq(#scripts(native), #answers, "nothing to answer")
		end)
	end)

end)

helpers.describe("page messages that fail or come late (Linux)", function()

	helpers.it("survive an answer WebKit refuses", function()
		Double.with(nil, function(_, native)
			local bridge = open(native, { answer = function() return "word" end })
			native.on["view.run_javascript"] = function() error("private refusal") end
			post(native, js("string", "ready"))
			post(native, js("string", "again"))
			helpers.assert_eq(#bridge.messages, 2)
			helpers.assert_eq(#Double.logged(native, "error"), 0)
		end)
	end)

	helpers.it("that cannot be read are reported, never thrown into GTK", function()
		Double.with(nil, function(_, native)
			local bridge = open(native)
			native.ucms[1].receivers[BRIDGE](nil, { get_js_value = function() error("gone") end })
			helpers.assert_eq(#bridge.messages, 0)
			helpers.assert_eq(#Double.logged(native, "error"), 1)
		end)
	end)

	helpers.it("are answered only while their window is the open one", function()
		for _, change in ipairs({ "none", "closed", "replaced" }) do
			Double.with(nil, function(manager, native)
				open(native, { answer = function()
					if change ~= "none" then manager.hide(APP) end
					if change == "replaced" then manager.show(APP, "fr") end
					return "word"
				end })
				post(native, js("string", "ready"))
				helpers.assert_eq(#scripts(native), change == "none" and 1 or 0, change)
			end)
		end
	end)

end)

helpers.describe("the bridge a page message reaches (Linux)", function()

	helpers.it("of a page withdrawn while it opens are not answered", function()
		Double.with(nil, function(manager, native)
			local bridge = Double.bridge(native, APP, { answer = function() manager.hide(APP); return "word" end })
			native.on["window.present"] = function() post(native, js("string", "ready")) end
			helpers.assert_eq(manager.show(APP, "fr"), false)
			helpers.assert_eq({ #bridge.messages, #scripts(native) }, { 1, 0 })
		end)
	end)

	helpers.it("reach no bridge but the page's own", function()
		Double.with(nil, function(manager, native)
			local bridge = open(native)
			helpers.assert_nil(manager.route_message(APP, "prompt_bridge", "ready"))
			helpers.assert_nil(manager.route_message("unknown", nil, "ready"))
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready", manager.current_epoch(APP) + 1), "a later window")
			helpers.assert_eq(#bridge.messages, 0)
			bridge.answer = function() return "word" end
			helpers.assert_eq({ manager.route_message(APP, BRIDGE, "ready", manager.current_epoch(APP)) }, { "word" })
			bridge.answer = function() error("private detail") end
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready"), "a bridge that raises answers nothing")
			helpers.assert_eq(#Double.logged(native, "error"), 1)
		end)
	end)

	helpers.it("without a window go to the page's bridge, unless it is missing or another's", function()
		Double.with(nil, function(manager, native)
			local bridge = Double.bridge(native, APP, { answer = function() return "word" end })
			helpers.assert_eq(manager.route_message(APP, BRIDGE, "ready"), "word")
			helpers.assert_nil(bridge.messages[1].context.epoch)
			bridge.bridge_name = "prompt_bridge"
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready"), "another page's bridge")
			bridge.bridge_name, bridge.on_message = BRIDGE, nil
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready"), "a bridge without a receiver")
			helpers.assert_eq(#bridge.messages, 1)
		end)
	end)

	helpers.it("a bridge that lost its receiver answers nothing for its open window", function()
		Double.with(nil, function(manager, native)
			local bridge = open(native)
			bridge.on_message = nil
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready"))
			helpers.assert_eq(#Double.logged(native, "error"), 0, "it is refused, not called")
			bridge.on_message, bridge.bridge_name = function() return "word" end, "prompt_bridge"
			helpers.assert_nil(manager.route_message(APP, BRIDGE, "ready"), "a bridge that changed hands")
		end)
	end)

	helpers.it("let a page close its own window, and no later one", function()
		Double.with(nil, function(manager, native)
			local bridge = open(native)
			post(native, js("string", "ready"))
			local close = bridge.messages[1].context.close_owned_window
			native.on["view.destroy"] = function() return false end
			helpers.assert_eq(close(), false, "GTK kept the window: it is not closed")
			native.on = {}
			helpers.assert_eq(close(), true)
			helpers.assert_nil(manager.current_epoch(APP))
			helpers.assert_eq(close(), false, "it is closed already")
			manager.show(APP, "fr")
			helpers.assert_eq(close(), false, "the next window is not its own")
			helpers.assert_eq(manager.is_visible(APP), true)
			manager.route_message(APP, BRIDGE, "ready")
			helpers.assert_eq(bridge.messages[2].context.close_owned_window(), true)
			manager.route_message(APP, BRIDGE, "ready")
			helpers.assert_eq(bridge.messages[3].context.close_owned_window(), true, "nothing was open")
		end)
	end)

end)

helpers.describe("scripts pushed into a page (Linux)", function()

	helpers.it("reach the open window as WebKit takes them", function()
		Double.with(nil, function(manager, native)
			helpers.assert_eq(manager.eval_js(APP, "init()"), false, "no window yet")
			helpers.assert_nil(manager.webview_for(APP))
			open(native)
			helpers.assert_true(rawequal(manager.webview_for(APP), native.views[1]))
			helpers.assert_eq(manager.eval_js(APP, "init()"), true)
			local call = Double.calls(native, "view.run_javascript")[1]
			helpers.assert_eq({ call.args[1], call.n }, { "init()", 4 })
			for _, bad in ipairs({ { APP, "" }, { APP, 3 }, { 3, "init()" } }) do
				helpers.assert_eq(manager.eval_js(bad[1], bad[2]), false)
			end
			helpers.assert_eq(#Double.logged(native, "warn"), 3, "a script nobody could run is a caller's mistake")
			helpers.assert_eq(#scripts(native), 1)
			native.on["view.run_javascript"] = function() error("refused") end
			helpers.assert_eq(manager.eval_js(APP, "init()"), false)
			helpers.assert_eq(#Double.logged(native, "error"), 1)
		end)
	end)

	helpers.it("never reach a window whose view or channel is gone, closing or withdrawn", function()
		local function push_during(event, arrange)
			Double.with(nil, function(manager, native)
				local pushed
				local function push() if pushed == nil then pushed = manager.eval_js(APP, "init()") end end
				arrange(manager, native, push)
				helpers.assert_eq(pushed, false, event)
				helpers.assert_eq(#scripts(native), 0, event)
			end)
		end
		push_during("the view is being destroyed", function(manager, native, push)
			open(native)
			native.on["view.destroy"] = function() push() end
			manager.hide(APP)
		end)
		push_during("the view was destroyed on its own", function(_, native, push)
			open(native)
			native.on["signal.disconnect"] = function() push() end
			native.views[1]:destroy()
		end)
		push_during("the channel's signal is not connected yet", function(_, native, push)
			native.on["ucm.connect"] = function() push() end
			open(native)
		end)
		push_during("the channel was left registered by a failed close", function(manager, native, push)
			open(native)
			native.on["ucm.unregister"] = function() return false end
			manager.hide(APP)
			push()
		end)
		push_during("the window belongs to no page", function(manager, _, push)
			manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
			push()
			manager._destroy_gtk_window(APP)
		end)
		push_during("the page was withdrawn while opening", function(manager, native, push)
			Double.bridge(native, APP)
			native.on["window.present"] = function() manager.hide(APP); push() end
			manager.show(APP, "fr")
		end)
	end)

end)

helpers.describe("scripts pushed as pages open and choices change (Linux)", function()

	helpers.it("are pushed while the page is still opening", function()
		Double.with(nil, function(manager, native)
			local pushed
			native.on["window.present"] = function() pushed = manager.eval_js(APP, "init()") end
			open(native)
			helpers.assert_eq(pushed, true, "the ready answer of a page may precede show()'s return")
		end)
	end)

	helpers.it("carry the reading choices to every open window, sorted, each counted once", function()
		Double.with(nil, function(manager, native)
			helpers.assert_eq(manager.open_app_names(), {})
			helpers.assert_eq({ manager.push_reading_preferences() }, { 0 }, "no window is open")
			for _, app in ipairs({ "ergotype", "healthcheck", "action_picker", "changelog", "metrics_apps" }) do
				Double.bridge(native, app)
				manager.show(app, "fr")
			end
			helpers.assert_eq(manager.open_app_names(),
				{ "action_picker", "changelog", "ergotype", "healthcheck", "metrics_apps" })
			local reached, failure = manager.push_reading_preferences()
			helpers.assert_eq(reached, 4, "the changelog is not ready to be written to")
			helpers.assert_nil(failure)
			helpers.assert_eq(#scripts(native), 4)
		end)
	end)

	helpers.it("keep the font of the open windows when the chosen one cannot be read", function()
		Double.with(nil, function(manager, native)
			open(native)
			-- A private copy: the module keeps the fonts another case already read
			local restore = helpers.keep_loaded({ "core.ui.engine.webview.reading_preferences" })
			package.loaded["core.ui.engine.webview.reading_preferences"] = nil
			local Reading = require("core.ui.engine.webview.reading_preferences")
			local Reader = require("core.fs.engine.regular_file_reader")
			local read = Reader.read_source
			local asked = {}
			Reading.current = function() return { font = "hyperlegible", spacing = "default" } end
			Reader.read_source = function(path)
				asked[#asked + 1] = path
				return nil, "unreadable"
			end
			local ok, reached, failure = pcall(manager.push_reading_preferences)
			Reader.read_source = read
			restore()
			helpers.assert_true(ok, tostring(reached))
			helpers.assert_nil(reached)
			helpers.assert_eq(type(failure), "string", "the reason is given")
			helpers.assert_true(asked[1]:find("/_shared/ui/fonts/atkinson-hyperlegible/", 1, true) ~= nil, tostring(asked[1]))
			helpers.assert_eq(#Double.logged(native, "error"), 1)
			helpers.assert_eq(#scripts(native), 0)
		end)
	end)

end)
