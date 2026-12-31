--- tests/unit/hotstrings/ui/test_hotstrings_config_lifecycle.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Lifecycle Tests
--- DESCRIPTION:
--- How the delay and color window is created, reused and released, and what
--- happens when the system refuses one of those steps.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_window = require("tests.support.hotstrings.config_window_fixture").with_window
local Fixture = require("tests.support.hotstrings.editor_window_fixture")
local observe_factory, watched_bridge = Fixture.observe_factory, Fixture.watched_bridge

--- Runs the real controller with its factory and focus observable.
local function with_factory(run)
	with_window(function(window, state)
		local world = { window = window, state = state }
		observe_factory(world)
		run(world)
	end)
end

helpers.describe("hotstring settings window: creation", function()
	helpers.it("opens the shared page in a titled window and sends it the state once loaded", function()
		with_factory(function(world)
			local logged = {}
			local logger = package.loaded["core.logger.engine.logger"]
			local function record(_, message, ...) logged[#logged + 1] = string.format(message, ...) end
			logger.info, logger.debug = record, record
			world.window.setup({ personal_dir = "/mine", extensions_dir = "/ext" })
			helpers.assert_eq(world.window.open(), true)
			local text = table.concat(logged, "\n")
			helpers.assert_contains(text, "'/mine'")
			helpers.assert_contains(text, "'/ext'")
			helpers.assert_contains(text, "window opened")
			local options = world.state.options[1]
			helpers.assert_eq(options.title, "hs_config.window_title")
			helpers.assert_eq(options.assets_dir, "/virtual/ui/hotstrings_config_window/")
			helpers.assert_eq(options.style_masks, { "titled", "closable", "resizable", "utility" })
			helpers.assert_eq(options.frame, { w = 10, h = 10 })
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.is_current(), true)
			helpers.assert_eq(world.window.window(), world.state.views[1])
			helpers.assert_eq(options.on_navigation("didStartProvisionalNavigation"), true)
			helpers.assert_eq(world.state.views[1].javascript, 0)
			helpers.assert_eq(options.on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(world.state.views[1].javascript, 1)
		end)
	end)

	helpers.it("brings an open window forward instead of making another", function()
		with_factory(function(world)
			world.window.open()
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(#world.state.views, 1)
			helpers.assert_eq(world.focused, { world.state.views[1] })
			helpers.assert_eq(world.raised, false, "it is not kept above other applications")
			helpers.assert_eq(world.focus_current(), true)
			world.window.close()
			helpers.assert_eq(world.focus_current(), false)
		end)
	end)

	helpers.it("creates nothing without a geometry or a bridge", function()
		with_factory(function(world)
			package.loaded["core.ui.ui.builder"].get_app_geometry = function() return nil end
			local bridges = 0
			_G.hs.webview.usercontent.new = function() bridges = bridges + 1 end
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_eq({ bridges, #world.state.views }, { 0, 0 })
		end)
		for _, answer in ipairs({ function() return nil end, function() error("x") end }) do
			with_factory(function(world)
				_G.hs.webview.usercontent.new = answer
				helpers.assert_eq(world.window.open(), false)
				helpers.assert_eq(#world.state.views, 0)
				helpers.assert_eq(#world.state.errors, 1)
				helpers.assert_contains(world.state.errors[1], "usercontent bridge")
			end)
		end
	end)

	helpers.it("releases a bridge whose callback is refused, or says it cannot", function()
		with_factory(function(world)
			local released = 0
			_G.hs.webview.usercontent.new = function()
				return { setCallback = function(_, callback)
					if callback then error("refused") end
					released = released + 1
				end }
			end
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_eq(released, 1)
			helpers.assert_contains(world.state.errors[1], "Failed to register")
			_G.hs.webview.usercontent.new = function() return {} end
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_contains(world.state.errors[#world.state.errors], "Cannot release")
			helpers.assert_eq(#world.state.views, 0)
		end)
	end)
end)

helpers.describe("hotstring settings window: creation (2)", function()
	helpers.it("reports a window the factory does not give, and retries", function()
		with_factory(function(world)
			world.show_nil = true
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_eq(#world.state.errors, 0)
			world.show_nil = false
			helpers.assert_eq(world.window.open(), true)
		end)
		with_factory(function(world)
			world.state.throw_after_create = true
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_contains(world.state.errors[1], "Failed to create hotstrings config webview")
			helpers.assert_eq(world.state.views[1].deletes, 1)
		end)
		with_factory(function(world)
			world.state.close_during_show = true
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_eq(#world.state.errors, 0, "closing it is not a failure")
		end)
	end)

	helpers.it("refuses to open or close while it is being built", function()
		with_factory(function(world)
			local nested
			world.on_show = function()
				world.on_show = nil
				nested = world.window.open()
			end
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.state.views, 1)
		end)
		with_factory(function(world)
			local closed
			world.on_show = function() closed = world.window.close() end
			helpers.assert_eq(world.window.open(), false, "a canceled window is not shown")
			helpers.assert_eq(closed, false)
			helpers.assert_eq(world.state.views[1].deletes, 1, "the canceled window is deleted")
			helpers.assert_eq(world.window.window(), nil)
		end)
	end)

	helpers.it("sizes the window from its own manifest entry and names the page's bridge", function()
		with_factory(function(world)
			local names = {}
			local new = _G.hs.webview.usercontent.new
			_G.hs.webview.usercontent.new = function(name)
				names[#names + 1] = name
				return new(name)
			end
			package.loaded["core.ui.ui.builder"].get_app_geometry = function(id)
				return id == "hotstrings_config_window" and { width = 30, height = 20 } or nil
			end
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(world.state.options[1].frame, { w = 30, h = 20 })
			helpers.assert_eq(names, { "hotstrings_config_bridge" })
		end)
	end)
end)

helpers.describe("hotstring settings window: release", function()
	helpers.it("releases the window the user closed, and opens a new one", function()
		with_factory(function(world)
			world.window.open()
			world.state.options[1].on_close()
			helpers.assert_eq(world.window.window(), nil)
			helpers.assert_eq(world.state.views[1].deletes, 0, "the system already removed it")
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(#world.state.views, 2)
		end)
	end)

	helpers.it("keeps a window whose delete fails and opens no second one", function()
		with_factory(function(world)
			world.window.open()
			world.state.refuse_delete = true
			helpers.assert_eq(world.window.close(), false)
			helpers.assert_eq(world.window.window(), nil)
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_eq(#world.state.views, 1)
			world.state.refuse_delete = false
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(#world.state.views, 2)
		end)
	end)

	helpers.it("retains a view without delete until it has one", function()
		with_factory(function(world)
			world.window.open()
			local view = world.state.views[1]
			local delete = view.delete
			view.delete = false
			helpers.assert_eq(world.window.close(), false)
			helpers.assert_contains(world.state.errors[1], "no delete method")
			view.delete = delete
			helpers.assert_eq(world.window.close(), true)
			helpers.assert_eq(view.deletes, 1)
			helpers.assert_eq(world.window.close(), true)
			helpers.assert_eq(view.deletes, 1)
		end)
	end)

	helpers.it("retains a bridge it cannot release, and opens again once it can", function()
		with_factory(function(world)
			local refuse = true
			_G.hs.webview.usercontent.new = function()
				return { setCallback = function(_, callback)
					if not callback and refuse then error("refused") end
				end }
			end
			world.window.open()
			helpers.assert_eq(world.window.close(), false)
			helpers.assert_eq(world.window.open(), false)
			helpers.assert_contains(table.concat(world.state.errors, "\n"), "Failed to release")
			helpers.assert_contains(world.state.errors[#world.state.errors], "cleanup remains pending")
			helpers.assert_eq(#world.state.views, 1)
			refuse = false
			helpers.assert_eq(world.window.close(), true)
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(world.state.views[1].deletes, 1)
		end)
	end)

	helpers.it("refuses a second close or an opening while the first close runs", function()
		with_factory(function(world)
			world.window.open()
			local nested, reopened
			world.state.views[1].delete = function()
				nested = world.window.close()
				reopened = world.window.open()
			end
			helpers.assert_eq(world.window.close(), true)
			helpers.assert_eq({ nested, reopened }, { false, false })
			helpers.assert_eq(#world.state.views, 1)
		end)
	end)
end)

helpers.describe("hotstring settings window: release (2)", function()
	helpers.it("refuses setup options that are not a table", function()
		with_factory(function(world)
			world.window.setup("dir")
			helpers.assert_eq(#world.state.errors, 1)
			world.window.setup(nil)
			helpers.assert_eq(#world.state.errors, 2)
			helpers.assert_contains(world.state.errors[1], "must be a table")
		end)
	end)
end)

helpers.describe("hotstring settings window: native callbacks out of turn", function()
	helpers.it("releases the bridge once, on a failed build and on a user close", function()
		with_factory(function(world)
			watched_bridge(world)
			world.show_nil = true
			world.window.open()
			helpers.assert_eq(world.releases, 1)
			world.show_nil = false
			world.window.open()
			helpers.assert_eq(world.state.options[1].on_webview_created(world.state.views[1]), true)
			world.state.options[1].on_close()
			helpers.assert_eq(world.releases, 2)
			world.window.close()
			helpers.assert_eq(world.releases, 2)
		end)
	end)

	helpers.it("deletes a window that failed to build only once", function()
		with_factory(function(world)
			world.state.close_during_show = true
			helpers.assert_eq(world.window.open(), false)
			world.state.close_during_show = false
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(world.state.views[1].deletes, 1)
		end)
	end)

	helpers.it("keeps a bridge that lost its release method", function()
		with_factory(function(world)
			watched_bridge(world)
			world.window.open()
			world.bridge.setCallback = nil
			helpers.assert_eq(world.window.close(), false)
		end)
	end)

	helpers.it("refuses a close made while the bridge is being released", function()
		with_factory(function(world)
			watched_bridge(world)
			world.window.open()
			local nested
			world.on_release = function()
				world.on_release = nil
				nested = world.window.close()
			end
			helpers.assert_eq(world.window.close(), true)
			helpers.assert_eq({ nested, world.releases }, { false, 1 })
		end)
	end)

	helpers.it("ignores a message posted while the window is being built", function()
		with_factory(function(world)
			local answer
			world.on_show = function()
				world.on_show = nil
				answer = world.state.callbacks[1]({ body = { action = "set_delay", ms = 5, category = "rolls" } })
			end
			world.window.open()
			helpers.assert_eq({ answer, world.state.writes }, { false, 0 })
		end)
	end)
end)

helpers.describe("hotstring settings window: native callbacks out of turn (2)", function()
	helpers.it("keeps a window whose delete reports the close and then fails", function()
		with_factory(function(world)
			world.window.open()
			local view = world.state.views[1]
			view.delete = function()
				world.state.options[1].on_close()
				error("refused")
			end
			helpers.assert_eq(world.window.close(), false)
			helpers.assert_eq(world.window.open(), false, "the window is still there")
			helpers.assert_eq(#world.state.views, 1)
			world.state.options[1].on_close()
			helpers.assert_eq(world.window.open(), true, "the user closed it since")
		end)
	end)

	helpers.it("says only once per try that a window has no delete method", function()
		with_factory(function(world)
			world.window.open()
			world.state.views[1].delete = false
			helpers.assert_eq(world.window.close(), false)
			helpers.assert_eq(#world.state.errors, 1)
		end)
	end)

	helpers.it("reports the closed window's late messages once", function()
		with_factory(function(world)
			local debugged = 0
			package.loaded["core.logger.engine.logger"].debug = function() debugged = debugged + 1 end
			world.window.open()
			local bridge = world.state.callbacks[1]
			world.window.close()
			bridge({ body = { action = "close" } })
			bridge({ body = { action = "close" } })
			helpers.assert_eq(debugged, 1)
		end)
	end)
end)
