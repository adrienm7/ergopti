--- tests/unit/onboarding/wizard/test_wizard_window_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Window Behaviour Tests
--- DESCRIPTION:
--- Opens, reopens and closes the wizard over recording window and bridge fakes:
--- every refusal of the native window, the retained owners and their cleanup.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.wizard_mutation_fixture")

local with_wizard = Fixture.with_wizard
local CONFIG = Fixture.CONFIG

--- A finish message the answers contract refuses, which closes the wizard.
local function refused_finish()
	return { action = "finish", answers = { locale = "en", config_dir = "", operations = {}, import = "bad" } }
end

local function onboarding_wizard_opening_cases_1()
	helpers.it("opens one window with the manifest geometry and its bridge", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.drain(), { "start Opening onboarding wizard…", "bridge hsOnboarding", "window",
				"success Onboarding wizard opened." })
			local spec = ctx.view.spec
			helpers.assert_eq(spec.delete_on_close, true)
			helpers.assert_eq(spec.frame, { x = 1, y = 2, w = 900, h = 700 })
			helpers.assert_eq(spec.title, "en:onboarding.window_title")
			helpers.assert_eq(spec.style_masks, 112)
			helpers.assert_true(rawequal(spec.usercontent, ctx.bridge))
			helpers.assert_eq(spec.is_current(), true)
			helpers.assert_eq(type(ctx.bridge.callback), "function")
		end)
	end)

	helpers.it("bounds the window by the screen and defaults the style masks", function()
		with_wizard(function(wizard, ctx)
			ctx.screen = { w = 640, h = 480 }
			ctx.hs.webview.windowMasks = {}
			wizard.run_from_menu(CONFIG)
			helpers.assert_eq(ctx.view.spec.frame, { x = 1, y = 2, w = 640, h = 480 })
			helpers.assert_eq(ctx.view.spec.style_masks, 11)
		end)
	end)

	helpers.it("serves no page folder from an unresolved shared tree as the root", function()
		with_wizard(function(_, ctx)
			ctx.shared_root = nil
			package.loaded["onboarding.ui"] = nil
			local wizard = require("onboarding.ui")
			wizard.run(CONFIG)
			helpers.assert_eq(ctx.view.spec.assets_dir, "/")
		end)
	end)

	helpers.it("accepts a bridge message without a body and ignores page requests during creation", function()
		with_wizard(function(wizard, ctx)
			local reads = 0
			ctx.on_strings = function() reads = reads + 1 end
			ctx.build = function(view)
				ctx.post({ action = "previewLocale", locale = "fr" })
				return view
			end
			wizard.run(CONFIG)
			helpers.assert_eq(reads, 0, "no window yet to publish to")
			ctx.bridge.callback(nil)
			ctx.bridge.callback({})
			helpers.assert_eq(ctx.lines("error"), {})
		end)
	end)

	helpers.it("reads nothing for a delivery that runs before its window exists", function()
		with_wizard(function(wizard, ctx)
			ctx.defer = function(work) work.fn(); return true end
			ctx.build = function(view)
				view.spec.on_navigation("didFinishNavigation")
				return view
			end
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.reads, {})
			helpers.assert_eq(#ctx.view.scripts, 0)
		end)
	end)

	helpers.it("run_from_menu reports a refused opening", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard.run_from_menu(""), false)
			helpers.assert_eq(wizard.run_from_menu(CONFIG), true)
		end)
	end)
end

local function onboarding_wizard_opening_cases_2()
	for _, path in ipairs({ "", false, 4 }) do
		helpers.it("refuses the configuration path " .. tostring(path), function()
			with_wizard(function(wizard, ctx)
				helpers.assert_eq(wizard.run(path), false)
				helpers.assert_eq(ctx.drain(), { "error M.run() called with missing config_path." })
			end)
		end)
	end

	for _, case in ipairs({
		{ "the catalogue is unreadable", function(ctx) ctx.catalogue_error = "no catalogue" end,
			"error Onboarding window not opened — no catalogue." },
		{ "no screen answers", function(ctx) ctx.hs.screen.mainScreen = function() return nil end end,
			"error Onboarding window not opened — screen or geometry unavailable." },
		{ "the screen has no frame", function(ctx) ctx.hs.screen.mainScreen = function() return {} end end,
			"error Onboarding window not opened — screen or geometry unavailable." },
		{ "the geometry is missing", function(ctx) ctx.geometry = nil end,
			"error Onboarding window not opened — screen or geometry unavailable." },
		{ "the bridge raises", function(ctx) ctx.new_bridge = function() error("no bridge") end end,
			"error Failed to create usercontent bridge." },
		{ "the bridge is refused", function(ctx) ctx.new_bridge = function() return nil end end,
			"error Failed to create usercontent bridge." },
	}) do
		helpers.it("opens no window when " .. case[1], function()
			with_wizard(function(wizard, ctx)
				case[2](ctx)
				helpers.assert_eq(wizard.run(CONFIG), false)
				local log = ctx.drain()
				helpers.assert_eq(log[#log], case[3])
				helpers.assert_eq(#ctx.views, 0)
			end)
		end)
	end

	helpers.it("opens no window when the window factory cannot load", function()
		with_wizard(function(wizard, ctx)
			local name = "core.ui.ui.builder"
			local previous = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("no factory") end
			local called, opened = pcall(wizard.run, CONFIG)
			package.preload[name] = previous
			helpers.assert_eq(called, true)
			helpers.assert_eq(opened, false)
			local log = ctx.drain()
			helpers.assert_eq(log[#log], "error Failed to load ui_builder module.")
			helpers.assert_eq(#ctx.views, 0)
		end)
	end)

	helpers.it("releases a bridge whose callback cannot be registered", function()
		with_wizard(function(wizard, ctx)
			ctx.bind_error = "bind"
			helpers.assert_eq(wizard.run(CONFIG), false)
			local log = ctx.drain()
			helpers.assert_eq(log[#log - 1], "error Failed to register onboarding bridge callback.")
			helpers.assert_eq(log[#log], "release bridge")
			ctx.bind_error = nil
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.lines("release bridge"), {})
		end)
	end)
end

local function onboarding_wizard_opening_cases_3()
	for _, stage in ipairs({ "registration", "window" }) do
		helpers.it("keeps a bridge it cannot release after a refused " .. stage, function()
			with_wizard(function(wizard, ctx)
				ctx.release_error = "stuck"
				if stage == "registration" then ctx.bind_error = "bind"
				else ctx.build = function() return nil end end
				helpers.assert_eq(wizard.run(CONFIG), false)
				local released = ctx.lines("Failed to release onboarding usercontent callback: stuck")
				helpers.assert_eq(#released, 1)
				helpers.assert_eq(released[1]:find("error Failed to release", 1, true), 1)
				helpers.assert_contains(released[1], "stack traceback")
				ctx.drain()
				ctx.bind_error, ctx.build = nil, nil
				helpers.assert_eq(wizard.run(CONFIG), false, "the retained bridge blocks a second one")
				local log = ctx.drain()
				helpers.assert_eq(log[#log], "error Cannot open onboarding while bridge cleanup remains pending.")
				ctx.release_error = nil
				helpers.assert_eq(wizard.run(CONFIG), true)
				helpers.assert_eq(ctx.drain(), { "release bridge", "start Opening onboarding wizard…",
					"bridge hsOnboarding", "window", "success Onboarding wizard opened." })
			end)
		end)
	end

	helpers.it("keeps a bridge without a release method", function()
		with_wizard(function(wizard, ctx)
			wizard.run(CONFIG)
			ctx.bridge.setCallback = nil
			ctx.view.spec.on_close()
			helpers.assert_eq(ctx.lines("error"), { "error Cannot release onboarding usercontent callback." })
			helpers.assert_eq(wizard.run(CONFIG), false)
		end)
	end)

	for _, case in ipairs({
		{ "raises", function() error("factory", 0) end, "factory" },
		{ "answers nothing", function() return nil end, "nil" },
		{ "answers false", function() return false end, "false" },
	}) do
		helpers.it("releases the bridge when the window factory " .. case[1], function()
			with_wizard(function(wizard, ctx)
				ctx.build = case[2]
				helpers.assert_eq(wizard.run(CONFIG), false)
				local log = ctx.drain()
				helpers.assert_eq(log[#log - 1], "release bridge")
				helpers.assert_contains(log[#log], "error Onboarding webview creation failed: ")
				helpers.assert_contains(log[#log], case[3])
				helpers.assert_eq(ctx.view.spec.is_current(), false)
				ctx.build = nil
				helpers.assert_eq(wizard.run(CONFIG), true)
				helpers.assert_eq(ctx.lines("release bridge"), {})
			end)
		end)
	end

	helpers.it("keeps no window the user closed while it was built", function()
		with_wizard(function(wizard, ctx)
			local current
			ctx.build = function(view)
				view.spec.on_close()
				current = view.spec.is_current()
				return view
			end
			helpers.assert_eq(wizard.run(CONFIG), false)
			helpers.assert_eq(current, false)
			helpers.assert_eq(ctx.lines("release bridge"), { "release bridge" })
			helpers.assert_eq(ctx.lines("delete"), {})
			ctx.build = nil
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(#ctx.views, 2)
		end)
	end)
end

local function onboarding_wizard_opening_cases_4()
	helpers.it("raises the open window instead of opening a second one", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.deferred = {}
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.drain(), { "focus false" })
			helpers.assert_eq(ctx.focus_current(), true)
			helpers.assert_eq(#ctx.views, 1)
			helpers.assert_eq(#ctx.deferred, 0)
			ctx.view.spec.on_close()
			helpers.assert_eq(ctx.focus_current(), false)
		end)
	end)
end

helpers.describe("onboarding wizard opening", function()
	onboarding_wizard_opening_cases_1()
	onboarding_wizard_opening_cases_2()
	onboarding_wizard_opening_cases_3()
	onboarding_wizard_opening_cases_4()
end)





-- ==========================
-- ==========================
-- ======= 1/ Closing =======
-- ==========================
-- ==========================

local function onboarding_wizard_closing_cases_1()
	helpers.it("releases the bridge when the user closes the window", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local view = ctx.view
			view.spec.on_close()
			helpers.assert_eq(ctx.drain(), { "release bridge" })
			helpers.assert_eq(view.spec.is_current(), false)
			view.spec.on_close()
			helpers.assert_eq(ctx.drain(), {})
			helpers.assert_eq(wizard.run("/other/config.toml"), true)
			helpers.assert_eq(#ctx.views, 2)
			view.spec.on_close()
			helpers.assert_eq(ctx.views[2].spec.is_current(), true, "an old window's close leaves the new one")
			helpers.assert_eq(wizard.run("/other/config.toml"), true)
			helpers.assert_eq(#ctx.views, 2)
		end)
	end)

	helpers.it("deletes its window and releases the bridge once", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local bridge, view = ctx.bridge, ctx.view
			ctx.on_delete = function() view.spec.on_close() end
			ctx.post(refused_finish())
			helpers.assert_eq(bridge.released, 1)
			helpers.assert_eq(#ctx.lines("delete"), 1)
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(#ctx.views, 2)
			helpers.assert_eq(bridge.released, 1, "a released bridge is forgotten")
		end)
	end)

	helpers.it("retains the window and bridge a refused deletion leaves", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local bridge, view = ctx.bridge, ctx.view
			local raises = true
			ctx.on_delete = function()
				view.spec.on_close()
				if raises then error("native refusal", 0) end
			end
			ctx.post(refused_finish())
			local refused = ctx.lines("error Onboarding close did not commit; exact WebView retained: native refusal")
			helpers.assert_eq(#refused, 1)
			helpers.assert_contains(refused[1], "stack traceback")
			helpers.assert_eq(bridge.released, 0)
			helpers.assert_eq(view.spec.is_current(), false, "page authority is gone")
			helpers.assert_eq(view.spec.on_navigation("didFinishNavigation"), false)
			ctx.drain()

			helpers.assert_eq(wizard.run("/other/config.toml"), false, "a retained window keeps its source")
			helpers.assert_eq(ctx.drain(), {})
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.drain(), { "focus false" })
			helpers.assert_eq(ctx.focus_current(), false)
			helpers.assert_eq(#ctx.views, 1)

			for _, message in ipairs({ { body = { action = "ready" } }, { body = "finish" }, "finish", {} }) do
				bridge.callback(message)
			end
			bridge.callback(nil)
			helpers.assert_eq(ctx.drain(), {}, "a revoked page only asks for cleanup")

			raises = false
			bridge.callback({ body = { action = "finish" } })
			helpers.assert_eq(ctx.drain(), { "delete", "release bridge" })
			bridge.released = 0
			helpers.assert_eq(wizard.run("/other/config.toml"), true)
			helpers.assert_eq(#ctx.views, 2)
		end)
	end)
end

local function onboarding_wizard_closing_cases_2()
	helpers.it("retries the cleanup on cancel, one at a time", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local bridge = ctx.bridge
			local callback = bridge.callback
			local deletes = 0
			ctx.on_delete = function()
				deletes = deletes + 1
				callback({ body = { action = "cancel" } })
				error("still busy", 0)
			end
			ctx.post(refused_finish())
			helpers.assert_eq(deletes, 1, "a callback during the deletion starts no second one")
			callback({ body = { action = "cancel" } })
			helpers.assert_eq(deletes, 2)
			ctx.on_delete = function() deletes = deletes + 1; callback({ body = { action = "cancel" } }) end
			callback({ body = { action = "cancel" } })
			helpers.assert_eq(deletes, 3)
			helpers.assert_eq(bridge.released, 1)
			callback({ body = { action = "cancel" } })
			helpers.assert_eq(deletes, 3, "nothing is left to clean")
		end)
	end)

	helpers.it("ignores a stale bridge once another wizard is open", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local old = ctx.bridge.callback
			ctx.view.spec.on_close()
			ctx.open()
			old({ body = { action = "finish" } })
			old({ body = { action = "ready" } })
			helpers.assert_eq(ctx.drain(), {})
		end)
	end)

	helpers.it("refuses to close a window that cannot be deleted", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.view.delete = false
			ctx.post(refused_finish())
			helpers.assert_eq(ctx.lines("error Onboarding close refused"),
				{ "error Onboarding close refused; owned WebView has no delete method." })
			helpers.assert_eq(ctx.bridge.released, 0)
			ctx.drain()
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.drain(), { "focus false" })
		end)
	end)

	helpers.it("keeps the bridge it cannot release after deleting the window", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.release_error = "stuck"
			ctx.post(refused_finish())
			ctx.drain()
			helpers.assert_eq(wizard.run(CONFIG), false)
			local log = ctx.drain()
			helpers.assert_eq(log[#log], "error Cannot open onboarding while bridge cleanup remains pending.")
			ctx.release_error = nil
			helpers.assert_eq(wizard.run(CONFIG), true)
		end)
	end)
end

local function onboarding_wizard_closing_cases_3()
	helpers.it("authorises navigation only for the live window", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			local spec = ctx.view.spec
			helpers.assert_eq(spec.on_navigation("didStartNavigation"), true)
			helpers.assert_eq(#ctx.deferred, 0)
			helpers.assert_eq(spec.on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(ctx.drain(), { "debug Navigation finished — injecting initData." })
			helpers.assert_eq(#ctx.deferred, 1)
			helpers.assert_eq(ctx.deferred[1].label, "onboarding.navigation")
			spec.on_close()
			helpers.assert_eq(spec.on_navigation("didFinishNavigation"), false)
			helpers.assert_eq(#ctx.deferred, 1)
		end)
	end)
end

helpers.describe("onboarding wizard closing", function()
	onboarding_wizard_closing_cases_1()
	onboarding_wizard_closing_cases_2()
	onboarding_wizard_closing_cases_3()
end)
