--- tests/unit/updater/engine/test_feed_handoff_answers.lua

--- ==============================================================================
--- MODULE: Feed Hand-Off Answers (macOS)
--- DESCRIPTION:
--- The feed-only route to Sparkle names only the newest offered tag of a real
--- tag list, matches a posted tag exactly and reports the launcher's answer.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs one case with a fake launcher behind a fresh hand-off.
local function with_handoff(answer, case)
	helpers.with_stub_scope({ "updater.adapters.update_launcher", "updater.engine.feed_handoff" }, function()
		local requests = {}
		package.loaded["updater.adapters.update_launcher"] = {
			request_check = function(channel)
				requests[#requests + 1] = channel
				return answer
			end,
		}
		case(require("updater.engine.feed_handoff"), requests)
	end)
end

--- A registry that would offer whatever it is asked about.
local REGISTRY = {
	pick_latest = function() return 1 end,
	should_offer = function() return true end,
}

helpers.describe("feed hand-off answers", function()
	helpers.it("offers nothing without a tag list", function()
		with_handoff(true, function(Handoff)
			helpers.assert_nil(Handoff.newest_offered(REGISTRY, nil, "main", "1.0.0", "main"))
			helpers.assert_nil(Handoff.newest_offered(REGISTRY, "v2.0.0", "main", "1.0.0", "main"))
			helpers.assert_eq(Handoff.newest_offered(REGISTRY, { "v2.0.0" }, "main", "1.0.0", "main"), "v2.0.0")
		end)
	end)

	helpers.it("matches only the tag it offered", function()
		with_handoff(true, function(Handoff)
			helpers.assert_eq(Handoff.is_newest("v2.0.0", "v2.0.0"), true)
			helpers.assert_eq(Handoff.is_newest("v1.9.0", "v2.0.0"), false)
			helpers.assert_eq(Handoff.is_newest(nil, "v2.0.0"), false)
			helpers.assert_eq(Handoff.is_newest("v2.0.0", nil), false)
		end)
	end)

	helpers.it("sends the channel to Sparkle and reports whether it was accepted", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			with_handoff(case[1], function(Handoff, requests)
				helpers.assert_eq(Handoff.request("dev"), case[2], tostring(case[1]))
				helpers.assert_eq(requests, { "dev" })
			end)
		end
	end)
end)
