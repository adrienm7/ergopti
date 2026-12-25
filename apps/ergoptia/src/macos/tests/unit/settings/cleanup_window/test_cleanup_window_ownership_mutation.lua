--- tests/unit/settings/cleanup_window/test_cleanup_window_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Configuration Cleanup Window Ownership
--- DESCRIPTION:
--- Reopen, close ownership and bridge requests of settings/ui/cleanup.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.cleanup_window.fixture")
local with_host = Fixture.with_host
local messages = Fixture.messages
local request = Fixture.request

local function register_close_cases()
	helpers.it("focuses the existing window while it stays current", function()
		with_host(function(host, world)
			host.open({})
			world.focus_result = true
			helpers.assert_eq(host.open({}), true)
			helpers.assert_eq(#world.sessions, 1)
			helpers.assert_true(world.focuses[1].view == world.views[1])
			helpers.assert_eq(world.focuses[1].flag, false)
			helpers.assert_eq(world.focuses[1].options.is_current(), true)
			world.focus_result = "yes"
			helpers.assert_eq(host.open({}), false)
			world.shown[1].on_close()
			helpers.assert_eq(world.focuses[1].options.is_current(), false)
			helpers.assert_eq(world.shown[1].is_current(), false)
		end)
	end)

	helpers.it("refuses a second open while the first window is not yet created", function()
		with_host(function(host, world)
			local nested
			world.show = function(options)
				nested = host.open({})
				local view = world.new_view()
				options.on_webview_created(view)
				return view
			end
			helpers.assert_eq(host.open({}), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.focuses, 0)
		end)
	end)

	helpers.it("closes once through the native window callback", function()
		with_host(function(host, world)
			host.open({})
			world.shown[1].on_close()
			world.shown[1].on_close()
			helpers.assert_eq(world.sessions[1].closed, 1)
			helpers.assert_eq(#world.releases, 1)
			helpers.assert_eq(world.releases[1].view, nil)
			helpers.assert_eq(messages(world, "info"), { "Configuration cleanup window closed." })
			helpers.assert_eq(host.open({}), true)
			helpers.assert_eq(#world.sessions, 2)
			helpers.assert_eq(#world.releases, 1, "a settled release is not retried")
		end)
	end)
end

local function register_bridge_cases()
	helpers.it("keeps a refused native close and retries it before reopening", function()
		with_host(function(host, world)
			host.open({})
			world.release_result = false
			request(world, { action = "close", session = "" })
			helpers.assert_eq(messages(world, "error"), { "Configuration cleanup retained native close ownership." })
			helpers.assert_eq(messages(world, "info"), {})
			local retained = world.releases[1]
			helpers.assert_true(retained.view == world.views[1])
			helpers.assert_eq(host.open({}), false)
			helpers.assert_eq(#world.sessions, 1)
			helpers.assert_true(world.releases[2] == retained)
			world.release_result = true
			helpers.assert_eq(host.open({}), true)
			helpers.assert_true(world.releases[3] == retained)
			helpers.assert_eq(#world.sessions, 2)
			world.focus_result = true
			host.open({})
			helpers.assert_eq(#world.releases, 3)
		end)
	end)

	helpers.it("accepts a close request only for this window's session", function()
		with_host(function(host, world)
			host.open({})
			for _, payload in ipairs({ { action = "close" }, { action = "close", session = "x" },
				{ action = "scan", session = "" }, "close" }) do
				request(world, payload, nil)
				helpers.assert_eq(world.sessions[1].closed, 0)
			end
			request(world, { action = "scan" }, { session = "tok", keys = { "a" } })
			request(world, { action = "close", session = "other" }, nil)
			helpers.assert_eq(world.sessions[1].closed, 0)
			request(world, { action = "close", session = "tok" }, { session = "tok" })
			helpers.assert_eq(world.sessions[1].closed, 1)
			helpers.assert_eq(#world.releases, 1)
			helpers.assert_true(world.releases[1].view == world.views[1], "a page close deletes the native view")
			helpers.assert_eq(#world.scripts, 1, "nothing is delivered after the close")
		end)
	end)

	helpers.it("passes each table body to the session and ignores a retired bridge", function()
		with_host(function(host, world)
			host.open({})
			local payload = { action = "scan" }
			world.bridge({ body = payload })
			world.bridge("not a message")
			helpers.assert_true(world.sessions[1].requests[1].payload == payload)
			helpers.assert_eq(world.sessions[1].requests[2], {})
			local bridge = world.bridge
			world.shown[1].on_close()
			bridge({ body = payload })
			helpers.assert_eq(#world.sessions[1].requests, 2)
		end)
	end)

	helpers.it("logs a raising session request without closing", function()
		with_host(function(host, world)
			host.open({})
			world.handle = function() error("session broke") end
			world.bridge({ body = { action = "close", session = "" } })
			helpers.assert_eq(world.sessions[1].closed, 0)
			local errors = messages(world, "error")
			helpers.assert_true(errors[1]:find("^Configuration cleanup request failed: ") ~= nil, errors[1])
			helpers.assert_true(errors[1]:find("session broke", 1, true) ~= nil, errors[1])
			helpers.assert_eq(errors[1]:sub(-1), ".")
			helpers.assert_true(errors[1]:find("stack traceback", 1, true) ~= nil, errors[1])
		end)
	end)
end

helpers.describe("cleanup window ownership", function()
	register_close_cases()
	register_bridge_cases()
end)
