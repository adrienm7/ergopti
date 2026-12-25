--- tests/unit/platform/system/vision/test_vision_session.lua

--- ==============================================================================
--- MODULE: One Screen Vision For Every Feature
--- DESCRIPTION:
--- The service refuses a second start, so the features that read the screen ask
--- the session for it: the first one starts it, the others receive it running.
--- ==============================================================================

local helpers = require("tests.helpers")

local SERVICE = "platform.system.vision.screen_vision"

--- Runs a body over a private session and a service that counts its starts.
local function with_session(body)
	local starts = 0
	local service = { init = function() starts = starts + 1 end }
	local loaded = package.loaded[SERVICE]
	package.loaded[SERVICE] = service
	local ok, failure = pcall(function()
		body(helpers.fresh_module("platform.system.vision.session"), service, function() return starts end)
	end)
	package.loaded[SERVICE] = loaded
	if not ok then error(failure, 0) end
end

helpers.describe("screen vision session", function()
	helpers.it("starts the service for the first feature only", function()
		with_session(function(session, service, starts)
			helpers.assert_eq({ session.started(), starts() }, { false, 0 }, "nothing starts before a feature asks")
			for _ = 1, 2 do helpers.assert_true(session.service() == service, "each feature receives the service") end
			helpers.assert_eq({ session.started(), starts() }, { true, 1 })
		end)
	end)
end)
