--- tests/unit/metrics/ui/test_application_dashboard_answers.lua

--- ==============================================================================
--- MODULE: Application Dashboard Answers (Linux)
--- DESCRIPTION:
--- What the application dashboard page receives for each of its messages, what
--- a category edit asks and stores, and what the log says.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Dashboard = require("tests.support.metrics.dashboard_world")
local I18n = require("core.i18n.engine.i18n")

local EDIT = { action = "edit", app = "Editor", cat = "Work", score = 1 }

local function apps(keystats, body)
	Dashboard.with({ app = "metrics_apps", keystats = keystats }, body)
end

--- Dialogs that answer at once, on the calling turn.
local function prompts(answers, asked)
	return {
		await = function(title, text, initial)
			asked[#asked + 1] = { title = title, text = text, initial = initial }
			return table.remove(answers, 1)
		end,
		run = function(flow) flow() end,
	}
end

--- Runs an edit whose dialogs answer `answers`; returns what the page receives.
local function edit(spec, message, body)
	local asked, delivered, stored, notices = {}, {}, {}, {}
	local keystats = {
		capture_app_category_edit = function() return { token = 1 } end,
		set_app_category = function(app, category, score, receipt)
			stored[#stored + 1] = { app, category, score, receipt.token }
			return spec.refuse_store == nil
		end,
	}
	for name, value in pairs(spec.keystats or {}) do keystats[name] = value or nil end
	World.with({ ["core.ui.ui.text_prompt"] = prompts(spec.answers or { "Research", "2" }, asked) }, {}, function()
		apps(keystats, function(W, bridge, lines)
			bridge._push = function(reply) delivered[#delivered + 1] = reply; return true end
			W.state.notify_error = spec.notify ~= false and function(key, text)
				notices[#notices + 1] = { key, text }
			end or nil
			local reply = W.ask(message or EDIT)
			body({ W = W, bridge = bridge, lines = lines, reply = reply, asked = asked, delivered = delivered,
				stored = stored, notices = notices })
		end)
	end)
end

H.describe("application dashboard messages", function()
	H.it("opening reads the whole history, a poll only the manifest (apps-read)", function()
		apps(nil, function(W, _, lines)
			H.assert_eq(W.ask("ready")._prefetch_data.historical.n, 1)
			H.assert_contains(World.said(lines, "info"), "Metrics apps UI ready")
			H.assert_nil(W.ask("refresh")._prefetch_data)
			H.assert_eq(W.ask({ action = "ready" })._prefetch_data.historical.n, 3)
			local poll = W.ask({ action = "refresh" })
			H.assert_nil(poll._prefetch_data)
			H.assert_nil(poll.supported, "a poll is not a refused application picker")
			H.assert_eq(W.reads, { true, false, true, false })
			World.assert_tag(lines, "bridge.metrics_apps")
		end)
	end)

	H.it("other messages get nothing (apps-other)", function()
		apps(nil, function(W)
			for _, message in ipairs({ "export_all", "clear", { action = "app_detail" }, 4 }) do
				H.assert_nil(W.ask(message))
			end
			H.assert_eq(#W.reads, 0)
		end)
	end)

	H.it("without statistics the page gets an empty Linux dashboard (apps-absent)", function()
		apps(false, function(W, bridge)
			local reply = W.ask("ready")
			H.assert_eq(reply.driver_meta, { os = "linux", heatmap_id = "kc" })
			H.assert_eq(reply._prefetch_data, { historical = {}, today = {} })
			H.assert_eq(reply.metrics_manifest, {})
			H.assert_eq(reply.app_icons, {})
			H.assert_eq(bridge.build_payload({}).driver_meta.os, "linux")
		end)
	end)

	H.it("nothing is answered while the statistics cannot be read (apps-unreadable)", function()
		apps({ get_dashboard_payload = false }, function(W) H.assert_nil(W.ask("ready")) end)
		apps(nil, function(W, bridge)
			H.assert_eq(bridge.build_payload(W.state).driver_meta.os, "linux")
			H.assert_eq(W.reads, { true })
			W.writing = true
			H.assert_nil(bridge.build_payload(W.state))
			W.writing, W.stopping = false, true
			H.assert_nil(bridge.build_payload(W.state))
			H.assert_nil(bridge.build_payload({ keystats = {} }))
		end)
	end)

	H.it("Export answers the file text with the dashboard (apps-export)", function()
		apps({ export_json = function() return "{\"a\":1}" end }, function(W)
			local reply = W.ask({ action = "export" })
			H.assert_eq({ reply.exported, reply.json }, { true, "{\"a\":1}" })
			H.assert_eq(reply.driver_meta.os, "linux")
		end)
		for _, export in ipairs({ function() error("locked") end, function() return 4 end, false }) do
			apps({ export_json = export }, function(W)
				local reply = W.ask({ action = "export" })
				H.assert_eq(reply.exported, false)
				H.assert_nil(reply.json)
			end)
		end
		apps(false, function(W) H.assert_eq(W.ask({ action = "export" }).exported, false) end)
	end)

	H.it("the application picker says it is not available here (apps-pick)", function()
		apps(nil, function(W, _, lines)
			H.assert_eq(W.ask({ action = "pick" }).supported, false)
			H.assert_contains(World.said(lines, "info"), "no native chooser")
		end)
	end)

	H.it("an export answered into a closed page is dropped (apps-closed)", function()
		local world
		apps({ export_json = function() world.epoch = 2; return "{}" end }, function(W)
			world = W
			H.assert_nil(W.ask({ action = "export" }, 1))
			H.assert_eq(#W.reads, 0)
		end)
	end)
end)

H.describe("application dashboard category edit", function()
	H.it("asks the category then the score, naming the application (apps-edit)", function()
		edit({}, nil, function(R)
			H.assert_eq(R.asked[1].title, I18n.get("metrics_apps.new_category_title"))
			H.assert_contains(R.asked[1].text, "Editor")
			H.assert_eq(R.asked[1].initial, "Work")
			H.assert_eq(R.asked[2].title, I18n.get("metrics_apps.score_title"))
			H.assert_contains(R.asked[2].text, "Editor")
			H.assert_eq(R.asked[2].initial, "1")
			H.assert_eq(R.stored, { { "Editor", "Research", 2, 1 } })
			H.assert_eq(R.delivered[1].saved, true)
		end)
	end)

	H.it("an application name with markup is shown as typed (apps-edit-markup)", function()
		local plain = require("core.ui.ui.native_dialog").plain_markup
		edit({ answers = {} }, { action = "edit", app = "<b>&", cat = "Work" }, function(R)
			H.assert_contains(R.asked[1].text, plain("<b>&"))
		end)
	end)

	H.it("an edit without category or score starts from empty and zero (apps-edit-blank)", function()
		edit({}, { action = "edit", app = "Editor" }, function(R)
			H.assert_eq({ R.asked[1].initial, R.asked[2].initial }, { "", "0" })
		end)
	end)

	H.it("a canceled dialog asks nothing more and stores nothing (apps-edit-cancel)", function()
		edit({ answers = {} }, nil, function(R)
			H.assert_eq(#R.asked, 1)
			H.assert_eq(#R.stored, 0)
			H.assert_eq(#R.delivered, 0)
		end)
	end)

	H.it("a blank category is refused and said (apps-edit-empty)", function()
		edit({ answers = { "  ", "1" } }, nil, function(R)
			H.assert_eq(#R.stored, 0)
			H.assert_eq(R.delivered[1].saved, false)
			H.assert_eq(R.notices[1][1], "healthcheck.status.failed")
		end)
	end)

	H.it("a refused score is logged without the typed text (apps-edit-score)", function()
		edit({ answers = { "Work", "nine" } }, nil, function(R)
			H.assert_contains(World.said(R.lines, "warn"), "Typed score for 'Editor' refused")
			H.assert_eq(R.delivered[1].saved, false)
		end)
	end)

	H.it("a refused store is said, with or without a notice port (apps-edit-refused)", function()
		edit({ refuse_store = true }, nil, function(R)
			H.assert_eq(R.delivered[1].saved, false)
			H.assert_eq(R.notices[1][1], "healthcheck.status.failed")
		end)
		edit({ refuse_store = true, notify = false }, nil, function(R) H.assert_eq(R.delivered[1].saved, false) end)
	end)
end)

H.describe("application dashboard category edit, continued", function()
	H.it("statistics that cannot store say so at once (apps-edit-unsupported)", function()
		edit({ keystats = { set_app_category = false } }, nil, function(R)
			H.assert_eq(R.reply.saved, false)
			H.assert_contains(World.said(R.lines, "error"), "cannot store it")
			H.assert_eq(#R.asked, 0)
		end)
		for _, spec in ipairs({ { keystats = { capture_app_category_edit = false } },
			{ keystats = { capture_app_category_edit = function() return nil, "unreadable" end } } }) do
			edit(spec, nil, function(R)
				H.assert_eq(R.reply.saved, false)
				H.assert_eq(R.notices[1][1], "healthcheck.status.failed")
				H.assert_eq(#R.asked, 0)
			end)
		end
		edit({}, { action = "edit", cat = "Work" }, function(R)
			H.assert_eq(R.reply.saved, false)
			H.assert_eq(#R.asked, 0)
		end)
	end)

	H.it("a capture that outlives its page asks nothing (apps-edit-stale)", function()
		local world
		apps({ capture_app_category_edit = function() world.epoch = 2; return {} end,
			set_app_category = function() return true end }, function(W)
			world = W
			local asked = 0
			World.with({ ["core.ui.ui.text_prompt"] = { run = function() asked = asked + 1 end } }, {}, function()
				H.assert_nil(W.ask(EDIT, 1))
			end)
			H.assert_eq(asked, 0)
		end)
	end)

	H.it("an edit is refused while another waits, then allowed (apps-edit-one)", function()
		local flows = {}
		World.with({ ["core.ui.ui.text_prompt"] = { run = function(flow) flows[#flows + 1] = flow end,
			await = function() return nil end } }, {}, function()
			apps({ capture_app_category_edit = function() return {} end,
				set_app_category = function() return true end }, function(W, _, lines)
				W.ask(EDIT)
				H.assert_nil(W.ask(EDIT))
				H.assert_eq(#flows, 1)
				H.assert_contains(World.said(lines, "info"), "another one is waiting")
				flows[1]()
				W.ask(EDIT)
				H.assert_eq(#flows, 2)
			end)
		end)
	end)

	H.it("a dialog that fails is raised to its owner and does not block the next edit (apps-edit-error)", function()
		local failures = {}
		World.with({ ["core.ui.ui.text_prompt"] = { await = function() error("no dialog tool", 0) end,
			run = function(flow) failures[#failures + 1] = { pcall(flow) } end } }, {}, function()
			apps({ capture_app_category_edit = function() return {} end,
				set_app_category = function() return true end }, function(W)
				W.ask(EDIT)
				W.ask(EDIT)
				H.assert_eq(#failures, 2)
				H.assert_eq({ failures[1][1], failures[1][2] }, { false, "no dialog tool" })
			end)
		end)
	end)
end)

H.describe("application dashboard category edit, continued (2)", function()
	H.it("statistics replaced while a dialog was open receive nothing (apps-edit-replaced)", function()
		for _, name in ipairs({ "capture_app_category_edit", "set_app_category" }) do
			local world, stored = nil, 0
			local function store() stored = stored + 1; return true end
			World.with({ ["core.ui.ui.text_prompt"] = { run = function(flow) flow() end, await = function()
				world.state.keystats[name] = name == "set_app_category" and function() return store() end
					or function() return {} end
				return "1"
			end } }, {}, function()
				apps({ capture_app_category_edit = function() return {} end, set_app_category = store }, function(W, bridge)
					world = W
					bridge._push = function() error("no answer expected") end
					W.ask(EDIT)
					H.assert_eq(stored, 0, name)
				end)
			end)
		end
	end)

	H.it("invalid input is refused with a warning (apps-edit-invalid)", function()
		for _, message in ipairs({ { action = "edit", app = 3 }, { action = "edit", app = "a", cat = 3 },
			{ action = "edit", app = "a", score = 9 } }) do
			apps(nil, function(W, _, lines)
				H.assert_eq(W.ask(message).saved, false)
				H.assert_contains(World.said(lines, "warn"), "refused invalid input")
			end)
		end
	end)
end)

H.describe("application dashboard around a database write", function()
	H.it("a deferred answer reaches the page through its own channel (apps-channel)", function()
		apps(nil, function(W, bridge)
			H.assert_eq(bridge.bridge_name, "metrics_apps_bridge")
			bridge._push = function() error("replaced channel") end
			bridge._reset()
			W.writing = true
			W.ask("ready")
			W.settle()
			H.assert_eq(W.page()[1].bridge, "metrics_apps_bridge")
			H.assert_eq(W.page()[1].reply._prefetch_data.historical.n, 1)
		end)
	end)

	H.it("of two identical reads only the latest is answered (apps-reads)", function()
		for _, message in ipairs({ "ready", "refresh", { action = "pick" }, { action = "export" } }) do
			apps(nil, function(W)
				W.writing = true
				W.ask(message)
				W.ask(message)
				W.settle()
				H.assert_eq(#W.scripts, 1, type(message) == "table" and message.action or message)
			end)
		end
	end)

	H.it("an unknown message waits for nothing (apps-unknown)", function()
		apps(nil, function(W)
			W.writing = true
			H.assert_nil(W.ask({ action = "app_detail" }))
			H.assert_eq(#W.waiting, 0)
		end)
	end)

	H.it("an action name sent as plain text is not an action (apps-text)", function()
		apps(nil, function(W)
			for _, message in ipairs({ "pick", "export", "edit" }) do H.assert_nil(W.ask(message)) end
			H.assert_eq(#W.reads, 0)
		end)
	end)

	H.it("an action's answer carries the manifest, not the history (apps-manifest-only)", function()
		apps(nil, function(W)
			local reply = W.ask({ action = "pick" })
			H.assert_nil(reply._prefetch_data)
			H.assert_eq(W.reads, { false })
		end)
	end)

	H.it("an action whose dashboard cannot be read answers nothing, without an error (apps-no-reply)", function()
		apps({ get_dashboard_payload = function() return nil end }, function(W, _, lines)
			H.assert_nil(W.ask({ action = "pick" }))
			H.assert_eq(World.said(lines, "error"), "")
		end)
	end)

	H.it("a refusal for a page that has closed notifies nobody (apps-closed-refusal)", function()
		local world, notices = nil, 0
		World.with({ ["core.ui.ui.text_prompt"] = { run = function(flow) flow() end,
			await = function() return "1" end } }, {}, function()
			apps({ capture_app_category_edit = function() return {} end, set_app_category = function()
				world.epoch = 2
				return false
			end }, function(W)
				world = W
				W.state.notify_error = function() notices = notices + 1 end
				W.ask(EDIT)
				H.assert_eq(notices, 0)
			end)
		end)
	end)
end)

H.describe("application dashboard around a database write, continued", function()
	H.it("what waited for a page is dropped when its window closes (apps-window-closed)", function()
		apps(nil, function(W, bridge)
			W.writing = true
			W.ask("ready")
			bridge.on_window_closed(1)
			W.settle()
			H.assert_eq(#W.scripts, 0)
			W.epoch = 2
			H.assert_eq(W.ask("ready")._prefetch_data.historical.n, 1, "the next page is served")
		end)
	end)

	H.it("a test reset frees the edit a dialog left open (apps-reset)", function()
		local flows = 0
		World.with({ ["core.ui.ui.text_prompt"] = { run = function() flows = flows + 1 end } }, {}, function()
			apps({ capture_app_category_edit = function() return {} end,
				set_app_category = function() return true end }, function(W, bridge)
				W.ask(EDIT)
				bridge._reset()
				W.ask(EDIT)
				H.assert_eq(flows, 2)
				W.writing = true
				W.ask("ready")
				bridge._reset()
				W.settle()
				H.assert_eq(#W.scripts, 0, "a reset cancels what waited")
			end)
		end)
	end)
end)

H.describe("application dashboard after its channels are restored", function()
	H.it("asks an edit through the daemon's own dialogs again (apps-reset-prompt)", function()
		edit({ answers = { "Research", "2", "Reading", "1" } }, nil, function(E)
			E.bridge._category_prompt = function() return nil end
			E.bridge._reset()
			E.W.ask(EDIT)
			H.assert_eq(E.stored[#E.stored], { "Editor", "Reading", 1, 1 })
		end)
	end)
end)
