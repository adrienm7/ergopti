--- tests/unit/hotstrings/ui/hotstring_editor/test_page_calls.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Page Calls (Linux)
--- DESCRIPTION:
--- What the bridge says to the page that sent a message: the alert and the
--- statistics copy's result reach that exact page only, however it is closed or
--- replaced while the call is being prepared.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.support.hotstrings.editor_bridge_world")

local function alert(w, context) return w.bridge.show_alert("m", context) end

helpers.describe("hotstring editor alert", function()
	helpers.it("calls the page's showAlert with the text, with or without an epoch", function()
		World.with(function(w)
			helpers.assert_eq(alert(w, w.context), true)
			helpers.assert_eq(w.bridge.show_alert(12, nil), true)
			helpers.assert_eq(alert(w, { app_name = "other" }), true, "no epoch names no page to recheck")
			helpers.assert_eq(w.page.scripts, {
				{ app = "hotstring_editor", script = 'if(window.showAlert)showAlert("m")' },
				{ app = "hotstring_editor", script = 'if(window.showAlert)showAlert("12")' },
				{ app = "hotstring_editor", script = 'if(window.showAlert)showAlert("m")' },
			})
		end)
	end)

	helpers.it("says nothing to a page that is not the sender's", function()
		World.with(function(w)
			local foreign = { { app_name = "other", epoch = 51 }, { app_name = "hotstring_editor", epoch = 50 } }
			for _, context in ipairs(foreign) do helpers.assert_eq(alert(w, context), false) end
			w.page.live = false
			helpers.assert_eq(alert(w, w.context), false)
			w.page.live = true
			w.page.on_current_epoch = function() error(51, 0) end
			helpers.assert_eq(alert(w, w.context), false, "a raising host admits nothing")
			w.page.on_current_epoch = nil
			w.page.on_page_current = function() error(true, 0) end
			helpers.assert_eq(alert(w, w.context), false)
			w.page.on_page_current = function() return "yes" end
			helpers.assert_eq(alert(w, w.context), false)
			helpers.assert_eq(#w.page.scripts, 0)
		end)
	end)

	helpers.it("needs both page questions from the manager", function()
		World.with(function(w)
			w.manager.current_epoch = nil
			helpers.assert_eq(alert(w, w.context), false)
		end)
		World.with(function(w)
			w.manager.page_current = nil
			helpers.assert_eq(alert(w, w.context), false)
			helpers.assert_eq(#w.page.scripts, 0)
		end)
	end)

	helpers.it("reports a manager that cannot evaluate", function()
		World.with(function(w)
			w.manager.eval_js = nil
			helpers.assert_eq(alert(w, w.context), false)
			helpers.assert_true(w.logged("error bridge.hsEditor m"))
		end)
	end)
end)

--- Each way the page or its manager changes while a check of it is running.
local DISRUPTIONS = {
	{ "the epoch moves before the first question", function(w)
		w.page.epoch = 52
	end },
	{ "the current epoch owner is replaced", function(w)
		w.page.on_page_current = function() w.manager.current_epoch = function() return 51 end; return true end
	end },
	{ "the page question owner is replaced", function(w)
		w.page.on_page_current = function() w.manager.page_current = function() return true end; return true end
	end },
	{ "the manager module is replaced during the reread", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			if reads == 2 then package.loaded["core.ui.ui.webview_manager"] = {} end
			return 51
		end
	end },
	{ "the current epoch owner is replaced during the reread", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			if reads == 2 then w.manager.current_epoch = function() return 51 end end
			return 51
		end
	end },
	{ "the page question owner is replaced during the reread", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			if reads == 2 then w.manager.page_current = function() return true end end
			return 51
		end
	end },
	{ "the first read raises and the next one would agree", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			if reads == 1 then error(51, 0) end
			return 51
		end
	end },
	{ "the first read finds another page", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			return reads == 1 and 52 or 51
		end
	end },
	{ "the reread finds another page", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			return reads == 1 and 51 or 52
		end
	end },
	{ "the reread raises", function(w)
		local reads = 0
		w.page.on_current_epoch = function()
			reads = reads + 1
			if reads == 2 then error(51, 0) end
			return 51
		end
	end },
}

helpers.describe("hotstring editor alert: a page changing under the check", function()
	for _, case in ipairs(DISRUPTIONS) do
		helpers.it("is not spoken to when " .. case[1], function()
			World.with(function(w)
				case[2](w)
				helpers.assert_eq(alert(w, w.context), false)
				helpers.assert_eq(#w.page.scripts, 0)
			end)
		end)
	end

	helpers.it("asks a replaced manager nothing more", function()
		World.with(function(w)
			local asked = 0
			w.page.on_current_epoch = function() asked = asked + 1; return 51 end
			package.loaded["core.ui.ui.webview_manager"] = w.manager
			w.page.on_page_current = function()
				w.manager.current_epoch = function() asked = asked + 100; return 51 end
				return true
			end
			helpers.assert_eq(alert(w, w.context), false)
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("encodes nothing for a page already gone", function()
		World.with(function(w)
			local encoded = 0
			package.loaded["core.text.engine.json"] = { encode = function() encoded = encoded + 1; return "1" end }
			w.page.live = false
			helpers.assert_eq(alert(w, w.context), false)
			helpers.assert_eq(encoded, 0)
		end)
	end)

	helpers.it("checks again after the text is encoded", function()
		World.with(function(w)
			local json = package.loaded["core.text.engine.json"]
			local function during(effect)
				package.loaded["core.text.engine.json"] = { encode = function(value) effect(); return Json.encode(value) end }
				local result = alert(w, w.context)
				package.loaded["core.text.engine.json"] = json
				return result
			end
			helpers.assert_eq(during(function() w.page.live = false end), false)
			w.page.live = true
			helpers.assert_eq(during(function() error("unencodable") end), false)
			helpers.assert_true(w.logged("error bridge.hsEditor m"))
			helpers.assert_eq(#w.page.scripts, 0)
		end)
	end)
end)

helpers.describe("hotstring editor statistics copy delivery", function()
	helpers.it("hands the page the result it asked for", function()
		World.with(function(w)
			local done
			package.loaded["metrics.engine.transfer.host"] = { service = function()
				return { backup = { now = function(on_done) done = on_done end } }
			end }
			w.send("metrics.backup_now")
			done({ ok = true, folder = "/copies", copied = { "a.json" } })
			local script = w.page.scripts[#w.page.scripts].script
			local encoded = script:match("^if%(window%.metricsBackupResult%)metricsBackupResult%((.*)%)$")
			helpers.assert_eq(Json.decode(encoded or "null"), { ok = true, folder = "/copies", copied = { "a.json" } })
		end)
	end)

	helpers.it("names the failure when the page cannot be reached", function()
		World.with(function(w)
			local done
			package.loaded["metrics.engine.transfer.host"] = { service = function()
				return { backup = { now = function(on_done) done = on_done end } }
			end }
			helpers.assert_eq(w.send("metrics.backup_now"), nil)
			w.manager.eval_js = nil
			done({ ok = true, copied = {} })
			helpers.assert_true(w.logged("error bridge.hsEditor The statistics copy's result could not reach the hotstring editor."))
		end)
	end)
end)
