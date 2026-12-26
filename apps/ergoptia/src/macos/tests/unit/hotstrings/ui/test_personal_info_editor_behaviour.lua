--- tests/unit/hotstrings/ui/test_personal_info_editor_behaviour.lua

--- ==============================================================================
--- MODULE: Personal Information Editor Behaviour Tests
--- DESCRIPTION:
--- What the form is sent, what a save hands over, how a refused save is told to
--- the user, and how the window is sized, reused and released.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.personal_info_fixture").with_editor

local KEYS = { "first_name", "last_name", "date_of_birth", "email_address", "work_email_address",
	"phone_number", "phone_number_clean", "street_address", "postal_code", "city", "country", "iban",
	"bic", "credit_card", "social_security_number" }
local LABELS = { "firstname", "lastname", "birthdate", "email", "work_email", "phone_digits",
	"phone_formatted", "street", "postal_code", "city", "country", false, false, "credit_card", "ssn" }





-- ===============================
-- ===============================
-- ======= 1/ The Form ===========
-- ===============================
-- ===============================

helpers.describe("personal information editor: the form", function()
	helpers.it("is sent every field with its label and value, and the button texts", function()
		with_editor(function(world)
			world.open({ first_name = "Ada", postal_code = 1234 })
			world.send({ action = "ready" })
			helpers.assert_contains(table.concat(world.debugged, "\n"), "action='ready'")
			helpers.assert_contains(table.concat(world.infos, "\n"), "shown")
			for index, field in ipairs(world.payload.fields) do
				local key = KEYS[index]
				local label = LABELS[index] and ("personal_info.field_" .. LABELS[index]) or key:upper()
				local value = ({ first_name = "Ada", postal_code = "1234" })[key] or ""
				helpers.assert_eq(field, { key = key, label = label, value = value })
			end
			helpers.assert_eq(#world.payload.fields, #KEYS)
			helpers.assert_eq(world.payload.strings, {
				["editor.personal_info.window_title"] = "editor.personal_info.window_title",
				["common.save"] = "common.save", ["common.cancel"] = "common.cancel" })
			helpers.assert_eq(world.views[1].scripts, { "if(window.initData && !window.__personalInfoInitialized)"
				.. "{window.initData(PAYLOAD);window.__personalInfoInitialized=true;}" })
		end)
	end)

	helpers.it("is empty without stored information", function()
		with_editor(function(world)
			world.open("nothing")
			world.send({ action = "ready" })
			helpers.assert_eq(world.payload.fields[1].value, "")
		end)
	end)

	helpers.it("is filled after the shared hand-off delay once the page loaded", function()
		with_editor(function(world)
			helpers.provide_timings()
			world.open({})
			local navigation = world.options[1].on_navigation
			helpers.assert_eq(navigation("didStartProvisionalNavigation"), true)
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(navigation("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred[1].delay,
				require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(world.deferred[1].label, "personal_info_editor.navigation")
			world.deferred[1].fn()
			helpers.assert_eq(#world.views[1].scripts, 1)
			world.editor.close()
			navigation("didFinishNavigation")
			world.deferred[1].fn()
			helpers.assert_eq({ #world.deferred, #world.views[1].scripts }, { 1, 1 })
		end)
	end)
end)

helpers.describe("personal information editor: the form (2)", function()
	helpers.it("reports each way the page cannot be filled, once", function()
		for _, mode in ipairs({ "raise", "nil" }) do
			with_editor(function(world)
				world.encode = mode
				world.open({})
				world.send({ action = "ready" })
				helpers.assert_eq(#world.views[1].scripts, 0)
				helpers.assert_contains(world.errors[1], "encode")
			end)
		end
		for mode, category in pairs({ raise = "submission raised", refuse = "submission refused" }) do
			with_editor(function(world)
				world.evaluate = mode
				world.open({})
				world.send({ action = "ready" })
				world.send({ action = "ready" })
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_contains(world.errors[1], category)
			end)
		end
		with_editor(function(world)
			world.open({})
			world.send({ action = "ready" })
			world.completion(nil, { code = 0 })
			helpers.assert_eq(#world.errors, 0)
			world.completion(nil, { code = 4 })
			helpers.assert_contains(world.errors[1], "execution failed")
		end)
	end)

	helpers.it("drops what belongs to an opening that was superseded", function()
		with_editor(function(world)
			world.on_encode = function() world.on_encode = nil; world.open({}) end
			world.open({})
			world.send({ action = "ready" })
			helpers.assert_eq(#world.views[1].scripts, 0)
			world.send({ action = "ready" })
			local late = world.completion
			world.open({})
			late(nil, { code = 4 })
			helpers.assert_eq(#world.errors, 0)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Saving =============
-- ===============================
-- ===============================

--- The alert the deferred notice shows.
local function show_notice(world)
	helpers.assert_eq(world.deferred[1].delay, 0)
	helpers.assert_eq(world.deferred[1].label, "personal_info_editor.save_failed")
	helpers.assert_eq(#world.alerts, 0, "never inside the page's callback")
	world.deferred[1].fn()
end

helpers.describe("personal information editor: saving", function()
	helpers.it("hands the values over and closes", function()
		with_editor(function(world)
			world.open({})
			world.send({ action = "save", values = { first_name = "Ada" } })
			helpers.assert_eq(world.saved, { { first_name = "Ada" } })
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_eq(#world.deferred, 0)
		end)
		with_editor(function(world)
			world.open({})
			world.send({ action = "save", values = "x" })
			helpers.assert_eq(world.saved, { {} })
		end)
	end)

	helpers.it("closes on cancel without saving, and ignores anything else", function()
		with_editor(function(world)
			world.open({})
			world.send({ action = "other" })
			world.send("cancel")
			world.callbacks[1](nil)
			helpers.assert_eq(world.views[1].deletes, 0)
			world.send({ action = "cancel" })
			helpers.assert_eq({ world.views[1].deletes, #world.saved }, { 1, 0 })
		end)
	end)

	helpers.it("stays open and tells the user when the save is refused", function()
		for kind, answer in pairs({ refused = function() return "yes" end, raised = function() error("x") end }) do
			with_editor(function(world)
				world.on_save = answer
				world.open({})
				world.send({ action = "save", values = {} })
				helpers.assert_eq(world.views[1].deletes, 0)
				helpers.assert_contains(world.errors[1], kind)
				show_notice(world)
				helpers.assert_eq(world.alerts[1], { "dialog.personal_info.save_failed_title",
					"dialog.personal_info.save_failed", "button.ok", nil, "critical" })
			end)
		end
	end)

	helpers.it("tells the user when nothing can receive the values", function()
		with_editor(function(world)
			world.editor.open({}, nil)
			world.send({ action = "save", values = {} })
			helpers.assert_eq(world.views[1].deletes, 0)
			helpers.assert_contains(world.errors[1], "no save callback")
			show_notice(world)
			helpers.assert_eq(#world.alerts, 1)
		end)
	end)

	helpers.it("logs a notice that cannot be shown or scheduled", function()
		with_editor(function(world)
			world.on_save = function() return false end
			world.alert_fails = true
			world.open({})
			world.send({ action = "save", values = {} })
			helpers.assert_eq(#world.errors, 1)
			world.deferred[1].fn()
			helpers.assert_contains(world.errors[2], "no screen")
			world.schedule_refused = true
			world.send({ action = "save", values = {} })
			helpers.assert_contains(world.errors[#world.errors], "could not be scheduled")
		end)
	end)

	helpers.it("leaves a window reopened during the save as it is", function()
		with_editor(function(world)
			world.on_save = function() world.open({}); return false end
			world.open({})
			world.send({ action = "save", values = {} })
			helpers.assert_eq({ world.views[1].deletes, #world.deferred }, { 0, 0 })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ The Window =========
-- ===============================
-- ===============================

helpers.describe("personal information editor: the window", function()
	helpers.it("is created from the shared page, bounded by the screen", function()
		local cases = {
			{ screen = { w = 2000, h = 1000 }, size = { w = 600, h = 500 } },
			{ screen = { w = 1001, h = 501 }, size = { w = 500, h = 425 } },
			{ screen = {}, geometry = { width = 9000, height = 9000 }, size = { w = 720, h = 765 } },
			{ screen = false, geometry = { width = 9000, height = 9000 }, size = { w = 720, h = 765 } },
		}
		for _, case in ipairs(cases) do
			with_editor(function(world)
				world.screen, world.geometry = case.screen, case.geometry or world.geometry
				helpers.assert_eq(world.open({}), true)
				local options = world.options[1]
				helpers.assert_eq(options.frame, case.size)
				helpers.assert_eq({ world.asked, world.bridge }, { "personal_info_editor", "hsPersonalInfo" })
				helpers.assert_eq(options.title, "editor.personal_info.window_title")
				helpers.assert_eq(options.assets_dir, "/virtual/ui/personal_info_editor/")
				helpers.assert_eq({ options.delete_on_close, options.style_masks }, { true, 11 })
				helpers.assert_eq(options.is_current(), true)
			end)
		end
		with_editor(function(world)
			_G.hs.webview.windowMasks = { titled = 100, closable = 200, resizable = 400 }
			world.open({})
			helpers.assert_eq(world.options[1].style_masks, 700)
		end)
	end)

	helpers.it("keeps the open form and its first callback", function()
		with_editor(function(world)
			world.open({ first_name = "Ada" })
			helpers.assert_eq(world.editor.open({ first_name = "Bob" }, function() error("replaced") end), true)
			helpers.assert_eq({ #world.views, world.focused[1] == world.views[1] }, { 1, true })
			helpers.assert_eq(world.focus_current(), true)
			world.send({ action = "ready" })
			helpers.assert_eq(world.payload.fields[1].value, "Ada")
			world.send({ action = "save", values = {} })
			helpers.assert_eq(#world.saved, 1)
			helpers.assert_eq(world.focus_current(), false)
		end)
	end)

	helpers.it("reports a window that cannot be made, and can be opened again", function()
		for _, arrange in ipairs({ function(w) w.show = "nil" end, function(w) w.show = "raise" end,
			function(w) w.geometry = nil end }) do
			with_editor(function(world)
				arrange(world)
				helpers.assert_eq(world.open({}), false)
				helpers.assert_contains(world.errors[1], "did not commit")
				world.show, world.geometry = nil, { width = 1, height = 1 }
				helpers.assert_eq(world.open({}), true)
			end)
		end
		with_editor(function(world)
			_G.hs.webview.usercontent.new = function() return nil end
			helpers.assert_eq(world.open({}), false)
			_G.hs.webview.usercontent.new = function() error("x") end
			helpers.assert_eq(world.open({}), false)
			helpers.assert_eq({ #world.views, #world.errors }, { 0, 2 })
		end)
	end)

	helpers.it("does not publish a window closed while it was built", function()
		with_editor(function(world)
			world.close_during_show = true
			helpers.assert_eq(world.open({}), false)
			helpers.assert_eq(world.views[1].deletes, 1)
			world.close_during_show = false
			helpers.assert_eq(world.open({}), true)
			helpers.assert_eq(#world.views, 2)
		end)
	end)
end)

helpers.describe("personal information editor: the window (2)", function()
	helpers.it("is released when the user closes it", function()
		with_editor(function(world)
			world.open({})
			world.options[1].on_close()
			helpers.assert_eq(world.views[1].deletes, 0)
			helpers.assert_eq(world.open({}), true)
			helpers.assert_eq(#world.views, 2)
		end)
	end)

	helpers.it("retries a refused release before opening another", function()
		for _, refusal in ipairs({ "refuse_delete", "refuse_release" }) do
			with_editor(function(world)
				world.open({})
				world[refusal] = true
				helpers.assert_eq(world.editor.close(), false)
				helpers.assert_contains(world.errors[1], refusal == "refuse_delete" and "WebView retained"
					or "controller retained")
				helpers.assert_eq(world.open({}), false)
				helpers.assert_eq(#world.views, 1)
				world[refusal] = false
				helpers.assert_eq(world.open({}), true)
				helpers.assert_eq(#world.views, 2)
				helpers.assert_eq(world.editor.close(), true)
			end)
		end
	end)
end)
