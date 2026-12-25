--- tests/unit/ai/ui/test_ai_menu_runtime_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Runtime Behaviour
--- DESCRIPTION:
--- The AI switch, restore and test rows, the model page binding, model removal
--- and the managed Ollama rows: which port each click reaches.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local must = World.must
local with_menu = World.with_menu

local function toggle_row(w) return must(w.build(), tr("menu.llm.enable")) end

helpers.describe("AI submenu (linux): the switch, restore and test", function()
	helpers.it("toggles the engine with the menu refresh", function()
		with_menu({}, function(w)
			local row = toggle_row(w)
			helpers.assert_eq(row.checked, true)
			row.fn()
			helpers.assert_eq(w.toggles, 1)
			helpers.assert_eq(w.enabled, false)
			helpers.assert_eq(w.changed, 1)
			w.toggle_callback()
			helpers.assert_eq(w.changed, 2, "the engine redraws the tray when it settles")
		end)
	end)

	helpers.it("greys the switch of an off AI while paused, and refuses a retained click", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n" }, function(w)
			local row = toggle_row(w)
			helpers.assert_nil(row.disabled)
			w.paused = true
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.toggles, 0)
		end)
		with_menu({ enabled = false, paused = true, config = "[llm]\nenabled = false\n" }, function(w)
			helpers.assert_eq(toggle_row(w).disabled, true)
		end)
	end)

	helpers.it("reads either pause source", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n", ctx = { paused = true },
			is_paused = function() return false end }, function(w)
			helpers.assert_eq(toggle_row(w).disabled, true)
		end)
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n", ctx = { paused = false },
			is_paused = function() return true end }, function(w)
			helpers.assert_eq(toggle_row(w).disabled, true)
		end)
	end)

	helpers.it("greys the switch of an engine that cannot toggle", function()
		with_menu({ without = { "toggle" } }, function(w)
			helpers.assert_eq(toggle_row(w).disabled, true)
		end)
	end)

	helpers.it("restores the recommended AI scope and redraws only when it committed", function()
		with_menu({}, function(w)
			local row = must(w.build(), tr("common.restore_recommended"))
			local asked, result = {}, true
			package.loaded["ai.engine.scope"] = { apply = function(mode) asked[#asked + 1] = mode; return result end }
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(asked, { "recommended" })
			helpers.assert_eq(w.changed, 1)
			result = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("refuses a retained restore once the configuration is protected", function()
		with_menu({}, function(w)
			local row = must(w.build(), tr("common.restore_recommended"))
			local applied = 0
			package.loaded["ai.engine.scope"] = { apply = function() applied = applied + 1; return true end }
			require("ai.engine.preferences").admit = function() return false end
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(applied, 0)
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the switch, restore and test, part 2", function()
	helpers.it("greys the restore and the switch of a configuration refusing writes", function()
		with_menu({ before = function()
			require("ai.engine.preferences").admit = function() return false end
		end }, function(w)
			local rows = w.build()
			helpers.assert_eq(must(rows, tr("common.restore_recommended")).disabled, true)
			helpers.assert_eq(must(rows, tr("menu.llm.enable")).disabled, true)
		end)
	end)

	for _, status in ipairs({ "newer", "unsupported" }) do
		helpers.it("names a " .. status .. " configuration on the greyed switch", function()
			local function build(read_only)
				local label
				with_menu({ before = function()
					require("settings.engine.migration.migrate").read_only_status = function() return read_only end
					require("ai.engine.preferences").admit = function() return false end
				end }, function(w) label = must(w.build(), tr("menu.llm.enable")) end)
				return label
			end
			local named, plain = build(status), build(nil)
			helpers.assert_true(not helpers.deep_equal(named, plain), "the " .. status .. " cause is drawn")
		end)
	end

	helpers.it("runs a test prediction through the engine", function()
		local asked = 0
		with_menu({ llm = { test_prediction = function() asked = asked + 1; return "sent" end } }, function(w)
			helpers.assert_eq(must(w.build(), tr("menu.llm.test_prediction")).fn(), "sent")
			helpers.assert_eq(asked, 1)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the model button and its page", function()
	helpers.it("opens the model page and says whether it showed", function()
		with_menu({}, function(w)
			local row = must(w.build(), "model-of:ollama")
			helpers.assert_nil(row.disabled)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(w.shown, { "model_browser" })
			w.show_result = false
			helpers.assert_eq(row.fn(), false)
		end)
	end)

	helpers.it("greys the button without a page host", function()
		with_menu({ ctx_without = { "webview" } }, function(w)
			helpers.assert_eq(must(w.build(), "model-of:ollama").disabled, true)
		end)
		with_menu({ ctx = { webview = {} } }, function(w)
			helpers.assert_eq(must(w.build(), "model-of:ollama").disabled, true)
		end)
	end)

	helpers.it("binds the page to this build's engine, refresh and pause", function()
		with_menu({ paused = true }, function(w)
			w.build()
			local bound = w.bound[1]
			helpers.assert_true(rawequal(bound.llm, w.llm))
			helpers.assert_true(rawequal(bound.options.on_changed, w.ctx.on_menu_changed))
			helpers.assert_eq(bound.options.context.paused, true)
			helpers.assert_true(rawequal(bound.options.context.is_paused, w.ctx.is_paused))
		end)
	end)

	helpers.it("opens the page dialogs with plain text", function()
		with_menu({}, function(w)
			w.build()
			local dialogs = w.bound[1].options.dialogs
			local choices = { "x" }
			helpers.assert_eq(dialogs.prompt("T", "body", "init", true, choices), "typed")
			helpers.assert_eq(w.asked.await, { "T", "plain:body", "init", true, choices })
			helpers.assert_eq(dialogs.error("bad", "Title"), "error-shown")
			helpers.assert_eq(w.errors[1], { "plain:bad", "Title", "Model selector error dialog unavailable." })
			helpers.assert_eq(dialogs.info("Title", "note"), "info-shown")
			helpers.assert_eq(w.infos[1], { "Title", "plain:note", "Model selector information dialog unavailable." })
			helpers.assert_eq(dialogs.confirm("Remove?", "gone"), true)
			helpers.assert_eq(w.questions[1], { title = "Remove?", text = "plain:gone",
				yes = tr("button.delete"), no = tr("button.cancel") })
			w.confirm = false
			helpers.assert_eq(dialogs.confirm("Remove?", "gone"), false)
		end)
	end)
end)

local function engine()
	local calls = {}
	return calls, { delete_model = function(model, done) calls[#calls + 1] = { model = model, done = done }; return true end }
end

local function page_delete(w)
	w.build()
	return w.bound[1].options.delete_model
end

helpers.describe("AI submenu (linux): removing a model", function()
	helpers.it("asks, deletes, then tells how it ended and redraws", function()
		local calls, llm = engine()
		with_menu({ llm = llm }, function(w)
			local delete = page_delete(w)
			helpers.assert_eq(delete("qwen:4b"), true)
			helpers.assert_eq(w.questions[1], { title = tr("menu.llm.delete_model_title"),
				text = "plain:" .. string.format(tr("menu.llm.delete_model_body"), "qwen:4b"),
				yes = tr("button.delete"), no = tr("button.cancel") })
			helpers.assert_eq(calls[1].model, "qwen:4b")
			calls[1].done(true, "qwen:4b")
			helpers.assert_eq(w.app_notices[1], { message = string.format(tr("ollama.model_deleted"), "qwen:4b"),
				options = { title = tr("ollama.deleted_title"), level = "success" } })
			helpers.assert_eq(w.changed, 1)
			w.delivered = false
			calls[1].done(false, "qwen:4b", "HTTP 500")
			helpers.assert_eq(w.app_notices[2], {
				message = string.format(tr("ollama.delete_error"), "qwen:4b", tr("ollama.delete_reason_failed")),
				options = { title = tr("ollama.delete_fail_title"), level = "error" } })
			helpers.assert_eq(w.changed, 2)
		end)
	end)

	helpers.it("keeps the model the user did not confirm", function()
		local calls, llm = engine()
		with_menu({ llm = llm }, function(w)
			local delete = page_delete(w)
			w.confirm = false
			helpers.assert_eq(delete("qwen:4b"), false)
			helpers.assert_eq(#calls, 0)
		end)
	end)

	helpers.it("deletes while paused but not under an unreadable pause", function()
		local calls, llm = engine()
		with_menu({ llm = llm, paused = true }, function(w)
			helpers.assert_eq(page_delete(w)("a"), true)
		end)
		for _, broken in ipairs({ function() return "yes" end, function() error("no pause owner") end }) do
			local pause = function() return false end
			with_menu({ llm = llm, is_paused = function() return pause() end }, function(w)
				local delete = page_delete(w)
				pause = broken
				helpers.assert_eq(delete("b"), false)
				helpers.assert_eq(#w.questions, 0)
			end)
		end
		helpers.assert_eq(#calls, 1)
	end)

	helpers.it("requires the page that asked to still own the model, before and after the question", function()
		local calls, llm = engine()
		with_menu({ llm = llm }, function(w)
			local delete = page_delete(w)
			helpers.assert_eq(delete("a", function() return false end), false)
			helpers.assert_eq(delete("a", function() error("page gone") end), false)
			helpers.assert_eq(#w.questions, 0)
			local live = true
			w.during_question = function() live = false end
			helpers.assert_eq(delete("a", function() return live end), false)
			helpers.assert_eq(#calls, 0)
			w.during_question = nil
			helpers.assert_eq(delete("a", function() return true end), true)
			helpers.assert_eq(#calls, 1)
		end)
	end)
end)

helpers.describe("AI submenu (linux): removing a model, part 2", function()
	helpers.it("says nothing was dispatched when the engine refuses or cannot delete", function()
		with_menu({ llm = { delete_model = function() return nil end } }, function(w)
			helpers.assert_eq(page_delete(w)("a"), false)
		end)
		with_menu({}, function(w)
			helpers.assert_eq(page_delete(w)("a"), false)
			helpers.assert_eq(#w.questions, 0)
		end)
	end)
end)

local function group(w) return must(w.build(), tr("menu.llm.ollama_runtime.title")) end

helpers.describe("AI submenu (linux): the managed Ollama", function()
	helpers.it("offers the install alone while absent, and it runs the AI enable", function()
		local enables = {}
		local llm = { enable = function(changed) enables[#enables + 1] = changed; return true end }
		with_menu({ llm = llm }, function(w)
			local rows = group(w)
			helpers.assert_nil(rows.disabled)
			local install = rows.menu[1]
			helpers.assert_nil(install.disabled)
			helpers.assert_eq(rows.menu[2].disabled, true)
			helpers.assert_eq(install.fn(), true)
			helpers.assert_true(rawequal(enables[1], w.ctx.on_menu_changed))
		end)
	end)

	helpers.it("starts and repairs an installed Ollama through the same enable", function()
		local answer = true
		local count = 0
		local llm = { enable = function() count = count + 1; return answer end,
			get_current_model = function() return "qwen:4b" end,
			delete_model = function() return true end }
		with_menu({ llm = llm, before = function(w) w.installed = true end }, function(w)
			local rows = group(w)
			helpers.assert_eq(rows.menu[1].disabled, true)
			helpers.assert_eq(rows.menu[2].fn(), true)
			helpers.assert_eq(rows.menu[3].fn(), true)
			answer = "pending"
			helpers.assert_eq(rows.menu[2].fn(), false)
			helpers.assert_eq(count, 3)
			helpers.assert_eq(rows.menu[4].fn(), true)
			helpers.assert_contains(w.questions[1].text, "qwen:4b")
		end)
	end)

	helpers.it("cannot start an engine that has no enable", function()
		with_menu({}, function(w)
			helpers.assert_eq(group(w).menu[1].fn(), false)
		end)
	end)

	helpers.it("tells that no model is selected instead of deleting", function()
		for _, model in ipairs({ "", false }) do
			with_menu({ llm = { get_current_model = function() return model or nil end },
				before = function(w) w.installed = true end }, function(w)
				helpers.assert_eq(group(w).menu[4].fn(), "no-model")
				helpers.assert_eq(w.no_model, 1)
				helpers.assert_eq(#w.questions, 0)
				helpers.assert_true(rawequal(w.no_model_ports.translate, i18n_safe))
				helpers.assert_true(rawequal(w.no_model_ports.send,
					package.loaded["platform.focus.application_notifier"].send))
			end)
		end
	end)
end)

helpers.describe("AI submenu (linux): the managed Ollama, part 2", function()
	helpers.it("uninstalls after two answers, keeping or removing the models", function()
		local llm = { runtime_pending = function() end, get_cached_models_status = function() end,
			delete_model = function() end, stop_runtime = function() end }
		for _, remove in ipairs({ true, false }) do
			with_menu({ llm = llm, before = function(w) w.installed = true end }, function(w)
				local rows = group(w)
				w.answers = { true, remove }
				local uninstall = rows.menu[#rows.menu]
				helpers.assert_eq(uninstall.fn(), true)
				helpers.assert_eq(w.questions[1], { title = tr("ollama.uninstall.confirm_title"),
					text = "plain:" .. tr("ollama.uninstall.confirm_body"),
					yes = tr("ollama.uninstall.confirm_button"), no = tr("button.cancel") })
				helpers.assert_eq(w.questions[2], { title = tr("ollama.uninstall.models_title"),
					text = "plain:" .. tr("ollama.uninstall.models_body"),
					yes = tr("ollama.uninstall.remove_models_button"), no = tr("ollama.uninstall.keep_models_button") })
				local call = w.uninstalls[1]
				local engine = call[1]
				for name, port in pairs(llm) do helpers.assert_true(rawequal(engine[name], w.llm[name]), name) end
				helpers.assert_eq(call[2], remove)
				helpers.assert_true(rawequal(call[3], package.loaded["platform.focus.application_notifier"].send))
				helpers.assert_true(rawequal(call[4], i18n_safe))
				helpers.assert_eq(w.changed, 0)
				call[6]()
				helpers.assert_eq(w.changed, 1)
			end)
		end
	end)

	helpers.it("uninstalls nothing when the first question is declined", function()
		with_menu({ before = function(w) w.installed = true end }, function(w)
			local rows = group(w)
			w.confirm = false
			helpers.assert_eq(rows.menu[#rows.menu].fn(), false)
			helpers.assert_eq(#w.questions, 1)
			helpers.assert_eq(#w.uninstalls, 0)
		end)
	end)

	helpers.it("is greyed with the rest while the AI is off", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n" }, function(w)
			helpers.assert_eq(group(w).disabled, true)
		end)
	end)
end)
