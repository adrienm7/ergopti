--- _shared/tests/lua/metrics/ledger_version_contract.lua

--- The version a metrics ledger states, and the ones an app refuses. Windows
--- pins the same cases in test_ledger_version.ahk.

return function(helpers)
	local Version = require("metrics.engine.journal.ledger_version")

	helpers.describe("metrics ledger version", function()
		helpers.it("ledger-version-header: a new ledger states this app's version", function()
			local header = Version.header("device")
			helpers.assert_eq(Version.of(header), Version.VERSION)
			helpers.assert_eq(Version.refusal(header), nil)
			helpers.assert_true(#header <= Version.HEAD_BYTES)
		end)

		helpers.it("ledger-version-read: with a byte-order mark, a CR, or no version at all", function()
			local line = "-- ergopti metrics — device d — schema_version 12"
			helpers.assert_eq(Version.of(line .. "\n"), 12)
			helpers.assert_eq(Version.of("\239\187\191" .. line .. "\r\n"), 12)
			helpers.assert_eq(Version.of(""), 1)
			helpers.assert_eq(Version.of("PRAGMA foreign_keys = OFF;\n"), 1)
			-- A typed text that looks like a header is on another line.
			helpers.assert_eq(Version.of("PRAGMA foreign_keys = OFF;\n" .. line .. "\n"), 1)
		end)

		helpers.it("ledger-version-refusal: a newer ledger is refused, and the reason says to update", function()
			local reason = Version.refusal("-- ergopti metrics — device d — schema_version " .. (Version.VERSION + 1) .. "\n")
			helpers.assert_true(type(reason) == "string" and reason:find("update the app", 1, true) ~= nil, tostring(reason))
		end)
	end)
end
