--- tests/unit/hotstrings/ui/personal_info_editor/test_admission.lua

--- ==============================================================================
--- MODULE: Personal Info Editor Page Admission (Linux)
--- DESCRIPTION:
--- Personal information reaches only the exact document that asked for it: a
--- context out of shape, a page that closes or changes owner while it is being
--- checked, and a capture that is incomplete all leave nothing on any page and
--- no right to save.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.personal_info_world")

local REFUSED = { pushed = false }
local UNSAVED = { saved = false, reloaded = false, closed = false }

helpers.describe("personal info editor: what the page receives", function()
	helpers.it("pushes the captured information to the owning document", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.bridge_name, "hsPersonalInfo")
			local answer = w.open()
			helpers.assert_eq(answer.pushed, true)
			helpers.assert_eq(answer.data.fields,
				{ { key = "first_name", label = "first_name", value = "Captured", hint = "(@p*)" } })
			helpers.assert_eq(#w.pushes, 1)
			helpers.assert_eq({ w.pushes[1].owned, w.pushes[1].app }, { true, "personal_info_editor" })
			helpers.assert_true(rawequal(w.pushes[1].document, w.document))
			helpers.assert_true(w.pushes[1].code:find("if(window.initData) window.initData(", 1, true) == 1)
			helpers.assert_true(not w.logged("could not reach"))
		end)
	end)

	helpers.it("answers a bare ready without a page through the plain evaluator", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.on_message("ready", w.state).pushed, true)
			helpers.assert_eq({ w.pushes[1].owned, w.pushes[1].app }, { false, "personal_info_editor" })
			helpers.assert_eq(w.data().fields[1].value, "Ada")
			helpers.assert_eq(w.send("ready", {}).pushed, true, "a context without epoch names no page")
			helpers.assert_eq(w.captures, 0)
		end)
	end)

	helpers.it("takes the daemon's modules when the state holds none", function()
		World.with(function(w)
			package.loaded["core.ui.ui.webview_manager"] = w.host
			package.loaded["hotstrings.engine.dynamic.manager"] = w.dynamic
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "M:" .. key end }
			for _, state in ipairs({ {}, "no state" }) do
				local answer = w.bridge.on_message("ready", state)
				helpers.assert_eq(answer.pushed, true)
				helpers.assert_eq(answer.data.strings["common.save"], "M:common.save")
			end
			helpers.assert_eq(w.bridge.on_message("ready").pushed, true)
		end)
	end)

	helpers.it("admits and saves a page with the daemon's modules", function()
		World.with(function(w)
			package.loaded["core.ui.ui.webview_manager"] = w.host
			package.loaded["hotstrings.engine.dynamic.manager"] = w.dynamic
			w.state.dyn_hotstrings, w.state.webview_manager = nil, nil
			helpers.assert_eq(w.open().pushed, true)
			helpers.assert_eq(w.save(), { saved = true, reloaded = true, closed = true })
			helpers.assert_eq(#w.saves, 1)
		end)
	end)

	helpers.it("does not take a module that is no table", function()
		World.with(function(w)
			package.loaded["core.ui.ui.webview_manager"] = w.host
			package.loaded["hotstrings.engine.dynamic.manager"] = true
			local answer = w.bridge.on_message("ready", {})
			helpers.assert_eq(answer, { pushed = false })
			helpers.assert_true(w.logged("error bridge.hsPersonalInfo Personal-info initial data could not reach"))
		end)
	end)

	helpers.it("ignores what is no message", function()
		World.with(function(w)
			for _, message in ipairs({ "save", 3, {} }) do
				helpers.assert_eq(w.bridge.on_message(message, w.state), nil)
			end
			helpers.assert_true(not w.logged("Unknown action"))
			helpers.assert_eq(w.send({ action = "bogus" }), nil)
			helpers.assert_true(w.logged("debug bridge.hsPersonalInfo Unknown action: bogus"))
		end)
	end)
end)

helpers.describe("personal info editor: the fields of the payload", function()
	local function build(w, overrides)
		for name, value in pairs(overrides) do w.dynamic[name] = value or nil end
		return w.bridge._build_initial_payload(w.state)
	end

	helpers.it("shows every value as text, without hints it cannot prove", function()
		World.with(function(w)
			local payload = build(w, { get_info = function() return { a = 5, b = false, c = "x" } end })
			helpers.assert_eq({ payload.fields[1].value, payload.fields[2].value, payload.fields[3].value },
				{ "5", "", "x" })
			helpers.assert_eq(payload.fields[1].hint, "")
		end)
	end)

	helpers.it("uses the owner's letters and trigger", function()
		World.with(function(w)
			local payload = build(w, { get_letters = function() return { n = "first_name" } end,
				get_trigger_char = function() return "!" end })
			helpers.assert_eq(payload.fields[1].hint, "(@n!)")
			payload = build(w, { get_trigger_char = false })
			helpers.assert_eq(payload.fields[1].hint, "(@n)")
		end)
	end)

	helpers.it("is nothing without the information", function()
		World.with(function(w)
			helpers.assert_eq(build(w, { get_info = function() return "x" end }), nil)
			helpers.assert_eq(build(w, { get_info = false }), nil)
			w.state.dyn_hotstrings = nil
			package.loaded["hotstrings.engine.dynamic.manager"] = true
			helpers.assert_eq(w.bridge._build_initial_payload(w.state), nil)
		end)
	end)

	helpers.it("falls back on the key without a translation", function()
		World.with(function(w)
			package.loaded["core.i18n.engine.i18n"] = true
			for _, i18n in ipairs({ { get = function() return nil end }, {}, "none" }) do
				w.state.i18n = i18n ~= "none" and i18n or nil
				helpers.assert_eq(build(w, {}).strings["common.cancel"], "common.cancel")
			end
		end)
	end)
end)

--- Contexts and hosts that name no page, though the host would agree with them.
local BAD_PAGES = {
	{ "another window", function(_, context) context.app_name = "other" end },
	{ "a textual epoch", function(w, context) w.epoch = "7"; context.epoch = "7" end },
	{ "epoch zero", function(w, context) w.epoch = 0; context.epoch = 0 end },
	{ "a negative epoch", function(w, context) w.epoch = -1; context.epoch = -1 end },
	{ "a fractional epoch", function(w, context) w.epoch = 7.5; context.epoch = 7.5 end },
	{ "no document", function(w, context) w.document = "doc"; context.document_owner = "doc" end },
	{ "no epoch question", function(w) w.host.current_epoch = nil end },
	{ "no document question", function(w) w.host.document_owner_current = nil end },
	{ "no capture", function(w) w.dynamic.capture_info_edit = nil end },
	{ "no host", function(w) w.state.webview_manager = nil; package.loaded["core.ui.ui.webview_manager"] = true end },
	{ "no information owner", function(w)
		w.state.dyn_hotstrings = nil; package.loaded["hotstrings.engine.dynamic.manager"] = true
	end },
}

helpers.describe("personal info editor: a request that names no page", function()
	for _, case in ipairs(BAD_PAGES) do
		helpers.it("gets nothing: " .. case[1], function()
			World.with(function(w)
				local context = w.context_for({})
				w.document = context.document_owner
				case[2](w, context)
				helpers.assert_eq(w.ready(context), REFUSED)
				helpers.assert_eq(w.captures, 0)
				helpers.assert_eq(#w.pushes, 0)
			end)
		end)
	end

	helpers.it("leaves the open page its right to save", function()
		local cases = { function(c) c.app_name = "other" end, function(c) c.epoch = 0 end,
			function(c) c.epoch = 7.5 end, function(c) c.epoch = -3 end, function(c) c.document_owner = "doc" end,
			function(c) c.epoch = 8 end }
		for index, spoil in ipairs(cases) do
			World.with(function(w)
				w.open()
				local foreign = w.context_for({})
				spoil(foreign)
				helpers.assert_eq(w.ready(foreign), REFUSED, "case " .. index)
				helpers.assert_eq(w.save().saved, true, "case " .. index)
			end)
		end
	end)

	helpers.it("admits the very first page", function()
		World.with(function(w)
			w.epoch = 1
			helpers.assert_eq(w.open().pushed, true)
		end)
	end)

	helpers.it("refuses a raising epoch question, whatever it raises", function()
		World.with(function(w)
			w.hooks.epoch = function() error(7, 0) end
			helpers.assert_eq(w.open(), REFUSED)
			helpers.assert_eq(w.captures, 0)
		end)
	end)

	helpers.it("yields to a page that closes while the epoch is asked", function()
		World.with(function(w)
			w.open()
			w.hooks.epoch = function() w.bridge.on_window_closed(7); return 7 end
			helpers.assert_eq(w.ready(w.context_for({})), REFUSED)
			helpers.assert_eq(w.captures, 1)
		end)
	end)
end)

--- Each way the page stops being the one that was admitted.
local DISRUPTIONS = {
	{ "another window sends", function(_, context) context.app_name = "other" end },
	{ "the epoch differs", function(_, context) context.epoch = 8 end },
	{ "the document differs", function(_, context) context.document_owner = {} end },
	{ "the document question is replaced", function(w) w.host.document_owner_current = function() return true end end },
	{ "the retention question is replaced", function(w) w.host.document_owner_retained = function() return true end end },
	{ "the information owner is replaced", function(w) w.state.dyn_hotstrings = { save_info = w.dynamic.save_info } end },
	{ "the host is replaced", function(w)
		local copy = {}
		for key, value in pairs(w.host) do copy[key] = value end
		w.state.webview_manager = copy
	end },
	{ "the epoch question is replaced", function(w) w.host.current_epoch = function() return 7 end end },
	{ "the page question is replaced", function(w) w.host.page_current = function() return true end end },
	{ "the document is no longer current", function(w) w.hooks.current = function() return "yes" end end },
	{ "the document question raises", function(w) w.hooks.current = function() error(true, 0) end end },
	{ "the epoch question raises", function(w) w.hooks.epoch = function() error(7, 0) end end },
	{ "another epoch is current", function(w) w.hooks.epoch = function() return 8 end end },
	{ "the page is gone", function(w) w.hooks.page = function() return "yes" end end },
	{ "the page question raises", function(w) w.hooks.page = function() error(true, 0) end end },
	{ "the document was let go", function(w) w.hooks.retained = function() return "yes" end end },
	{ "the retention question raises", function(w) w.hooks.retained = function() error(true, 0) end end },
	{ "the page closes at the last question", function(w)
		w.hooks.retained = function() w.bridge.on_window_closed(7); return true end
	end },
}
for _, name in ipairs({ "current_epoch", "page_current", "document_owner_current", "document_owner_retained" }) do
	DISRUPTIONS[#DISRUPTIONS + 1] = { name .. " is replaced at the last question", function(w)
		w.hooks.retained = function() w.host[name] = function() return true end; return true end
	end }
end

helpers.describe("personal info editor: a page that changed cannot save", function()
	for _, case in ipairs(DISRUPTIONS) do
		helpers.it("is refused when " .. case[1], function()
			World.with(function(w)
				w.open()
				case[2](w, w.context)
				helpers.assert_eq(w.save(), UNSAVED)
				helpers.assert_eq(#w.saves, 0)
				helpers.assert_eq(#w.notices, 0, "a page that is not ours is not spoken to")
				helpers.assert_eq(w.reloads, 0)
			end)
		end)
	end

	helpers.it("asks nothing more once the page closed during a question", function()
		local order = { "current", "epoch personal_info_editor" }
		for index, name in ipairs({ "current", "epoch" }) do
			World.with(function(w)
				w.open()
				w.asked = {}
				w.hooks[name] = function()
					w.bridge.on_window_closed(7)
					return name == "current" or 7
				end
				helpers.assert_eq(w.save(), UNSAVED)
				local expected = {}
				for i = 1, index do expected[i] = order[i] end
				helpers.assert_eq(w.asked, expected)
			end)
		end
	end)

	helpers.it("asks nothing about a document the question refused", function()
		World.with(function(w)
			w.open()
			w.asked = {}
			w.hooks.current = function() return false end
			w.save()
			helpers.assert_eq(w.asked, { "current", "current" }, "asked again only to decide on a notice")
		end)
	end)

	helpers.it("needs the page questions before anything is read", function()
		for _, name in ipairs({ "page_current", "document_owner_retained" }) do
			World.with(function(w)
				w.host[name] = nil
				helpers.assert_eq(w.open(), REFUSED)
				helpers.assert_eq(w.captures, 0)
			end)
		end
	end)
end)

helpers.describe("personal info editor: an incomplete or overtaken capture", function()
	local captures = {
		["a raise"] = function() error("x") end,
		["no receipt"] = function() return "r", {}, {}, "*" end,
		["no information"] = function() return {}, "i", {}, "*" end,
		["no letters"] = function() return {}, {}, nil, "*" end,
		["no trigger"] = function() return {}, {}, {}, nil end,
	}
	for label, capture in pairs(captures) do
		helpers.it("shows nothing after " .. label, function()
			World.with(function(w)
				w.dynamic.capture_info_edit = capture
				helpers.assert_eq(w.open(), REFUSED)
				helpers.assert_eq(#w.pushes, 0)
				helpers.assert_eq(w.ready(), REFUSED, "a second ready has nothing either")
				helpers.assert_eq(#w.pushes, 0)
				helpers.assert_eq(w.save().saved, false)
			end)
		end)
	end

	helpers.it("shows nothing when the page closes during the capture", function()
		World.with(function(w)
			local capture = w.dynamic.capture_info_edit
			w.dynamic.capture_info_edit = function()
				w.bridge.on_window_closed(7)
				return capture()
			end
			helpers.assert_eq(w.open(), REFUSED)
		end)
	end)

	helpers.it("keeps no payload an owner could not build", function()
		World.with(function(w)
			w.dynamic.get_info = nil
			helpers.assert_eq(w.open(), { pushed = false })
			helpers.assert_eq(w.ready(), REFUSED)
			helpers.assert_eq(#w.pushes, 0)
		end)
	end)

	helpers.it("encodes nothing for a page closed while the labels are read", function()
		World.with(function(w)
			local encoded = 0
			w.hooks.encode = function() encoded = encoded + 1; return "{}" end
			w.state.i18n.get = function(key) w.bridge.on_window_closed(7); return key end
			helpers.assert_eq(w.open().pushed, false)
			helpers.assert_eq({ encoded, #w.pushes }, { 0, 0 })
		end)
	end)

	helpers.it("pushes nothing to a page closed while the data is encoded", function()
		World.with(function(w)
			w.hooks.encode = function() w.bridge.on_window_closed(7); return "{}" end
			helpers.assert_eq(w.open().pushed, false)
			helpers.assert_eq(#w.pushes, 0)
		end)
	end)
end)

helpers.describe("personal info editor: a push that does not land", function()
	local failures = {
		["the data cannot be encoded"] = function(w) w.hooks.encode = function() error("x") end end,
		["the encoder answers no text"] = function(w) w.hooks.encode = function() return 4 end end,
		["the owned evaluator is no function"] = function(w) w.host.eval_owned_js = "x" end,
		["the host has no evaluator"] = function(w) w.host.eval_js = nil end,
		["the page refuses"] = function(w) w.hooks.eval = function() return 1 end end,
		["the evaluation raises"] = function(w) w.hooks.eval = function() error(true, 0) end end,
		["the page closes meanwhile"] = function(w)
			w.hooks.eval = function() w.bridge.on_window_closed(7); return true end
		end,
	}
	for label, break_it in pairs(failures) do
		helpers.it("reports it and allows no save when " .. label, function()
			World.with(function(w)
				break_it(w)
				helpers.assert_eq(w.open().pushed, false)
				helpers.assert_true(w.logged("error bridge.hsPersonalInfo Personal-info initial data could not reach"))
				helpers.assert_eq(w.save(), UNSAVED)
				helpers.assert_eq(#w.saves, 0)
			end)
		end)
	end

	helpers.it("retries the captured data once, then answers without pushing again", function()
		World.with(function(w)
			w.hooks.eval = function() return false end
			w.open()
			helpers.assert_eq(w.save(), UNSAVED)
			helpers.assert_eq(w.notices, { "dialog.personal_info.save_failed" })
			helpers.assert_eq(w.ready(), REFUSED)
			w.hooks.eval = nil
			helpers.assert_eq(w.ready(), { pushed = true })
			helpers.assert_eq(w.ready(), { pushed = true })
			helpers.assert_eq({ w.captures, #w.pushes }, { 1, 3 })
		end)
	end)

	helpers.it("answers a repeated ready of a page that changed with a refusal", function()
		World.with(function(w)
			w.open()
			w.hooks.page = function() return false end
			helpers.assert_eq(w.ready(), REFUSED)
		end)
	end)
end)
