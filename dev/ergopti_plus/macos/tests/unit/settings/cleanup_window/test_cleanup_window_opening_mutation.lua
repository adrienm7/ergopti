--- tests/unit/settings/cleanup_window/test_cleanup_window_opening_mutation.lua

--- ==============================================================================
--- MODULE: Configuration Cleanup Window Opening
--- DESCRIPTION:
--- Exact window options and failure reporting of settings/ui/cleanup.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.cleanup_window.fixture")
local SCOPE = Fixture.SCOPE
local OPEN_FAILED = Fixture.OPEN_FAILED
local with_host = Fixture.with_host
local messages = Fixture.messages

local function register_window_cases()
	helpers.it("creates one centred, sized window on the shared page", function()
		with_host(function(host, world)
			local options = { path = "/cfg" }
			helpers.assert_eq(host.open(options), true)
			helpers.assert_true(world.sessions[1].options == options)
			helpers.assert_eq(world.geometry_id, "config_cleanup")
			helpers.assert_eq(world.bridge_name, "config_cleanup_bridge")
			local shown = world.shown[1]
			helpers.assert_eq(shown.frame, { x = 300, y = 200, w = 600, h = 400 })
			helpers.assert_eq(shown.delete_on_close, true)
			helpers.assert_eq(shown.app_id, "config_cleanup")
			helpers.assert_eq(shown.style_masks, 11)
			helpers.assert_eq(shown.assets_dir, "/shared/ui/config_cleanup/")
			helpers.assert_true(shown.usercontent == world.bridges[1])
			helpers.assert_eq(shown.allow_new_windows, false)
			helpers.assert_eq(shown.is_current(), true)
			helpers.assert_eq(world.releases, {}, "nothing is released before a close")
			helpers.assert_eq(world.lines, {
				{ "start", SCOPE, "Opening configuration cleanup…" },
				{ "success", SCOPE, "Configuration cleanup window opened." },
			})
		end)
	end)

	helpers.it("clamps the window to a small screen", function()
		with_host(function(host, world)
			world.screen = { x = 0, y = 0, w = 500, h = 300 }
			host.open({})
			helpers.assert_eq(world.shown[1].frame, { x = 0, y = 0, w = 500, h = 300 })
		end)
	end)

	helpers.it("fails closed with the missing native piece named", function()
		local cases = {
			{ function(w) w.geometry = nil end, "configuration cleanup geometry is missing\nstack" },
			{ function(w) w.screen = false end, "the main screen is unavailable\nstack" },
			{ function(w) w.no_bridge = true end, "cleanup bridge creation failed\nstack" },
			{ function(w) w.set_callback_result = false end, "cleanup bridge callback was refused\nstack" },
			{ function() _G.hs.webview.windowMasks = nil end, "native window styles are unavailable\nstack" },
			{ function(w) w.show = function() return nil end end, "nil" },
			{ function(w) w.show = function() return false end end, "false" },
			{ function(w) w.show = function() error("factory broke") end end, "factory broke" },
		}
		for _, case in ipairs(cases) do
			with_host(function(host, world)
				case[1](world)
				helpers.assert_eq(host.open({}), false, case[2])
				local errors = messages(world, "error")
				helpers.assert_eq(#errors, 1, case[2])
				helpers.assert_true(errors[1]:find(OPEN_FAILED) ~= nil, errors[1])
				helpers.assert_true(errors[1]:find(case[2], 1, true) ~= nil, errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
				helpers.assert_eq(world.sessions[1].closed, 1)
				helpers.assert_eq(#world.releases, 1)
				helpers.assert_eq(messages(world, "success"), {})
			end)
		end
	end)
end

local function register_creation_race_cases()
	helpers.it("accepts a bridge registration answering nothing", function()
		with_host(function(host, world)
			world.set_callback_result = nil
			helpers.assert_eq(host.open({}), true)
		end)
	end)

	helpers.it("fails when the window closed while it was being built", function()
		with_host(function(host, world)
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				options.on_close()
				return view
			end
			helpers.assert_eq(host.open({}), false)
			helpers.assert_eq(world.sessions[1].closed, 1)
			helpers.assert_eq(#world.releases, 1)
			helpers.assert_eq(world.releases[1].view, nil, "a natively closed view is not deleted again")
		end)
	end)

	helpers.it("rejects a native window created after the owner was retired", function()
		with_host(function(host, world)
			local created
			world.show = function(options)
				options.on_close()
				created = options.on_webview_created(world.new_view())
				return nil
			end
			host.open({})
			helpers.assert_eq(created, false)
		end)
	end)
end

helpers.describe("cleanup window opening", function()
	register_window_cases()
	register_creation_race_cases()
end)
