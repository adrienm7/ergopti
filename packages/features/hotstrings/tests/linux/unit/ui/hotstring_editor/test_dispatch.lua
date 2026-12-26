--- tests/unit/hotstrings/ui/hotstring_editor/test_dispatch.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Page Messages (Linux)
--- DESCRIPTION:
--- What each message of the page does: ready, a save that is already running or
--- that raises, the trigger field's focus, the shortcut's close and the requests
--- the shared handler answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

helpers.describe("hotstring editor messages", function()
	helpers.it("answers ready by pushing the model, as a text or a table", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.on_message("ready", w.state, w.context), nil)
			helpers.assert_eq(#w.page.scripts, 1)
			helpers.assert_true(w.logged("info bridge.hsEditor Hotstring editor ready"))
			helpers.assert_eq(w.send("ready", "x"), nil)
			helpers.assert_eq(#w.page.scripts, 2)
		end)
	end)

	helpers.it("ignores what is no message and notes an unknown one", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.on_message(3, w.state, w.context), nil)
			helpers.assert_true(not w.logged("Unhandled"))
			helpers.assert_eq(w.send("bogus"), nil)
			helpers.assert_true(w.logged("debug bridge.hsEditor Unhandled editor action: bogus."))
		end)
	end)
end)

helpers.describe("hotstring editor save already running", function()
	helpers.it("answers busy until the running save ends", function()
		World.with(function(w)
			helpers.assert_true(w.ready())
			local inner
			w.on_write = function(real, ...)
				inner = inner or w.save()
				return real(...)
			end
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_eq(inner, { saved = false, busy = true })
			helpers.assert_eq(#w.writes, 1)
			helpers.assert_eq(w.save(), { saved = true }, "no longer busy")
			for _, pushed in ipairs(w.page.scripts) do
				helpers.assert_true(not pushed.script:find("showAlert", 1, true), "a save that landed raises no alert")
			end
		end)
	end)

	helpers.it("passes on what a save raises and is no longer busy", function()
		World.with(function(w)
			helpers.assert_true(w.ready())
			local folder = w.state.config.get_config_dir
			w.state.config.get_config_dir = function() error("boom", 0) end
			local ok, problem = pcall(w.save)
			helpers.assert_eq({ ok, problem }, { false, "boom" })
			w.state.config.get_config_dir = folder
			helpers.assert_eq(w.save(), { saved = true })
		end)
	end)

	helpers.it("shows the refusal in the window and keeps it open until a save lands", function()
		World.with(function(w)
			helpers.assert_true(w.ready())
			w.on_write = function() return false, "conflict" end
			helpers.assert_eq(w.save(), { saved = false })
			helpers.assert_eq(w.page.scripts[#w.page.scripts].script,
				'if(window.showAlert)showAlert("T:editor.hotstrings.save_error\\nT:editor.hotstrings.err_write")')
			local closes = 0
			local context = { app_name = "hotstring_editor", epoch = 51,
				close_owned_window = function() closes = closes + 1; return true end }
			helpers.assert_eq(w.send("close", {}, context), { closed = false })
			helpers.assert_eq(closes, 0)
			helpers.assert_true(w.logged("warn bridge.hsEditor Hotstring editor kept open"))
			w.on_write = nil
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_eq(w.send("close", {}, context), { closed = true })
			helpers.assert_eq(closes, 1)
			helpers.assert_true(w.logged("info bridge.hsEditor Hotstring editor closed."))
		end)
	end)

	helpers.it("shows the key when the translation is missing", function()
		for _, get in ipairs({ function() return nil end, function() return "" end, function() return 4 end, false }) do
			World.with(function(w)
				w.i18n.get = get or nil
				w.save()
				helpers.assert_eq(w.page.scripts[1].script, 'if(window.showAlert)showAlert("editor.hotstrings.save_error\\neditor.hotstrings.err_write")')
			end)
		end
	end)
end)

helpers.describe("hotstring editor drafts that cannot be written", function()
	helpers.it("says so in the window, translated", function()
		World.with(function(w)
			w.dir = "/nonexistent/folder"
			helpers.assert_eq(w.send("store_write", { content = "x" }), nil)
			helpers.assert_eq(w.page.scripts[#w.page.scripts].script,
				'if(window.showAlert)showAlert("T:editor.hotstrings.save_error")')
		end)
	end)
end)

helpers.describe("hotstring editor close", function()
	helpers.it("needs the window's own close capability and its true answer", function()
		World.with(function(w)
			helpers.assert_eq(w.send("close", {}, { app_name = "hotstring_editor" }), { closed = false })
			helpers.assert_true(w.logged("error bridge.hsEditor Hotstring editor close refused"))
			helpers.assert_eq(w.bridge.on_message("close", w.state), { closed = false })
			for _, close in ipairs({ function() return "yes" end, function() error(true, 0) end }) do
				helpers.assert_eq(w.send("close", {}, { close_owned_window = close }), { closed = false })
			end
			helpers.assert_true(w.logged("error bridge.hsEditor Hotstring editor window did not close: yes."))
		end)
	end)
end)

helpers.describe("hotstring editor trigger field focus", function()
	local function gate(w, accepted, effective)
		local calls = {}
		w.state.input_capture_gate = {
			acquire = function(app, epoch) calls[#calls + 1] = { "acquire", app, epoch }; return accepted, effective end,
			release = function(app, epoch) calls[#calls + 1] = { "release", app, epoch }; return accepted end,
		}
		return calls
	end

	helpers.it("takes and gives back the capture for this window", function()
		World.with(function(w)
			local calls = gate(w, true, 60)
			helpers.assert_eq(w.send("window_focus", { focused = true }), { ok = true, epoch = 60 })
			helpers.assert_true(w.logged("debug bridge.hsEditor Editor focus acquired at epoch 60: true."))
			helpers.assert_eq(w.send("window_focus", { focused = false }), { ok = true, epoch = 51 })
			helpers.assert_true(w.logged("debug bridge.hsEditor Editor focus released at epoch 51: true."))
			helpers.assert_eq(calls, { { "acquire", "hotstring_editor", 51 }, { "release", "hotstring_editor", 51 } })
			gate(w, "yes")
			helpers.assert_eq(w.bridge.on_message({ action = "window_focus", data = { focused = true } }, w.state),
				{ ok = false })
		end)
	end)

	helpers.it("refuses a focus it cannot type or a gate it does not have", function()
		World.with(function(w)
			local calls = gate(w, true)
			helpers.assert_eq(w.send("window_focus", { focused = "true" }), { ok = false })
			helpers.assert_eq(calls, {})
			for _, missing in ipairs({ "none", {}, { acquire = print }, { release = print } }) do
				w.state.input_capture_gate = missing ~= "none" and missing or nil
				helpers.assert_eq(w.send("window_focus", { focused = true }), { ok = false })
			end
			helpers.assert_true(w.logged("error bridge.hsEditor Editor focus refused"))
			helpers.assert_eq(w.bridge.on_message({ action = "window_focus", data = { focused = true } }, nil, w.context),
				{ ok = false })
		end)
	end)
end)

helpers.describe("hotstring editor shared requests", function()
	helpers.it("answers an export in the window with the translated dialog title", function()
		World.with(function(w)
			local title, target = nil, w.dir .. "/out.json"
			package.loaded["apps.ui.chooser"] = { pick_path = function(_, given) title = given; return target end }
			helpers.assert_eq(w.send("export_file", { name = "out.json", content = "x" }), nil)
			helpers.assert_eq(title, "T:editor.hotstrings.export")
			local script = w.page.scripts[#w.page.scripts].script
			helpers.assert_true(script:find("if(window.exportResult)exportResult(", 1, true) == 1, script)
			w.page.on_current_epoch = function() return 52 end
			w.manager.eval_js = nil
			w.send("export_file", { name = "out.json", content = "x" })
			helpers.assert_true(w.logged("error bridge.hsEditor The exportResult answer could not reach the hotstring editor."))
		end)
	end)
end)
