--- tests/unit/ai/engine/remote_api/test_remote_transport_error_unshown.lua

--- ==============================================================================
--- MODULE: Transport Errors Stay In The Log (macOS)
--- DESCRIPTION:
--- When a request never reached its provider, the detail handed to the caller
--- holds a message only when the provider wrote one: the error of a library is
--- not shown as its words. The log may name it; a prediction's line withholds it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local OFFLINE = "connection reset by fixture"

--- Answers the last request as a transport that failed before any response.
local function drop(world)
	world.last().done({ ok = false, status = 0, body = "", error = OFFLINE })
end

helpers.describe("remote failure: a transport error is no message of the provider", function()
	helpers.it("leaves the message of a failed prediction empty", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			local failed, failures = Cases.recorder()
			world.remote.request_raw("m", "Be brief.", "Hi", "", 0, 10, function() end, failed)
			drop(world)
			helpers.assert_eq(#failures, 1)
			helpers.assert_eq(failures[1][1], { reason = "http_0", status = 0, message = "" })
			helpers.assert_eq(world.logged("error", OFFLINE), 0)
		end)
	end)

	helpers.it("leaves the message of a failed Backboard request empty", function()
		World.with(nil, function(world)
			world.select({ id = "b", provider = "backboard", token = "bb", model = "openai/m" })
			local failed, failures = Cases.recorder()
			world.remote.request_raw(nil, "sys", "text", "", 0, 8, error, failed)
			drop(world)
			helpers.assert_eq(#failures, 1)
			helpers.assert_eq(failures[1][1], { reason = "assistant_http_0", status = 0, message = "" })
			helpers.assert_eq(world.logged("error", OFFLINE), 1)
		end)
	end)

	helpers.it("leaves the message of a stopped local server's notice empty", function()
		World.with(nil, function(world)
			local noticed, notices = Cases.recorder()
			require("ai.engine.local_servers.local_servers").set_failure_handler(noticed)
			local failed, failures = Cases.recorder()
			world.remote.request_chat("lmstudio", "m", { messages = {} }, function() end, failed)
			drop(world)
			helpers.assert_eq({ #failures, #notices }, { 1, 1 })
			helpers.assert_eq(notices[1][1], "lmstudio")
			helpers.assert_eq(notices[1][3], { status = 0, message = "", model = "m" })
			helpers.assert_eq(world.logged("error", OFFLINE), 1)
		end)
	end)
end)

return true
