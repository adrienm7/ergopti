--- tests/unit/core/ui/webview/window/test_window_journal.lua

--- ==============================================================================
--- MODULE: What The Journal Keeps Of A Window
--- DESCRIPTION:
--- A window that did not open, or opened slowly, is explained from the user's
--- journal alone. Every request, refusal and end of a window therefore leaves
--- its entry at its level: an ERROR opens the error window, a WARN does not,
--- and a DEBUG entry is only for a developer. The wording is free; the
--- levels, their order and the page they name are not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

-- The entries of the manager alone: the modules it calls keep their own
local MANAGER = "core.ui.ui.webview_manager"
local APP, BRIDGE = "ergotype", "ergotype_bridge"

--- The levels written while a step runs.
--- @param native table
--- @param step function
--- @return string levels Space-separated, in order.
--- @return string text Every entry's words.
local function written(native, step)
	local first = #native.log + 1
	step()
	local levels, words = {}, {}
	for index = first, #native.log do
		if native.log[index].source == MANAGER then
			levels[#levels + 1], words[#words + 1] = native.log[index].level, native.log[index].text
		end
	end
	return table.concat(levels, " "), table.concat(words, "\n")
end

--- Runs steps in turn and compares what each one wrote.
--- @param native table
--- @param steps table[] { label, function, expected levels, a word every step's entries hold }
local function follow(native, steps)
	for _, step in ipairs(steps) do
		local levels, words = written(native, step[2])
		helpers.assert_eq(levels, step[3], step[1])
		if step[4] then helpers.assert_true(words:find(step[4], 1, true) ~= nil, step[1] .. ": " .. words) end
	end
end

helpers.describe("the journal of a window (Linux)", function()

	helpers.it("follows its life", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			local window, view
			follow(native, {
				{ "raised before it exists", function() manager._focus_gtk_window(APP) end, "debug", APP },
				{ "retitled before it exists", function() manager.set_title(APP, "x") end, "debug", APP },
				{ "written to before it exists", function() manager.eval_js(APP, "init()") end, "debug", APP },
				{ "opened", function()
					native.on["window.present"] = function()
						native.on = {}
						helpers.assert_eq(written(native, function() manager.show(APP, "fr") end), "", "asked again while opening")
					end
					manager.show(APP, "fr")
				end, "debug success info", "1100x860" },
				{ "asked again", function() manager.show(APP, "fr") end, "debug debug debug", APP },
				{ "written to", function() manager.eval_js(APP, "init()") end, "debug", "6" },
				{ "toggled when covered", function() manager.toggle(APP) end, "debug debug debug", APP },
				{ "a message of an older window", function() manager.route_message(APP, BRIDGE, "ready", 99) end, "debug", "99" },
				{ "a message of another page", function() manager.route_message(APP, "prompt_bridge", "ready") end, "warn", "prompt_bridge" },
				{ "toggled in front", function()
					window, view = native.windows[1], native.views[1]
					window.is_active = true
					manager.toggle(APP)
				end, "debug debug info", APP },
				{ "toggled when closed", function() manager.toggle(APP) end, "debug debug success info", APP },
				{ "closed by its button", function() native.windows[2].on_delete_event() end, "debug debug info", APP },
				{ "an old window's button", function() window.on_delete_event() end, "debug", APP },
				{ "its page loaded", function() view.on_load_changed(view, "FINISHED") end, "info", APP },
			})
		end)
	end)

	helpers.it("names what refused it", function()
		local steps = {
			{ "the page channel", function(native) native.on["ucm.register"] = function() return false end end, "error" },
			{ "its signal", function(native) native.on["ucm.connect"] = function() return 0 end end, "error" },
			{ "the event loop", function(native) native.refuse_pump = true end, "success error" },
			{ "a raising constructor", function(native) native.on["WebKit2.WebView"] = function() error("private") end end, "" },
		}
		for _, step in ipairs(steps) do
			Double.with(nil, function(manager, native)
				step[2](native)
				follow(native, { { step[1], function()
					manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
				end, step[3] } })
			end)
		end
		Double.with(nil, function(manager, native)
			follow(native, { { "no bridge", function() manager._create_gtk_window(APP, "<html/>", nil) end, "error", APP } })
			manager._destroy_gtk_window(APP)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			native.on["window.destroy"] = function() return false end
			native.on["view.destroy"] = function()
				helpers.assert_eq(written(native, function() manager.show(APP, "fr") end), "", "asked again while closing")
			end
			follow(native, { { "a refused close", function() manager.hide(APP) end, "error", APP } })
		end)
	end)

	helpers.it("names a page or a bridge that does not exist", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP, { on_message = 3 })
			follow(native, {
				{ "no such page", function() manager.open_app("unknown") end, "warn", "unknown" },
				{ "a bridge that receives nothing", function() manager.open_app(APP) end, "warn", manager._bridge_module_for_test(APP) },
				{ "a message for it", function() manager.route_message(APP, BRIDGE, "ready") end, "warn warn", APP },
				{ "a daemon state", function() manager.set_daemon_state({}) end, "debug" },
			})
		end)
	end)
end)

helpers.describe("the journal of a window that ends or cannot open (Linux)", function()

	helpers.it("tells a stale input release from a failed one", function()
		Double.with(nil, function(manager, native)
			local answer = function() return false end
			manager.set_daemon_state({ input_capture_gate = { release = function() return answer() end } })
			follow(native, {
				{ "stale", function() manager._release_app_ownership(APP, 1) end, "debug", APP },
				{ "failed", function()
					answer = function() error("private") end
					manager._release_app_ownership(APP, 1)
				end, "error", APP },
				{ "done", function()
					answer = function() return true end
					helpers.assert_eq(manager._release_app_ownership(APP, 1), true)
				end, "" },
			})
		end)
	end)

	helpers.it("tells an ended web process from a stop, and a reading choice from its failure", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			local Restarter = require("updater.engine.restarter")
			local requested = Restarter.own_stop_requested
			Restarter.own_stop_requested = function() return true end
			local ok, failure = pcall(follow, native, {
				{ "our own stop", function() native.views[1].on_web_process_terminated() end, "debug info info", APP },
				{ "reading choices", function() manager.push_reading_preferences() end, "info", "0" },
			})
			Restarter.own_stop_requested = requested
			if not ok then error(failure, 0) end
			follow(native, { { "the manager's stop", manager.shutdown, "info" } })
		end)
	end)

	helpers.it("says at start whether windows can open, and why not", function()
		local cases = {
			{ nil, "success info", "true" }, { false, "debug info", "false" },
			{ setmetatable({}, { __index = function() error("no typelib") end }), "debug info", "false" },
			{ { WebKit2 = {}, require = function()
				return { Display = { get_default = function() return nil end } }
			end }, "debug info", "false" },
		}
		for index = 1, 4 do
			local lgi, levels, state = cases[index][1], cases[index][2], cases[index][3]
			Double.with({ lgi = lgi }, function(_, native)
				local found = {}
				for _, line in ipairs(native.log) do
					if line.source == MANAGER then found[#found + 1] = line.level end
				end
				helpers.assert_eq(table.concat(found, " "), levels, "start " .. index)
				helpers.assert_true(native.log[#native.log].text:find(state, 1, true) ~= nil)
			end)
		end
	end)

end)
