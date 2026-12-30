--- tests/unit/ai/engine/prediction/pipeline/test_app_filter_plain_identifiers.lua

--- ==============================================================================
--- MODULE: Application Filter Plain Identifiers
--- DESCRIPTION:
--- A plain exclusion equal to the bundle identifier of the focused application
--- holds whatever the identifier looks like: one word without a dot included,
--- and with an application name that says something else.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.app_filter_fixture")

--- Whether an application with this identifier is held back by a plain exclusion.
local function excluded(bundle, exclusion)
	local blocked
	Fixture.with_filter(function(filter, desktop)
		desktop.front = Fixture.application({
			bundle = bundle, path = "/Applications/Other.app", name = "Another name", pid = 9,
		})
		blocked = filter.is_blocked({}, { exclusion }, false, false)
	end)
	return blocked
end

helpers.describe("application filter: a plain bundle identifier", function()
	helpers.it("holds back the application it names, in any case", function()
		for _, bundle in ipairs({ "com.tiny.Slack", "slack", "x", "mutated", "org.gnu.Emacs-29" }) do
			helpers.assert_eq(excluded(bundle, bundle), true, bundle)
			helpers.assert_eq(excluded(bundle, bundle:upper()), true, bundle)
		end
	end)

	helpers.it("lets every other application through", function()
		for _, bundle in ipairs({ "com.tiny.Slack", "slack", "", "mutated" }) do
			helpers.assert_eq(excluded(bundle, "com.other"), false, bundle)
			helpers.assert_eq(excluded(bundle, ""), false, bundle)
		end
	end)
end)
