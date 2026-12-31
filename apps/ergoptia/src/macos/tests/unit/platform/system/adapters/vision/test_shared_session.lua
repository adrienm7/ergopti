--- tests/unit/platform/system/adapters/vision/test_shared_session.lua

--- ==============================================================================
--- MODULE: Screen Vision Session Tests
--- DESCRIPTION:
--- Every feature shares one started service, and each listener hears once what
--- works, whether it registers before or after the answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.system.vision.session"
local SERVICE = "platform.system.vision.screen_vision"
local DIRS = "core.fs._generated.app_dirs"

--- Runs body over a session whose service keeps what was asked of it.
local function with_session(body)
	local state = { starts = {}, refreshes = 0 }
	local service = {
		init = function(options) state.starts[#state.starts + 1] = options end,
		refresh_availability = function(callback) state.refreshes, state.known = state.refreshes + 1, callback end,
	}
	World.with_adapter(MODULE, { modules = { [SERVICE] = service,
		[DIRS] = { macos = { cache_relative = "Library/Caches/example" } } } }, function(session, reported)
		World.with_environment({ HOME = "/Users/alex" }, function() body(session, state, reported, service) end)
	end)
end

helpers.describe("vision session: one service for every feature", function()
	helpers.it("starts at the first use, in the private cache folder", function()
		with_session(function(session, state, _, service)
			helpers.assert_eq(session.started(), false, "nothing starts by itself")
			helpers.assert_true(rawequal(session.service(), service), "the service")
			helpers.assert_eq(session.started(), true, "started")
			helpers.assert_true(rawequal(session.service(), service), "the same service again")
			helpers.assert_eq(state.starts, { { cache_dir = "/Users/alex/Library/Caches/example/vision" } }, "one start")
			helpers.assert_eq(state.refreshes, 1, "its availability is asked once")
			helpers.assert_eq(session.cache_dir(), "/Users/alex/Library/Caches/example/vision", "the folder it names")
		end)
	end)
end)

helpers.describe("vision session: who hears what works", function()
	helpers.it("tells every listener, early or late, past one that raises", function()
		with_session(function(session, state, reported)
			local heard = {}
			local function listener(name) return function(known) heard[#heard + 1] = name .. " " .. known.state end end
			session.on_availability(World.raises)
			session.on_availability(listener("early"))
			session.service()
			helpers.assert_eq(heard, {}, "nothing is known yet")
			state.known({ state = "ready" })
			helpers.assert_eq(heard, { "early ready" }, "the early listener")
			local lines, text = reported()
			helpers.assert_eq(lines, { "error " .. MODULE }, "the listener that raised is reported")
			helpers.assert_contains(text, "native refusal", "with its reason")
			session.on_availability(listener("late"))
			helpers.assert_eq(heard, { "early ready", "late ready" }, "a late listener is told at once, the others not again")
			helpers.assert_eq(reported(), {}, "nothing more to report")
		end)
	end)

	helpers.it("refuses a listener that cannot be called", function()
		with_session(function(session)
			local ok, message = pcall(session.on_availability, "listener")
			helpers.assert_eq(ok, false, "text hears nothing")
			helpers.assert_contains(message, "needs a function", "the reason")
		end)
	end)
end)
