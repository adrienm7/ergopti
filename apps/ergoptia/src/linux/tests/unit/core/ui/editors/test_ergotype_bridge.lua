--- tests/unit/core/ui/editors/test_ergotype_bridge.lua

--- ==============================================================================
--- MODULE: Typing Trainer Bridge (Linux)
--- DESCRIPTION:
--- The Linux host of the typing trainer page (layouts/ui/ergotype.lua)
--- answers ready with the emulated layout, reads a built-in corpus through the
--- shared Studio rule and its text through the layout registry, drops answers
--- for a page that is gone, and refuses every other action.
--- ==============================================================================

local helpers = require("tests.helpers")

local EPOCH = 7

--- The bridge with every authority injected.
--- @param emulation table|nil The emulation status to report.
--- @return table bridge, table record, table daemon_state, table context
local function bridge(emulation)
	local Bridge = helpers.load_module("layouts.ui.ergotype")
	local record = { pushes = {}, live = true, corpus = {}, texts = {} }
	local daemon_state = {
		webview_manager = {
			page_current = function(app, epoch) return record.live and app == "ergotype" and epoch == EPOCH end,
			eval_js = function(app, js) record.pushes[#record.pushes + 1] = { app = app, js = js }; return true end,
		},
		layout_emulation = {
			status = function() return emulation or { active = false } end,
		},
		layout_registry = {
			studio_corpus = function(payload, done) record.corpus[#record.corpus + 1] = { payload = payload, done = done } end,
			studio_corpus_text = function(payload, done) record.texts[#record.texts + 1] = { payload = payload, done = done } end,
		},
	}
	return Bridge, record, daemon_state, { app_name = "ergotype", epoch = EPOCH }
end

helpers.describe("typing trainer bridge (Linux)", function()
	helpers.it("answers ready with the emulated layout and the corpus text loader", function()
		local Bridge, record, state, context = bridge({ active = true, id = "ergopti" })
		helpers.assert_eq(Bridge.bridge_name, "ergotype_bridge")
		local result = Bridge.on_message("ready", state, context)
		helpers.assert_true(result.handled)
		helpers.assert_eq(#record.pushes, 1)
		helpers.assert_eq(record.pushes[1].app, "ergotype")
		helpers.assert_contains(record.pushes[1].js, "window.initData(")
		helpers.assert_contains(record.pushes[1].js, '"layout":"ergopti"')
		helpers.assert_contains(record.pushes[1].js, '"corpus_text":true')
	end)

	helpers.it("names no layout while none is emulated", function()
		local Bridge, record, state, context = bridge({ active = false, id = "ergopti" })
		Bridge.on_message("ready", state, context)
		helpers.assert_contains(record.pushes[1].js, '"layout":""')
	end)

	helpers.it("runs a corpus's tables in the page, then answers studioCorpus", function()
		local Bridge, record, state, context = bridge()
		local result = Bridge.on_message({ action = "studio_corpus", request = 3, id = "fr" }, state, context)
		helpers.assert_true(result.handled)
		helpers.assert_eq(record.corpus[1].payload.id, "fr")
		record.corpus[1].done(true, "window.LAYOUT_ANALYSIS_CORPORA={}")
		helpers.assert_eq(record.pushes[1].js, "window.LAYOUT_ANALYSIS_CORPORA={}")
		helpers.assert_contains(record.pushes[2].js, "window.studioCorpus(")
		helpers.assert_contains(record.pushes[2].js, '"request":3')
		helpers.assert_contains(record.pushes[2].js, '"ok":true')
	end)

	helpers.it("refuses a corpus message without its request number", function()
		local Bridge, record, state, context = bridge()
		local result = Bridge.on_message({ action = "studio_corpus", id = "fr" }, state, context)
		helpers.assert_eq(result.handled, false)
		helpers.assert_eq(#record.corpus, 0, "the registry was not asked")
	end)

	helpers.it("answers studioCorpusText with the text base64 encoded", function()
		local Bridge, record, state, context = bridge()
		local result = Bridge.on_message({ action = "studio_corpus_text", request = 4, path = "corpus/fr.txt",
			sha256 = "abc", bytes = 3 }, state, context)
		helpers.assert_true(result.handled)
		helpers.assert_eq(record.texts[1].payload.path, "corpus/fr.txt")
		record.texts[1].done(true, "foo")
		helpers.assert_contains(record.pushes[1].js, "window.studioCorpusText(")
		helpers.assert_contains(record.pushes[1].js, '"data":"Zm9v"')
		helpers.assert_contains(record.pushes[1].js, '"request":4')
	end)

	helpers.it("passes a refused text read on with its code", function()
		local Bridge, record, state, context = bridge()
		Bridge.on_message({ action = "studio_corpus_text", request = 5, path = "p", sha256 = "s", bytes = 1 }, state, context)
		record.texts[1].done(false, "corpus_text_failed", "offline")
		helpers.assert_contains(record.pushes[1].js, '"ok":false')
		helpers.assert_contains(record.pushes[1].js, '"code":"corpus_text_failed"')
	end)

	helpers.it("drops an answer once its page is gone", function()
		local Bridge, record, state, context = bridge()
		Bridge.on_message({ action = "studio_corpus", request = 1, id = "fr" }, state, context)
		Bridge.on_message({ action = "studio_corpus_text", request = 2, path = "p", sha256 = "s", bytes = 1 }, state, context)
		record.live = false
		record.corpus[1].done(true, "window.LAYOUT_ANALYSIS_CORPORA={}")
		record.texts[1].done(true, "x")
		helpers.assert_eq(#record.pushes, 0, "a closed page receives nothing")
	end)

	helpers.it("refuses a message without its native page", function()
		local Bridge, record, state = bridge()
		helpers.assert_eq(Bridge.on_message("ready", state, nil), nil)
		helpers.assert_eq(Bridge.on_message("ready", state, { app_name = "layout_manager", epoch = EPOCH }), nil)
		helpers.assert_eq(#record.pushes, 0)
	end)

	helpers.it("refuses an unknown action", function()
		local Bridge, record, state, context = bridge()
		local result = Bridge.on_message({ action = "studio_save", request = 1 }, state, context)
		helpers.assert_eq(result.handled, false)
		helpers.assert_eq(#record.pushes + #record.corpus + #record.texts, 0, "nothing ran")
	end)

	helpers.it("the top-level typing trainer row shows the trainer's window", function()
		local saved = { builder = package.loaded["menu.ui.builder.builder"],
			trainer = package.loaded["menu.ui.typing_trainer"] }
		package.loaded["menu.ui.builder.builder"], package.loaded["menu.ui.typing_trainer"] = nil, nil
		local calls = {}
		local ok, err = pcall(function()
			local items = helpers.load_module("menu.ui.builder.builder").build({ webview = { show = function(name)
				calls[#calls + 1] = name
				return true
			end } })
			local label = require("core.i18n.engine.i18n").get("menu.typing_trainer.title")
			local trainer = nil
			for _, top in ipairs(items) do
				if top.title == label then trainer = top end
			end
			helpers.assert_eq(type(trainer), "table", "the typing trainer row reaches the tray root")
			helpers.assert_eq(trainer.menu, nil, "the row is a command, not a submenu")
			helpers.assert_true(trainer.fn() == true, "the row reports the window shown")
		end)
		package.loaded["menu.ui.builder.builder"], package.loaded["menu.ui.typing_trainer"] = saved.builder, saved.trainer
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(calls, { "ergotype" })
	end)
end)
