--- _shared/tests/lua/diagnostics/error_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Error Report Behaviour
--- DESCRIPTION:
--- Adds to the shared error report vectors the exact refusal of each field, the
--- title at every kind of line end and the limits of the recent issues list.
--- ==============================================================================

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local ErrorReport = require("diagnostics.engine.reports.error_report")

	local THIS_FILE = "error_report_behaviour_contract.lua"
	local IDENTITY = { version = "1.2.3", commit = "abc", os = "Debian 13", driver = "linux",
		generated_utc = "2026-10-25 21:04", warn_count = 1, err_count = 2 }

	--- Builds a valid error record.
	--- @param changes table|nil Fields to replace.
	--- @return table
	local function error_with(changes)
		local err = { kind = "error", module = "Engine", message = "boom", time = "21:04:11", recent = {} }
		for key, value in pairs(changes or {}) do err[key] = value end
		return err
	end

	--- Returns the lines of the report's text block.
	--- @param err table
	--- @return string
	local function block_of(err)
		return (ErrorReport.compose(err, IDENTITY).text:match("```text\n(.*)\n```\n$"))
	end

	helpers.describe("error report behaviour", function()
		helpers.it("copies the identity into the form fields", function()
			helpers.assert_eq(ErrorReport.compose(error_with(), IDENTITY).fields,
				{ title = "Engine: boom", version = "1.2.3", os = "Debian 13", driver = "linux" })
		end)

		helpers.it("stops the title at the first line end of any kind", function()
			for message, title in pairs({ ["one\ntwo"] = "Engine: one", ["one\r\ntwo"] = "Engine: one",
				["one\rtwo\nthree"] = "Engine: one", ["\ntwo"] = "Engine: ", [""] = "Engine: " }) do
				helpers.assert_eq(ErrorReport.compose(error_with({ message = message }), IDENTITY).fields.title, title)
			end
		end)

		helpers.it("writes the recent issues only when there is one", function()
			local alone = "error:\n  kind: error\n  message: boom\n  module: Engine\n  time: 21:04:11"
			helpers.assert_eq(block_of(error_with()), alone)
			helpers.assert_eq(block_of(error_with({ recent = { "[WARNING] slow" } })),
				alone .. "\nrecent_issues:\n  - [WARNING] slow")
		end)

		helpers.it("refuses each invalid field by name and blames the caller", function()
			for _, field in ipairs({ "module", "message", "time" }) do
				raises(THIS_FILE, function() ErrorReport.compose(error_with({ [field] = 12 }), IDENTITY) end,
					"error_report: " .. field .. " must be a string")
			end
			raises(THIS_FILE, function() ErrorReport.compose(error_with({ kind = "crash" }), IDENTITY) end,
				"error_report: unknown kind crash")
			raises(THIS_FILE, function() ErrorReport.compose(error_with({ recent = "line" }), IDENTITY) end,
				"error_report: recent must be a list")
			raises(THIS_FILE, function() ErrorReport.compose("boom", IDENTITY) end,
				"error_report: the error must be a table")
			raises(THIS_FILE, function() ErrorReport.compose(error_with(), "identity") end,
				"error_report: the identity must be a table")
		end)
	end)
end
