--- _shared/tests/lua/diagnostics/issue_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Bug Report Text Behaviour
--- DESCRIPTION:
--- Adds to the shared bug report vectors the rendering of each kind of value,
--- the indentation of nested tables, the table cells that need escaping and the
--- length of the code fence.
--- ==============================================================================

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local IssueReport = require("diagnostics.engine.reports.issue_report")

	--- Renders one value under the key "k".
	--- @param value any
	--- @return string
	local function dumped(value) return IssueReport.dump({ k = value }) end

	helpers.describe("bug report behaviour: snapshot dump", function()
		helpers.it("renders each kind of scalar", function()
			helpers.assert_eq(dumped(3), "k: 3")
			helpers.assert_eq(dumped(-2), "k: -2")
			helpers.assert_eq(dumped(2.5), "k: 2.50")
			helpers.assert_eq(dumped(0.126), "k: 0.13")
			helpers.assert_eq(dumped(false), "k: false")
			helpers.assert_eq(dumped(""), "k: (empty)")
			helpers.assert_eq(dumped({}), "k: (none)")
		end)

		helpers.it("indents every level of nested lists and maps by two spaces", function()
			helpers.assert_eq(IssueReport.dump({ b = { { x = 1, a = {} }, { "deep" } }, a = { z = "last", y = { "one" } } }),
				"a:\n  y:\n    - one\n  z: last\nb:\n  -\n    a: (none)\n    x: 1\n  -\n    - deep")
		end)

		helpers.it("writes the keys of a table that lacks its first entry", function()
			helpers.assert_eq(IssueReport.dump({ k = { [2] = "second", name = "x" } }), "k:\n  2: second\n  name: x")
		end)

		helpers.it("continues a multi-line value under its label, whatever its line ends", function()
			helpers.assert_eq(dumped("one\r\ntwo\n\nfour"), "k: one\n  two\n  \n  four")
			helpers.assert_eq(IssueReport.dump({ list = { "one\ntwo" } }), "list:\n  - one\n    two")
		end)

		helpers.it("dumps an empty snapshot as an empty text and refuses anything else", function()
			helpers.assert_eq(IssueReport.dump({}), "")
			raises("issue_report_behaviour_contract.lua", function() IssueReport.dump("snapshot") end,
				"issue_report: the snapshot must be a table")
		end)
	end)

	helpers.describe("bug report behaviour: Markdown", function()
		--- Returns the lines of a report.
		--- @param info table
		--- @param body string
		--- @return table
		local function lines_of(info, body)
			local lines = {}
			for line in IssueReport.markdown(info, body):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
			return lines
		end

		helpers.it("lays out the identity table, the body and its fence", function()
			local lines = lines_of({ version = "1|2", commit = "a\r\n\nb", os = false, generated_utc = 7,
				warn_count = 1.5, err_count = 0 }, "body")
			table.remove(lines, 1)
			helpers.assert_eq(lines, { "", "| Field | Value |", "| --- | --- |", "| Version | 1\\|2 |",
				"| Commit | a b |", "| OS | false |", "| Driver |  |", "| Generated (UTC) | 7 |",
				"| Warnings / errors this session | 1.50 / 0 |", "", "```text", "body", "```" })
		end)

		helpers.it("fences the body with one backtick more than its longest run, and at least three", function()
			for body, fence in pairs({ ["``"] = "```", ["```"] = "````", ["````` ` ```"] = "``````" }) do
				local lines = lines_of({ warn_count = 0, err_count = 0 }, body)
				helpers.assert_eq({ lines[#lines - 2], lines[#lines] }, { fence .. "text", fence })
			end
		end)
	end)
end
