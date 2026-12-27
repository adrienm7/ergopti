--- tests/unit/settings/scope/test_reset_failure_refusals.lua

--- ==============================================================================
--- MODULE: Reset Failure Message Refusals
--- DESCRIPTION:
--- A report the composition cannot explain raises, naming what is missing,
--- instead of showing a guessed reason; a translation that opens on its
--- placeholder is still filled.
--- ==============================================================================

local helpers = require("tests.helpers")
local ResetFailure = require("settings.engine.publication.reset_failure")

local function echo(key) return key end

--- Asserts that composing the message raises an error naming `expected`.
local function refused(report, translate, expected)
	local ok, err = pcall(ResetFailure.message, report, translate)
	helpers.assert_eq(ok, false, "accepted a report without " .. expected)
	helpers.assert_true(tostring(err):find(expected, 1, true) ~= nil,
		"the refusal does not name " .. expected .. ": " .. tostring(err))
end

helpers.describe("reset failure message", function()
	helpers.it("fills a translation that opens on its placeholder", function()
		local texts = { ["dialog.reset_defaults.failed_title"] = "Title",
			["dialog.reset_defaults.failed"] = "{1}!",
			["dialog.reset_defaults.reason.commit"] = "{1} said {2}" }
		local title, message = ResetFailure.message({ point = "commit", kind = "refused", failed = "gestures" },
			function(key) return texts[key] end)
		helpers.assert_eq({ title, message }, { "Title", "gestures said refused!" })
	end)

	helpers.it("refuses a missing report or locale lookup", function()
		refused(nil, echo, "composition report")
		refused({ point = "commit", kind = "refused", failed = "gestures" }, nil, "locale lookup")
	end)

	helpers.it("refuses an unknown failure point", function()
		refused({ point = "later", kind = "refused", scope = "global" }, echo, "no typed failure point: later")
	end)

	helpers.it("refuses a report without a failure kind", function()
		for _, kind in ipairs({ false, "", 4 }) do
			refused({ point = "acquire", kind = kind or nil, scope = "global" }, echo,
				"no failure kind for point acquire")
		end
	end)

	helpers.it("refuses a report that names no scope", function()
		for _, subject in ipairs({ false, "", 4 }) do
			refused({ point = "commit", kind = "refused", scope = subject or nil }, echo, "names no scope")
		end
	end)
end)
